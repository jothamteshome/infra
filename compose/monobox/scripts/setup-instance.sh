#!/bin/bash
set -e

INFRA_DIR="/opt/infra"
COMPOSE_DIR="$INFRA_DIR/compose/monobox"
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
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o /tmp/awscliv2.zip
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


# Set up certbot auto-renewal cron. Only runs when certificate is due so nginx 
# stops for a renewal instead of every night
(crontab -l 2>/dev/null | grep -v certbot; echo "0 3 * * * certbot renew --quiet --pre-hook 'docker stop nginx' --post-hook 'docker start nginx'") | crontab -
echo "Certbot renewal cron set"

# Set up DB backup cron if not already present
if ! crontab -l 2>/dev/null | grep -q backup-db; then
    (crontab -l 2>/dev/null; echo "0 2 * * * bash /opt/infra/compose/monobox/scripts/backup-db.sh >> /var/log/db-backup.log 2>&1") | crontab -
    echo "DB backup cron added"
fi

echo "=== Writing /etc/profile.d/init-env.sh ==="
cat > /etc/profile.d/init-env.sh <<'EOF'
#!/bin/bash
# Auto-loaded on every login shell (Instance Connect, SSH)
# Fetches shared infrastructure secrets from SSM into the current session
# Shared infrastructure
echo "Fetching shared infrastructure environment variables from AWS SSM..."
export POSTGRES_USER=$(aws ssm get-parameter --name "/monobox/db/username" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export POSTGRES_PASSWORD=$(aws ssm get-parameter --name "/monobox/db/password" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)


# whymighta-api
echo "Fetching whymighta API environment variables from AWS SSM..."
export WHYMIGHTA_API_CORS_ORIGINS=$(aws ssm get-parameter --name "/whymighta-api/cors-origins" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_API_SECRET_SANTA_ADMIN_KEY=$(aws ssm get-parameter --name "/whymighta-api/secret-santa/admin-key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_API_SECRET_SANTA_JOIN_CODE=$(aws ssm get-parameter --name "/whymighta-api/secret-santa/join-code" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_API_SECRET_SANTA_STATE_KEY=$(aws ssm get-parameter --name "/whymighta-api/secret-santa/state-key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)


# whymighta-bot
echo "Fetching whymighta bot environment variables from AWS SSM..."
export WHYMIGHTA_BOT_DB_USERNAME=$(aws ssm get-parameter --name "/whymighta-bot/db/username" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_DB_PASSWORD=$(aws ssm get-parameter --name "/whymighta-bot/db/password" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_DB_HOST=$(aws ssm get-parameter --name "/whymighta-bot/db/host" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_DB_PORT=$(aws ssm get-parameter --name "/whymighta-bot/db/port" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_DB_DATABASE=$(aws ssm get-parameter --name "/whymighta-bot/db/database" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_OPENAI_API_KEY=$(aws ssm get-parameter --name "/whymighta-bot/api/openai/key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_ANTHROPIC_API_KEY=$(aws ssm get-parameter --name "/whymighta-bot/api/anthropic/key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_OPENAI_MODEL=$(aws ssm get-parameter --name "/whymighta-bot/llm/openai/model" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_ANTHROPIC_MODEL=$(aws ssm get-parameter --name "/whymighta-bot/llm/anthropic/model" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_WEATHER_API_KEY=$(aws ssm get-parameter --name "/whymighta-bot/api/weather/key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_DISCORD_TOKEN=$(aws ssm get-parameter --name "/whymighta-bot/discord/token" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WHYMIGHTA_BOT_MINECRAFT_API_TOKEN=$(aws ssm get-parameter --name "/minecraft/api-secret" --with-decryption --query "Parameter.Value" --output text --region us-east-2 2>/dev/null)
export WHYMIGHTA_BOT_MINECRAFT_API_URL=$(aws ssm get-parameter --name "/whymighta-bot/api/minecraft/url" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)


# watch-together
echo "Fetching Watch Together environment variables from AWS SSM..."
export WATCH_TOGETHER_BACKEND_PORT=$(aws ssm get-parameter --name "/watch-together/backend/port" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)
export WATCH_TOGETHER_YOUTUBE_API_KEY=$(aws ssm get-parameter --name "/watch-together/backend/youtube/api/key" --with-decryption --query "Parameter.Value" --output text --region us-east-1 2>/dev/null)


echo "All environment variables loaded from SSM!"
EOF
chmod +x /etc/profile.d/init-env.sh

echo "=== Writing systemd service ==="
cat > /etc/systemd/system/monobox.service <<'EOF'
[Unit]
Description=Monobox (Docker Compose)
After=docker.service network-online.target
Requires=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/infra/compose/monobox
ExecStart=/bin/bash -c 'source /etc/profile.d/init-env.sh && docker compose up -d'
ExecStop=/usr/bin/docker compose down

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable monobox.service

echo "=== Starting services ==="
systemctl start monobox.service

echo "=== Done ==="
echo "Run 'certbot certonly --nginx -d yourdomain.com' to issue SSL certificates"