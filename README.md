# Simple Docker Deployment Script

A bash script to deploy your Dockerized application to a remote server automatically.

## Step-by-Step Setup Guide

### Step 1: Get Your GitHub Personal Access Token (PAT).

### Step 2: Set Up Your SSH Key

### Step 3: Prepare Your Project

Your project needs a `Dockerfile` 

### Step 4: Download the Script

```bash
# Create a directory for the script
mkdir ~/deployment
cd ~/deployment

# Make it executable
chmod +x deploy.sh
```

### Step 5: Run the Script

```bash
# Run the deployment
./deploy.sh
```

Let's gather some information...

- Enter your GitHub repository URL: https://github.com/username/my-app.git
- Enter your GitHub Personal Access Token: ghp_xxxxxxxxxxxx
- Enter branch name [main]: main
- Enter SSH username: ubuntu
- Enter server IP address: 54.234.100.179
- Enter path to your SSH key [~/.ssh/id_rsa]: 
- Enter application port: 8000


## What Happens During Deployment

The script will show you progress messages as it works:

Access your application:
  → http://54.234.100.179

Your application should now be live!

You should see:
```json
{"message": "Hello World"}
```

## Useful Commands After Deployment

### View Application Logs:
```bash
# SSH into your server
ssh -i ~/.ssh/id_rsa ubuntu@your-server-ip

# View container logs
docker logs -f $(docker ps -q)

# Exit with Ctrl+C
```
### Restart Your Application:
```bash
# Navigate to app directory
cd /home/ubuntu/app

# Restart with Docker Compose
docker-compose restart

# Or restart specific container
docker restart myapp
```

### Stop Your Application:
```bash
# Stop all containers
cd /home/ubuntu/app
docker-compose down
```

### Check Container Status:
```bash
# See running containers
docker ps

# See all containers (including stopped)
docker ps -a
```

## Cleanup (Remove Everything)

If you want to completely remove your deployment:

```bash
./deploy.sh --cleanup
```

This will:
- Stop and remove all Docker containers
- Delete application files from the server
- Remove Nginx configuration
- Clean up everything

**Warning**: This cannot be undone!

---

## Troubleshooting

### Problem: "SSH key not found"

**Solution:**
```bash
# Check if your SSH key exists
ls -la ~/.ssh/id_rsa

# If not, create one
ssh-keygen -t rsa -b 4096

# Copy it to your server
ssh-copy-id username@server-ip
```

### Problem: "Failed to connect to server"

**Possible causes:**
- Server IP is wrong
- Server is not running
- Firewall is blocking SSH (port 22)
- SSH key is wrong

**Solution:**
```bash
# Test SSH connection manually
ssh -i ~/.ssh/id_rsa username@server-ip

# If this works, the script should work too
```

### Problem: "Permission denied (publickey)"

**Solution:**
```bash
# Make sure your SSH key has correct permissions
chmod 600 ~/.ssh/id_rsa

# Copy public key to server
ssh-copy-id -i ~/.ssh/id_rsa.pub username@server-ip
```

### Problem: "Dockerfile not found"

**Solution:**
Your repository must have either:
- A file named `Dockerfile` 

### Problem: "Container failed to start"

**Solution:**
```bash
# SSH into your server
ssh -i ~/.ssh/id_rsa username@server-ip

# Check container logs
docker logs $(docker ps -lq)

# Common issues:
# - Wrong port in Dockerfile
# - Missing dependencies
# - Application crash on startup
```

### Problem: "Application not accessible"

**Solution:**
```bash
# SSH into server
ssh -i ~/.ssh/id_rsa username@server-ip

# Test if app responds locally
curl http://localhost:8000

# If it works locally but not externally, check firewall
sudo ufw status
sudo ufw allow 80
sudo ufw allow 22
```

## Tips for Success

1. **Always test locally first** - Make sure your Docker container runs on your computer before deploying.
