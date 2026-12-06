#!/bin/bash
set -eo pipefail

source /etc/profile.d/init-env.sh

TIMESTAMP=$(date +%Y-%m-%d_%H-%M-%S)
BUCKET="app-backups-108782084399-us-east-1-an"

docker exec postgres pg_dump -U "$POSTGRES_USER" whymighta_bot_db \
    | gzip \
    | aws s3 cp - "s3://$BUCKET/monobox/postgres-backups/whymighta_bot_$TIMESTAMP.sql.gz" --region us-east-1

echo "Backup completed: whymighta_bot_$TIMESTAMP.sql.gz"