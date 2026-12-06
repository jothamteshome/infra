#!/bin/bash
set -e

INFRA_DIR="/opt/infra"
COMPOSE_DIR="$INFRA_DIR/compose/perpetual-app-host"
AWS_REGION="us-east-1"

echo "=== Installing Docker ==="
if ! command -v docker &>/dev/null; then
    curl -fsSL https://get.docker.com | sh
    systemctl enable docker
    systemctl start docker
else
    echo "Docker already installed, skipping"
fi

# Allow ubuntu user to run docker without sudo
usermod -aG docker ubuntu

echo "=== Installing AWS CLI v2 ==="
if ! command -v aws &>/dev/null; then
    apt-get install -y --no-install-recommends unzip
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
    unzip -q /tmp/awscliv2.zip -d /tmp
    /tmp/aws/install
    rm -rf /tmp/awscliv2.zip /tmp/aws
else
    echo "AWS CLI already installed, skipping"
fi

echo "=== Installing Certbot ==="
if ! command -v certbot &>/dev/null; then
    apt-get install -y certbot
else
    echo "Certbot already installed, skipping"
fi


echo "=== Configuring swap (1GB) ==="
if [ ! -f /swapfile ]; then
    fallocate -l 1G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
    echo 'vm.swappiness=10' >> /etc/sysctl.conf
    sysctl -p
    echo "Swap configured"
else
    echo "Swap already configured, skipping"
fi


# Set up certbot auto-renewal cron if not already present
(crontab -l 2>/dev/null | grep -v certbot; echo "0 3 * * * docker stop nginx && certbot renew --quiet ; docker start nginx") | crontab -
echo "Certbot renewal cron set"

echo "=== Writing /etc/profile.d/init-env.sh ==="
cat > /etc/profile.d/init-env.sh <<'EOF'
#!/bin/bash
# Auto-loaded on every login shell (Instance Connect, SSH)
# Fetches shared infrastructure secrets from SSM into the current session
# Shared infrastructure
echo "Fetching shared infrastructure environment variables from AWS SSM..."
export POSTGRES_USER=$(aws ssm get-parameter --name "/perpetual-app-host/db/username" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export POSTGRES_PASSWORD=$(aws ssm get-parameter --name "/perpetual-app-host/db/password" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)


# watch-together
echo "Fetching Watch Together environment variables from AWS SSM..."
export WATCH_TOGETHER_BACKEND_PORT=$(aws ssm get-parameter --name "/watch-together/backend/port" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WATCH_TOGETHER_YOUTUBE_API_KEY=$(aws ssm get-parameter --name "/watch-together/backend/youtube/api/key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)


echo "All environment variables loaded from SSM!"
EOF
chmod +x /etc/profile.d/init-env.sh

echo "=== Writing systemd service ==="
cat > /etc/systemd/system/perpetual-app-host.service <<'EOF'
[Unit]
Description=Perpetual App Host (Docker Compose)
After=docker.service network-online.target
Requires=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/infra/compose/perpetual-app-host
ExecStart=/bin/bash -c 'source /etc/profile.d/init-env.sh && docker compose up -d'
ExecStop=/usr/bin/docker compose down

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable perpetual-app-host.service

echo "=== Starting services ==="
systemctl start perpetual-app-host.service

echo "=== Done ==="
echo "Run 'certbot certonly --nginx -d yourdomain.com' to issue SSL certificates"
