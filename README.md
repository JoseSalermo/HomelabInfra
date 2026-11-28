# Homelab Infra

Shared local infrastructure for home applications.

## Services

- `vault`: persistent single-node HashiCorp Vault server for local application secrets.
- `immich/`: Immich photo index (read-only over the QuMagie share) + ImmichFrame TV slideshow. Separate compose project; see [immich/README.md](immich/README.md).

## Quick Start

```bash
cp -n .env.example .env
docker compose up -d vault
```

Vault UI:

```text
http://localhost:8200
```

Setup details are in [docs/vault.md](docs/vault.md).

## Weekly updates

`scripts/compose-update.sh <name> <stack dir> [pre-update hook]` updates one compose
stack: optional pre-update hook (aborts on failure), `docker compose pull` + `up -d`,
waits until every container is running and healthy, prunes old images, and POSTs the
result to `HA_WEBHOOK_URL` in this repo's `.env`. A Home Assistant automation turns that
into a phone notification. Logs: `logs/<name>-update.log`.

QNAP cron (NAS local time, Mondays). QNAP rebuilds the crontab from
`/etc/config/crontab`, so entries go there:

```sh
P=/share/CACHEDEV1_DATA/Jose/Projects
cat >> /etc/config/crontab <<CRON
0 1 * * 1 $P/HomelabInfra/immich/update.sh >/dev/null 2>&1
0 2 * * 1 $P/HomelabInfra/scripts/compose-update.sh Vaultwarden $P/QnapVaultwarden scripts/backup.sh >/dev/null 2>&1
0 3 * * * $P/QnapVaultwarden/scripts/backup.sh >> $P/HomelabInfra/logs/Vaultwarden-backup.log 2>&1
0 5 * * 1 $P/HomelabInfra/scripts/vault-renew.sh >/dev/null 2>&1
CRON
crontab /etc/config/crontab && /etc/init.d/crond.sh restart
crontab -l | grep 'update\|backup\|renew'
```

Vaultwarden runs its `scripts/backup.sh` first and is not updated if the backup fails.
Its backup also runs nightly at 03:00 (installed 2026-11-28).
Vault is deliberately **not** auto-updated: a recreated container comes back sealed and
needs a manual unseal.

`scripts/vault-renew.sh` (Mondays 05:00) renews every app token in `vault/tokens/*-token.txt`.
App tokens are periodic (`-period=720h`) and die after 30 days without a renewal; the apps
themselves never renew, so this job keeps them alive. If Vault is sealed or a token is already
dead, it sends a "failed" notification. Log: `logs/Vault-renew.log`.
