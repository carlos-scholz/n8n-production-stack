# n8n Production Stack

Self-hosted [n8n](https://n8n.io) ready for real workloads: **PostgreSQL**, **automatic HTTPS**, **backups**, and **safe upgrades** — all in Docker Compose. Deploy on any VPS in about 10 minutes.

![Demo: a webhook workflow runs JavaScript and Python Code nodes in the sandboxed task runners](docs/demo.gif)

```
            Internet
               │  :80 / :443
        ┌──────▼──────┐
        │    Caddy    │  automatic Let's Encrypt TLS, security headers
        └──────┬──────┘
               │  web network
        ┌──────▼──────┐
        │     n8n     │  workflows, webhooks, healthcheck
        └──┬───────┬──┘
  internal │       │ runners network
   network │       │ (no internet)
┌──────────▼──┐ ┌──▼───────────┐
│ PostgreSQL  │ │ Task runners │  Code node JS/Python, sandboxed
└─────────────┘ └──────────────┘
```

## Why not just `docker run n8n`?

| Default quick start | This stack |
|---|---|
| SQLite file | PostgreSQL 17 with healthcheck |
| HTTP on port 5678 | HTTPS with auto-renewed certificates |
| Encryption key hidden in a volume | Explicit key in `.env`, so backups are restorable |
| Execution history grows forever | Automatic pruning (14 days by default) |
| No backups | Daily DB dump + JSON export of workflows/credentials, with rotation |
| `latest` tag, surprise upgrades | Every image pinned (n8n, Postgres, Caddy), upgrade script that backs up first and checks health |
| No tested way back from a bad upgrade | Atomic restore: one transaction, a failed restore leaves the database untouched |
| Database reachable from outside | Postgres isolated on an internal network |
| Code node runs inside the n8n process | Code node (JavaScript and Python) runs in a separate task-runners container with no database or internet access |

## Requirements

- A Linux server (1 vCPU / 2 GB RAM is enough to start) with Docker and the Compose plugin
- A domain or subdomain with an **A record** pointing to the server
- Ports **80** and **443** open

## Quick start

```bash
git clone https://github.com/carlos-scholz/n8n-production-stack.git
cd n8n-production-stack
cp .env.example .env

# generate secrets
sed -i "s/^N8N_ENCRYPTION_KEY=.*/N8N_ENCRYPTION_KEY=$(openssl rand -hex 32)/" .env
sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 24)/" .env
sed -i "s/^N8N_RUNNERS_AUTH_TOKEN=.*/N8N_RUNNERS_AUTH_TOKEN=$(openssl rand -hex 32)/" .env

nano .env            # set N8N_DOMAIN and ACME_EMAIL
docker compose up -d
docker compose ps    # wait until n8n shows "healthy"
```

Open `https://your-domain` and create the owner account.

### Test locally

```bash
cp docker-compose.local.example.yml docker-compose.override.yml
# in .env: N8N_DOMAIN=n8n.localhost
docker compose up -d
```

Open `https://n8n.localhost`. Caddy issues the certificate from its own local CA, so the browser warns until you trust it (export it with `docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt .`). The override makes n8n trust that CA too, so features where n8n calls its own URL (such as the AI Assistant connection test) work locally. Use `n8n.localhost` rather than plain `localhost`: inside a container, `localhost` is the container itself.

## Backups

```bash
./scripts/backup.sh
```

Creates `backups/<timestamp>/` with:

- `n8n.dump` — full PostgreSQL dump (custom format)
- `n8n-export.tar.gz` — every workflow and credential as separate JSON files (credentials stay encrypted)

Backups older than `BACKUP_KEEP_DAYS` are deleted. Schedule it daily:

```bash
crontab -e
0 3 * * * cd /opt/n8n-production-stack && ./scripts/backup.sh >> backups/backup.log 2>&1
```

Copy the `backups/` folder off the server too (rclone, S3, another VPS). A backup on the same disk is not a backup.

> ⚠️ Store `N8N_ENCRYPTION_KEY` in a password manager. Without it, restored credentials cannot be decrypted.

## Restore

```bash
./scripts/restore.sh backups/20261219-030000
```

Asks for confirmation, stops n8n, replaces the whole database schema with the dump in a single transaction (if anything fails, the current database is left untouched), then recreates n8n with the `N8N_VERSION` from `.env` and waits for it to become healthy.

## Upgrade

1. Read the [release notes](https://docs.n8n.io/release-notes/) for breaking changes.
2. Change `N8N_VERSION` in `.env` (the task-runners image follows it automatically). Postgres and Caddy are pinned in `docker-compose.yml`: bump them there when you choose to; stay on the same Postgres major version (17), since a major upgrade needs a dump and restore.
3. Run:

```bash
./scripts/update.sh
```

It backs up, pulls the new image, recreates the containers, and waits for the healthcheck (`/healthz/readiness`, which only passes once the database is reachable and migrations are done).

### Rolling back

Database migrations only go forward, so going back to the old version means restoring the backup taken right before the upgrade:

1. Set `N8N_VERSION` in `.env` back to the previous version.
2. Restore the latest backup (the one `update.sh` just created):

```bash
./scripts/restore.sh backups/<latest>
```

Anything created between the upgrade and the rollback is lost.

## Useful commands

```bash
docker compose logs -f n8n          # follow logs
docker compose restart n8n          # restart only n8n
docker compose exec postgres psql -U n8n -d n8n   # database shell
```

> **Windows (Git Bash):** the scripts work as-is. When you run `docker compose exec` by hand with a container path like `--input=/tmp/file.json`, prefix it with `MSYS_NO_PATHCONV=1`, or Git Bash rewrites the path to a Windows one.

## Files

```
.
├── docker-compose.yml   # services, networks, volumes, healthchecks
├── Caddyfile            # reverse proxy + TLS + security headers
├── .env.example         # all settings in one place
├── docker-compose.local.example.yml   # local testing: n8n trusts Caddy's local CA
├── local-files/         # mounted at /files inside n8n (Read/Write File nodes)
└── scripts/
    ├── backup.sh
    ├── restore.sh
    └── update.sh
```

## Need this set up for your business?

I deploy and maintain n8n stacks and build automations and dashboards on top of them.
**Contact:** [Upwork](https://www.upwork.com/freelancers/~01e2d1f5dc2171bf1d) · [LinkedIn](https://www.linkedin.com/in/carlos-scholz/)

## License

MIT
