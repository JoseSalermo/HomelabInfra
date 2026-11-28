#!/bin/sh
# Renew every app token in vault/tokens/*-token.txt so periodic tokens
# (created with -period=720h) never reach the end of their period.
#
#   vault-renew.sh
#
# Each token renews itself (no root token needed). If Vault is sealed or a
# token is already dead, Home Assistant gets a "failed" notification via
# HA_WEBHOOK_URL in this repo's .env. Log: logs/Vault-renew.log.
# Meant for weekly QNAP cron; see README.md.

set -u
NAME="Vault tokens"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# cron on QNAP starts with a minimal PATH.
PATH=/share/CACHEDEV1_DATA/.qpkg/container-station/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$ROOT/logs"
LOG="$ROOT/logs/Vault-renew.log"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

notify() { # status changed detail
    url=$(sed -n 's/^HA_WEBHOOK_URL=//p' "$ROOT/.env" 2>/dev/null)
    [ -n "$url" ] || { log "no HA_WEBHOOK_URL in $ROOT/.env; skipping notification"; return; }
    curl -s --max-time 10 -X POST -H 'Content-Type: application/json' \
        -d "{\"service\":\"$NAME\",\"status\":\"$1\",\"changed\":\"$2\",\"detail\":\"$3\"}" \
        "$url" >/dev/null || log "webhook call failed"
}

renewed=""
failed=""
for f in "$ROOT"/vault/tokens/*-token.txt; do
    [ -f "$f" ] || continue
    app=$(basename "$f" -token.txt)
    # `vault token renew` prints the token, so keep stdout out of the log.
    if err=$(docker exec -e VAULT_TOKEN="$(cat "$f")" homelab-vault \
            vault token renew 2>&1 >/dev/null); then
        log "renewed $app"
        renewed="$renewed $app"
    else
        log "FAILED $app: $(echo "$err" | grep -m1 -iE 'error|sealed|denied|bad token')"
        failed="$failed $app"
    fi
done

renewed=${renewed# }
failed=${failed# }
if [ -n "$failed" ]; then
    notify failed "$renewed" "could not renew: $failed (Vault sealed or token expired? see logs/Vault-renew.log)"
    exit 1
fi
[ -n "$renewed" ] || { log "no token files found"; notify failed "" "no token files in vault/tokens"; exit 1; }
notify ok "$renewed" ""
