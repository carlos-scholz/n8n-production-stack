#!/usr/bin/env bash
# Restores a Postgres dump created by backup.sh.
# Usage: ./scripts/restore.sh backups/20261219-030000
# The N8N_ENCRYPTION_KEY in .env must be the same one used when the backup was made.
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source .env

SRC="${1:?Usage: $0 <backup-folder>}"
DUMP="${SRC}/n8n.dump"
[[ -f "${DUMP}" ]] || { echo "Not found: ${DUMP}"; exit 1; }

read -r -p "This REPLACES the current n8n database with ${DUMP}. Type 'yes' to continue: " ok
[[ "${ok}" == "yes" ]] || { echo "Aborted."; exit 1; }

echo "--> Stopping n8n"
docker compose stop n8n

echo "--> Restoring database"
# Recreate the schema instead of pg_restore --clean: --clean only drops objects that exist
# in the dump, so tables added by a newer n8n version (rollback case) would block it.
# The dump is fully converted to SQL first (a corrupt dump fails here, before anything is
# touched), then applied in one transaction: if anything fails, the current database is untouched.
if ! docker compose exec -T -e PGOPTIONS='--client-min-messages=warning' postgres sh -c '
  set -e
  trap "rm -f /tmp/restore.dump /tmp/restore.sql" EXIT
  cat > /tmp/restore.dump
  pg_restore --no-owner -f /tmp/restore.sql /tmp/restore.dump
  { echo "DROP SCHEMA public CASCADE; CREATE SCHEMA public;"; cat /tmp/restore.sql; } |
    psql -v ON_ERROR_STOP=1 --single-transaction -q -o /dev/null -U "$POSTGRES_USER" -d "$POSTGRES_DB"
' < "${DUMP}"; then
  echo "!! Restore failed. The database was NOT changed. Starting n8n again."
  docker compose up -d
  exit 1
fi

# "up -d" (not "start") so n8n and task-runners are recreated with N8N_VERSION from .env.
echo "--> Starting n8n"
docker compose up -d

echo "--> Waiting for n8n to become healthy"
for _ in $(seq 1 60); do
  status="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q n8n)" 2>/dev/null || true)"
  if [[ "${status}" == "healthy" ]]; then
    echo "==> Restore finished, n8n is healthy"
    exit 0
  fi
  sleep 5
done
echo "!! Database restored, but n8n did not become healthy. Check: docker compose logs n8n"
exit 1
