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

`scripts/compose-update.sh <name> <stack dir> [pre-update hook] [post-update hook]` updates
one compose stack: optional pre-update hook (aborts on failure), `docker compose pull` +
`up -d`, waits until every container is running and healthy, runs the optional post-update
hook, prunes old images, and POSTs the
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
0 4 * * 1 $P/HomelabInfra/scripts/compose-update.sh Vault $P/HomelabInfra scripts/vault-backup.sh scripts/vault-unseal.sh >/dev/null 2>&1
*/15 * * * * $P/HomelabInfra/scripts/vault-unseal.sh --cron >/dev/null 2>&1
0 5 * * 1 $P/HomelabInfra/scripts/vault-renew.sh >/dev/null 2>&1
CRON
crontab /etc/config/crontab && /etc/init.d/crond.sh restart
crontab -l | grep 'update\|backup\|renew'
```

Vaultwarden runs its `scripts/backup.sh` first and is not updated if the backup fails.
Its backup also runs nightly at 03:00 (installed 2026-11-28).
Vault (Mondays 04:00) is backed up first by `scripts/vault-backup.sh`
(`vault/backups/vault-<date>-<version>.tar.gz`, newest 8 kept) and unsealed afterwards by
`scripts/vault-unseal.sh`, which reads the key from `vault/keys/vault-init.txt`. The same
script runs every 15 minutes with `--cron`, so Vault also reopens by itself after a NAS
reboot or container restart; it is silent unless unsealing fails (one notification per
failure, not one every 15 minutes). The key was already stored on the NAS next to Vault's
data, so this does not add a new place to steal it from. Log: `logs/Vault-update.log`.

`scripts/vault-renew.sh` (Mondays 05:00) renews every app token in `vault/tokens/*-token.txt`.
App tokens are periodic (`-period=720h`) and die after 30 days without a renewal; the apps
themselves never renew, so this job keeps them alive. If Vault is sealed or a token is already
dead, it sends a "failed" notification. Log: `logs/Vault-renew.log`.
