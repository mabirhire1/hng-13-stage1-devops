#!/usr/bin/env bash
#
# deploy.sh - Simple deployment script for Dockerized applications
# Usage: 
#   ./deploy.sh           (to deploy)
#   ./deploy.sh --cleanup (to remove everything)

# ============================================
# PART 1: BASIC SETUP AND SAFETY
# ============================================

# These settings make the script safer:
# -e = stop if any command fails
# -u = stop if we use a variable that doesn't exist
set -eu

# Create a log file with today's date
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOGFILE="deploy_${TIMESTAMP}.log"

# Default settings
DEFAULT_BRANCH="main"
REMOTE_APP_DIR="/opt/app"

# ============================================
# PART 2: HELPER FUNCTIONS (like mini-programs)
# ============================================

# This function writes messages to both screen and log file
log() {
    local message="$*"
    local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
    echo "[$timestamp] $message" | tee -a "$LOGFILE"
}

# This function shows error messages in red
error() {
    local message="$*"
    local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
    echo -e "[$timestamp] \033[0;31mERROR: $message\033[0m" | tee -a "$LOGFILE"
}

# This function shows success messages in green
success() {
    local message="$*"
    local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
    echo -e "[$timestamp] \033[0;32m✓ $message\033[0m" | tee -a "$LOGFILE"
}

# This function asks the user a question and saves their answer
ask_question() {
    local variable_name=$1
    local question=$2
    local default_value=${3:-}
    
    # Show the question
    if [ -n "$default_value" ]; then
        echo -n "$question [$default_value]: "
    else
        echo -n "$question: "
    fi
    
    # Read the answer
    read -r answer
    
    # If they didn't type anything, use the default
    if [ -z "$answer" ] && [ -n "$default_value" ]; then
        answer="$default_value"
    fi
    
    # Save the answer to the variable name we were given
    eval "$variable_name='$answer'"
}

# This function checks if a command exists on the system
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# This function runs commands on the remote server
run_remote() {
    local cmd="$*"
    log "Running on remote server: $cmd"
    ssh -o StrictHostKeyChecking=no -i "$SSH_KEY_PATH" "$SSH_USER@$SERVER_IP" "$cmd"
}

# ============================================
# PART 3: CLEANUP MODE (if user wants to remove everything)
# ============================================

cleanup_deployment() {
    log "Starting cleanup process..."
    
    echo ""
    echo " WARNING: This will remove all deployed resources from the server!"
    echo "This includes:"
    echo "  - Docker containers"
    echo "  - Application files"
    echo "  - Nginx configuration"
    echo ""
    read -p "Are you sure you want to continue? (yes/no): " confirm
    
    if [ "$confirm" != "yes" ]; then
        log "Cleanup cancelled by user"
        exit 0
    fi
    
    # Ask for server details
    ask_question SSH_USER "Enter SSH username"
    ask_question SERVER_IP "Enter server IP address"
    ask_question SSH_KEY_PATH "Enter path to SSH key" "$HOME/.ssh/id_rsa"
    
    log "Connecting to server and removing resources..."
    
    # Remove Docker containers
    run_remote "docker ps -aq | xargs -r docker rm -f" || true
    
    # Remove application directory
    run_remote "rm -rf $REMOTE_APP_DIR" || true
    
    # Remove Nginx config
    run_remote "sudo rm -f /etc/nginx/sites-enabled/app /etc/nginx/sites-available/app" || true
    run_remote "sudo systemctl reload nginx" || true
    
    success "Cleanup completed successfully!"
    exit 0
}

# Check if user wants to cleanup
if [ "${1:-}" = "--cleanup" ]; then
    cleanup_deployment
fi

# ============================================
# PART 4: COLLECT INFORMATION FROM USER
# ============================================

log "=========================================="
log "Starting Deployment Process"
log "=========================================="

echo ""
echo " Let's gather some information about your deployment..."
echo ""

# Git repository information
ask_question GIT_REPO_URL "Enter your GitHub repository URL (e.g., https://github.com/user/repo.git)"
ask_question GIT_PAT "Enter your GitHub Personal Access Token"
ask_question GIT_BRANCH "Enter branch name" "$DEFAULT_BRANCH"

echo ""
echo " Now let's get your server information..."
echo ""

# Server information
ask_question SSH_USER "Enter SSH username (e.g., ubuntu, root)"
ask_question SERVER_IP "Enter server IP address (e.g., 192.168.1.100)"
ask_question SSH_KEY_PATH "Enter path to your SSH key" "$HOME/.ssh/id_rsa"

echo ""
echo " Application configuration..."
echo ""

ask_question APP_PORT "Enter application port (the port your app listens on)" "8000"

# Validate SSH key exists
if [ ! -f "$SSH_KEY_PATH" ]; then
    error "SSH key not found at: $SSH_KEY_PATH"
    exit 1
fi

success "All information collected!"

# ============================================
# PART 5: CLONE OR UPDATE REPOSITORY
# ============================================

