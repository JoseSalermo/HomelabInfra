#!/bin/sh
# Unseal the homelab-vault container with the key in vault/keys/vault-init.txt.
#
#   vault-unseal.sh            used as compose-update.sh's post-update step
#   vault-unseal.sh --cron     every-15-minutes cron: catches NAS reboots and
#                              container restarts; only notifies on failure
#
# Does nothing if Vault is already unsealed. The unseal key goes to the
# container on stdin, never on the host command line. Log: logs/Vault-update.log.
#
# Security note: the key already lives on the NAS next to Vault's data, so this
# adds no new place to steal it from; anyone with root on the NAS can open Vault
# either way.

set -u
NAME=Vault
CONTAINER=${VAULT_CONTAINER:-homelab-vault}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KEYFILE="$ROOT/vault/keys/vault-init.txt"
# cron on QNAP starts with a minimal PATH.
PATH=/share/CACHEDEV1_DATA/.qpkg/container-station/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$ROOT/logs"
LOG="$ROOT/logs/$NAME-update.log"
# Present while a --cron failure has already been notified, so a Vault that
# stays broken sends one notification, not one every 15 minutes.
FAILED_FLAG="$ROOT/logs/.vault-unseal-failed"
CRON=false
[ "${1:-}" = --cron ] && CRON=true

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

notify() { # status changed detail
    url=$(sed -n 's/^HA_WEBHOOK_URL=//p' "$ROOT/.env" 2>/dev/null)
    [ -n "$url" ] || { log "no HA_WEBHOOK_URL in $ROOT/.env; skipping notification"; return; }
    curl -s --max-time 10 -X POST -H 'Content-Type: application/json' \
        -d "{\"service\":\"$NAME\",\"status\":\"$1\",\"changed\":\"$2\",\"detail\":\"$3\"}" \
        "$url" >/dev/null || log "webhook call failed"
}

fail() {
    log "unseal FAILED: $1"
    if $CRON; then
        [ -f "$FAILED_FLAG" ] || { notify failed "" "unseal failed: $1"; touch "$FAILED_FLAG"; }
    fi
    exit 1
}

# `vault status` exit code: 0 unsealed, 2 sealed, anything else = no answer.
status() { docker exec "$CONTAINER" vault status >/dev/null 2>&1; echo $?; }

# Vault needs a few seconds after (re)start before it answers.
i=0
while s=$(status) && [ "$s" != 0 ] && [ "$s" != 2 ]; do
    i=$((i + 1))
    [ "$i" -ge 12 ] && fail "Vault is not answering (container $CONTAINER down?)"
    sleep 5
done

if [ "$s" = 0 ]; then
    rm -f "$FAILED_FLAG"
    exit 0
fi

key=$(sed -n 's/^Unseal Key 1: //p' "$KEYFILE" 2>/dev/null)
[ -n "$key" ] || fail "no 'Unseal Key 1:' line in $KEYFILE"

printf '%s' "$key" | docker exec -i "$CONTAINER" sh -c 'vault operator unseal "$(cat)"' >/dev/null 2>&1
[ "$(status)" = 0 ] || fail "vault operator unseal did not unseal (wrong key in $KEYFILE?)"

log "unsealed $CONTAINER"
rm -f "$FAILED_FLAG"
