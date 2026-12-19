#!/usr/bin/env bash
# Backs up the Postgres database and exports workflows/credentials as JSON.
# Usage: ./scripts/backup.sh        (cron: 0 3 * * * cd /opt/n8n-stack && ./scripts/backup.sh)
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source .env

BACKUP_DIR="${BACKUP_DIR:-./backups}"
KEEP_DAYS="${BACKUP_KEEP_DAYS:-14}"
STAMP="$(date +%Y%m%d-%H%M%S)"
TARGET="${BACKUP_DIR}/${STAMP}"

mkdir -p "${TARGET}"
echo "==> Backup to ${TARGET}"

echo "--> Postgres dump"
docker compose exec -T postgres \
  pg_dump -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" --format=custom \
  > "${TARGET}/n8n.dump"

echo "--> Workflow + credential export (credentials stay encrypted)"
docker compose exec -T n8n sh -c '
  rm -rf /tmp/export && mkdir -p /tmp/export/workflows /tmp/export/credentials &&
  n8n export:workflow --all --separate --output=/tmp/export/workflows/ >/dev/null &&
  n8n export:credentials --all --separate --output=/tmp/export/credentials/ >/dev/null &&
  tar -C /tmp/export -czf - .
' > "${TARGET}/n8n-export.tar.gz"

echo "--> Removing backups older than ${KEEP_DAYS} days"
find "${BACKUP_DIR}" -mindepth 1 -maxdepth 1 -type d -mtime +"${KEEP_DAYS}" -exec rm -rf {} +

echo "==> Done ($(du -sh "${TARGET}" | cut -f1))"
