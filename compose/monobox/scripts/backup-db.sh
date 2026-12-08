#!/bin/bash
set -eo pipefail

source /etc/profile.d/init-env.sh

TIMESTAMP=$(date +%Y-%m-%d_%H-%M-%S)
BUCKET="app-backups-108782084399-us-east-1-an"

# The database name comes from SSM (/whymighta-bot/db/database) like everywhere else,
# so a rename can't silently break backups
DATABASE="$WHYMIGHTA_BOT_DB_DATABASE"
if [ -z "$DATABASE" ]; then
    echo "ERROR: WHYMIGHTA_BOT_DB_DATABASE is empty; the SSM read failed" >&2
    exit 1
fi

KEY="monobox/postgres-backups/${DATABASE}_$TIMESTAMP.sql.gz"
DUMP=$(mktemp)
trap 'rm -f "$DUMP"' EXIT

# Dump to a temporary file first, so a failed pg_dump never uploads an empty backup
docker exec postgres pg_dump -U "$POSTGRES_USER" "$DATABASE" | gzip > "$DUMP"
aws s3 cp "$DUMP" "s3://$BUCKET/$KEY" --region us-east-1

echo "Backup completed: $KEY ($(du -h "$DUMP" | cut -f1))"