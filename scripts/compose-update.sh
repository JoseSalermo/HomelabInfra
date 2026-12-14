#!/bin/sh
# Update one docker compose stack on the QNAP and report to Home Assistant.
#
#   compose-update.sh <name> <stack dir> [pre-update hook] [post-update hook]
#
#   1. optional pre-update hook (path relative to the stack dir, run with bash);
#      if it fails, nothing is updated
#   2. docker compose pull + up -d (only containers with a new image are recreated)
#   3. wait up to 5 min until every container is running and, if it has a
#      health check, healthy
#   4. optional post-update hook (same rules; e.g. unseal Vault); if it fails,
#      the run is reported as failed
#   5. docker image prune
#   6. POST {service,status,changed,detail} to HA_WEBHOOK_URL from
#      HomelabInfra/.env (Home Assistant turns it into a phone notification)
#
# Log: HomelabInfra/logs/<name>-update.log. Meant for QNAP cron; see README.md.

set -u
USAGE='usage: compose-update.sh <name> <stack dir> [pre-update hook] [post-update hook]'
NAME=${1:?$USAGE}
DIR=${2:?$USAGE}
HOOK=${3:-}
POST_HOOK=${4:-}

ROOT=$(cd "$(dirname "$0")/.." && pwd)
# cron on QNAP starts with a minimal PATH.
PATH=/share/CACHEDEV1_DATA/.qpkg/container-station/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$ROOT/logs"
LOG="$ROOT/logs/$NAME-update.log"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

notify() { # status changed detail
    url=$(sed -n 's/^HA_WEBHOOK_URL=//p' "$ROOT/.env" 2>/dev/null)
    [ -n "$url" ] || { log "no HA_WEBHOOK_URL in $ROOT/.env; skipping notification"; return; }
    curl -s --max-time 10 -X POST -H 'Content-Type: application/json' \
        -d "{\"service\":\"$NAME\",\"status\":\"$1\",\"changed\":\"$2\",\"detail\":\"$3\"}" \
        "$url" >/dev/null || log "webhook call failed"
}

fail() { log "FAILED: $1"; notify failed "" "$1"; exit 1; }

# "container=image-id" for every container in the stack, sorted.
snapshot() {
    for id in $(docker compose ps -q); do
        docker inspect -f '{{.Name}}={{.Image}}' "$id"
    done | sed 's|^/||' | sort
}

# Containers that are not running, or not healthy (when they have a check).
unhealthy() {
    for id in $(docker compose ps -q); do
        docker inspect -f '{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}healthy{{end}}' "$id"
    done | sed 's|^/||' | grep -v ' running healthy$'
}

# Names of containers whose "name=image-id" line in $after is not in $before,
# i.e. that were updated. Kept out of grep (QNAP's BusyBox grep -F does not
# split a multi-line pattern) and out of case-inside-$() (QNAP's sh is an old
# bash, 3.2-4.2, that cannot parse that).
updated_names() {
    printf '%s\n' "$after" | while IFS= read -r line; do
        found=no
        for b in $before; do
            [ "$b" = "$line" ] && found=yes
        done
        [ "$found" = no ] && printf '%s\n' "${line%%=*}"
    done
    return 0
}

cd "$DIR" || fail "stack folder $DIR not found"
log "update start ($DIR)"

if [ -n "$HOOK" ]; then
    bash "$HOOK" >> "$LOG" 2>&1 || fail "pre-update step $HOOK failed; nothing was updated"
    log "pre-update step $HOOK ok"
fi

before=$(snapshot)
docker compose pull >> "$LOG" 2>&1 || fail "docker compose pull failed"
docker compose up -d >> "$LOG" 2>&1 || fail "docker compose up -d failed"

i=0
while bad=$(unhealthy) && [ -n "$bad" ]; do
    i=$((i + 1))
    [ "$i" -ge 30 ] && fail "not healthy after 5 minutes: $(echo "$bad" | tr '\n' ' ')"
    sleep 10
done

if [ -n "$POST_HOOK" ]; then
    bash "$POST_HOOK" >> "$LOG" 2>&1 || fail "post-update step $POST_HOOK failed"
    log "post-update step $POST_HOOK ok"
fi

after=$(snapshot)
changed=$(updated_names | tr '\n' ' ' | sed 's/ $//')

docker image prune -f >> "$LOG" 2>&1
log "update done (updated: ${changed:-none})"
notify ok "$changed" ""