log "Step 1: Downloading code from GitHub..."

# Extract repository name from URL
REPO_NAME=$(basename "$GIT_REPO_URL" .git)
LOCAL_REPO_DIR="./$REPO_NAME"

# Create authenticated Git URL (includes the Personal Access Token)
if [[ "$GIT_REPO_URL" == https://* ]]; then
    AUTH_URL=$(echo "$GIT_REPO_URL" | sed "s|https://|https://${GIT_PAT}@|")
else
    error "Only HTTPS Git URLs are supported"
    exit 1
fi

# Clone or update the repository
if [ -d "$LOCAL_REPO_DIR" ]; then
    log "Repository already exists, updating..."
    cd "$LOCAL_REPO_DIR"
    git fetch origin
    git checkout "$GIT_BRANCH"
    git pull origin "$GIT_BRANCH"
else
    log "Cloning repository..."
    git clone "$AUTH_URL" "$LOCAL_REPO_DIR"
    cd "$LOCAL_REPO_DIR"
    git checkout "$GIT_BRANCH"
fi

success "Code downloaded successfully!"

# ============================================
# PART 6: VERIFY DOCKER FILES EXIST
# ============================================

log "Step 2: Checking for Docker configuration files..."

if [ ! -f "Dockerfile" ] && [ ! -f "docker-compose.yml" ] && [ ! -f "docker-compose.yaml" ]; then
    error "No Dockerfile or docker-compose.yml found in repository!"
    error "Please ensure your project has either a Dockerfile or docker-compose.yml"
    exit 1
fi

if [ -f "Dockerfile" ]; then
    success "Found Dockerfile"
    USE_COMPOSE=false
elif [ -f "docker-compose.yml" ] || [ -f "docker-compose.yaml" ]; then
    success "Found docker-compose.yml"
    USE_COMPOSE=true
fi

# ============================================
# PART 7: TEST SSH CONNECTION
# ============================================

log "Step 3: Testing connection to remote server..."

if ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 -i "$SSH_KEY_PATH" "$SSH_USER@$SERVER_IP" "echo 'Connection successful'" >/dev/null 2>&1; then
    success "Successfully connected to $SERVER_IP"
else
    error "Failed to connect to server at $SERVER_IP"
    error "Please check:"
    error "  - Server IP address is correct"
    error "  - SSH key path is correct"
    error "  - Server is running and accessible"
    error "  - Firewall allows SSH (port 22)"
    exit 1
fi

# ============================================
# PART 8: INSTALL DOCKER AND DEPENDENCIES ON SERVER
# ============================================

log "Step 4: Setting up Docker and Nginx on remote server..."

# Update system packages
log "Updating system packages..."
run_remote "sudo apt-get update -y"

# Install Docker if not installed
if ! run_remote "command -v docker" >/dev/null 2>&1; then
    log "Installing Docker..."
    run_remote "curl -fsSL https://get.docker.com -o get-docker.sh && sudo sh get-docker.sh"
    run_remote "sudo usermod -aG docker $SSH_USER"
    success "Docker installed successfully"
else
    success "Docker is already installed"
fi

# Install Docker Compose if not installed
if ! run_remote "command -v docker-compose" >/dev/null 2>&1; then
    log "Installing Docker Compose..."
    run_remote 'sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose'
    run_remote "sudo chmod +x /usr/local/bin/docker-compose"
    success "Docker Compose installed successfully"
else
    success "Docker Compose is already installed"
fi

# Install Nginx if not installed
if ! run_remote "command -v nginx" >/dev/null 2>&1; then
    log "Installing Nginx..."
    run_remote "sudo apt-get install -y nginx"
    run_remote "sudo systemctl enable nginx"
    run_remote "sudo systemctl start nginx"
    success "Nginx installed successfully"
else
    success "Nginx is already installed"
fi

# Show installed versions
log "Installed software versions:"
run_remote "docker --version" | tee -a "$LOGFILE"
run_remote "docker-compose --version" | tee -a "$LOGFILE"
run_remote "nginx -v" 2>&1 | tee -a "$LOGFILE"

# ============================================
# PART 9: TRANSFER FILES TO SERVER
# ============================================

# Define deployment directory
REMOTE_APP_DIR="/opt/app"

log "Step 5: Transferring files to remote server..."
log "Creating remote directory: $REMOTE_APP_DIR"

# Create and assign permissions on remote host
run_remote "sudo mkdir -p $REMOTE_APP_DIR && sudo chown -R $SSH_USER:$SSH_USER $REMOTE_APP_DIR"

# Use rsync to transfer files 
log "Syncing files with rsync..."

if command_exists rsync; then
    rsync -avz --delete \
        --exclude='.git' \
        --exclude='node_modules' \
        --exclude='venv' \
        --exclude='.venv' \
        --exclude='dist' \
        --exclude='build' \
        --exclude='*.log' \
        -e "ssh -i $SSH_KEY_PATH -o StrictHostKeyChecking=no" \
        ./ "$SSH_USER@$SERVER_IP:$REMOTE_APP_DIR/"

    success "Files transferred successfully with rsync"
else
    # Fallback to scp if rsync is unavailable
    log "rsync not found, using scp instead..."
    scp -r -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no ./* "$SSH_USER@$SERVER_IP:$REMOTE_APP_DIR/"
    success "Files transferred successfully with scp"
fi

# ============================================
# PART 10: BUILD AND RUN DOCKER CONTAINERS
# ============================================

log "Step 6: Building and starting Docker containers..."

# Stop and remove old containers
log "Stopping old containers..."
run_remote "cd $REMOTE_APP_DIR && docker-compose down 2>/dev/null || docker stop \$(docker ps -aq) 2>/dev/null || true"
run_remote "docker container prune -f"

# Build and start containers
if [ "$USE_COMPOSE" = true ]; then
    log "Using Docker Compose..."
    run_remote "cd $REMOTE_APP_DIR && docker-compose up -d --build"
else
    log "Using Dockerfile..."
    run_remote "cd $REMOTE_APP_DIR && docker build -t myapp ."
    run_remote "docker run -d -p $APP_PORT:$APP_PORT --name myapp --restart unless-stopped myapp"
fi

# Wait for containers to start
log "Waiting for containers to start..."
sleep 10

# Check if containers are running
if run_remote "docker ps | grep -q Up"; then
    success "Containers are running!"
    run_remote "docker ps" | tee -a "$LOGFILE"
else
    error "Containers failed to start!"
    error "Container logs:"
    run_remote "docker logs \$(docker ps -lq)" | tee -a "$LOGFILE"
    exit 1
fi

# ============================================
# PART 11: CONFIGURE NGINX REVERSE PROXY
# ============================================

log "Step 7: Configuring Nginx reverse proxy..."

# Create Nginx configuration
NGINX_CONFIG="server {
    listen 80;
    server_name $SERVER_IP;

    location / {
        proxy_pass http://localhost:$APP_PORT;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}"

# Write Nginx configuration to server
log "Creating Nginx configuration..."
run_remote "echo '$NGINX_CONFIG' | sudo tee /etc/nginx/sites-available/app > /dev/null"
run_remote "sudo ln -sf /etc/nginx/sites-available/app /etc/nginx/sites-enabled/app"

# Remove default Nginx site
run_remote "sudo rm -f /etc/nginx/sites-enabled/default"

# Test Nginx configuration
log "Testing Nginx configuration..."
if run_remote "sudo nginx -t"; then
    success "Nginx configuration is valid"
else
    error "Nginx configuration has errors!"
    exit 1
fi

# Reload Nginx
log "Reloading Nginx..."
run_remote "sudo systemctl reload nginx"
success "Nginx configured successfully"

# ============================================
# PART 12: VALIDATE DEPLOYMENT
# ============================================

log "Step 8: Validating deployment..."

# Check if Docker is running
if run_remote "sudo systemctl is-active docker" | grep -q "active"; then
    success "Docker service is running"
else
    error "Docker service is not running!"
    exit 1
fi

# Check if containers are healthy
log "Checking container health..."
sleep 5

# Test application endpoint
log "Testing application endpoint..."
if run_remote "curl -f http://localhost:$APP_PORT" >/dev/null 2>&1; then
    success "Application is responding on port $APP_PORT"
else
    error "Application is not responding on port $APP_PORT"
    error "Check container logs for details"
fi

# Test Nginx proxy
log "Testing Nginx reverse proxy..."
if run_remote "curl -f http://localhost" >/dev/null 2>&1; then
    success "Nginx reverse proxy is working"
else
    error "Nginx reverse proxy is not working properly"
fi

# ============================================
# PART 13: FINAL SUMMARY
# ============================================

echo ""
log "=========================================="
log " DEPLOYMENT COMPLETED SUCCESSFULLY! "
log "=========================================="
echo ""

echo " Deployment Summary:"
echo "  ✓ Repository: $GIT_REPO_URL"
echo "  ✓ Branch: $GIT_BRANCH"
echo "  ✓ Server: $SSH_USER@$SERVER_IP"
echo "  ✓ Application Port: $APP_PORT"
echo ""
echo " Access your application:"
echo "  → http://$SERVER_IP"
echo ""
echo " Useful commands:"
echo "  → View logs: ssh -i $SSH_KEY_PATH $SSH_USER@$SERVER_IP 'docker logs -f \$(docker ps -q)'"
echo "  → Stop app: ssh -i $SSH_KEY_PATH $SSH_USER@$SERVER_IP 'cd $REMOTE_APP_DIR && docker-compose down'"
echo "  → Restart app: ssh -i $SSH_KEY_PATH $SSH_USER@$SERVER_IP 'cd $REMOTE_APP_DIR && docker-compose up -d'"
echo ""
echo " Full deployment log saved to: $LOGFILE"
echo ""

success "Deployment process finished!"

exit 0
