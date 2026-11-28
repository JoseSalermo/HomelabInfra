#!/bin/sh
# Weekly Immich + ImmichFrame update, run from QNAP cron (Mondays 01:00).
#
#   pull -> up -d -> prune, then wait for Immich to answer and report the
#   result to Home Assistant through a webhook (HA_WEBHOOK_URL in .env).
#
# Safe to run by hand. Only the `v3` tag moves (Immich ships breaking changes
# in major versions only); postgres and valkey are pinned by digest.
# Log: data/update.log

set -u
cd "$(dirname "$0")" || exit 1

# cron on QNAP starts with a minimal PATH.
PATH=/share/CACHEDEV1_DATA/.qpkg/container-station/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
LOG=./data/update.log
PING=http://127.0.0.1:2283/api/server/ping
VERSION=http://127.0.0.1:2283/api/server/version

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

version() {
    curl -s --max-time 5 "$VERSION" |
        sed -n 's/.*"major":\([0-9]*\),"minor":\([0-9]*\),"patch":\([0-9]*\).*/\1.\2.\3/p'
}

notify() { # status before after detail
    url=$(sed -n 's/^HA_WEBHOOK_URL=//p' .env 2>/dev/null)
    [ -n "$url" ] || { log "no HA_WEBHOOK_URL in .env; skipping notification"; return; }
    curl -s --max-time 10 -X POST -H 'Content-Type: application/json' \
        -d "{\"status\":\"$1\",\"before\":\"$2\",\"after\":\"$3\",\"detail\":\"$4\"}" \
        "$url" >/dev/null || log "webhook call failed"
}

mkdir -p ./data
before=$(version)
log "update start (running v${before:-unknown})"

if ! docker compose pull >> "$LOG" 2>&1; then
    log "pull failed"
    notify failed "$before" "$before" "docker compose pull failed"
    exit 1
fi

if ! docker compose up -d >> "$LOG" 2>&1; then
    log "up -d failed"
    notify failed "$before" "$(version)" "docker compose up -d failed"
    exit 1
fi

# Wait up to 5 minutes for Immich (a version bump may run DB migrations).
i=0
until curl -s --max-time 5 "$PING" | grep -q pong; do
    i=$((i + 1))
    if [ "$i" -ge 30 ]; then
        log "Immich not answering after update"
        notify failed "$before" "" "Immich did not come back within 5 minutes"
        exit 1
    fi
    sleep 10
done

docker image prune -f >> "$LOG" 2>&1
after=$(version)
log "update done (v${before:-?} -> v${after:-?})"
notify ok "$before" "$after" ""
