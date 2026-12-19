#!/usr/bin/env bash
# Safe upgrade: backup first, then pull and recreate.
# Usage: edit N8N_VERSION in .env, then run ./scripts/update.sh
set -euo pipefail

cd "$(dirname "$0")/.."

./scripts/backup.sh

echo "--> Pulling images"
docker compose pull

echo "--> Recreating containers"
docker compose up -d

echo "--> Waiting for n8n to become healthy"
for _ in $(seq 1 30); do
  status="$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q n8n)" 2>/dev/null || true)"
  if [[ "${status}" == "healthy" ]]; then
    echo "==> n8n is healthy"
    docker image prune -f >/dev/null
    exit 0
  fi
  sleep 5
done

echo "!! n8n did not become healthy. Check: docker compose logs n8n"
echo "!! Roll back by restoring N8N_VERSION in .env and running ./scripts/restore.sh on the latest backup."
exit 1
