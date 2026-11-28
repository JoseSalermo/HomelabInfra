#!/bin/sh
# Weekly Immich + ImmichFrame update (QNAP cron, Mondays 01:00).
# Wrapper around the shared script; see ../scripts/compose-update.sh.
HERE=$(cd "$(dirname "$0")" && pwd)
exec "$HERE/../scripts/compose-update.sh" Immich "$HERE"
