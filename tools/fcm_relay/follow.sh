#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$#" -ne 2 ]; then
    echo "Usage: $0 up|pair|up-fcm|pair-fcm HOST" >&2
    exit 2
fi
action=$1
host=$2
export FOLLOW_PORT="${FOLLOW_PORT:-8787}"
case "$action" in
    up|pair) set -- docker compose -f compose.yaml ;;
    up-fcm|pair-fcm)
        set -- docker compose -p revenera-follow-fcm -f compose.yaml -f compose.fcm.yaml ;;
    *) exit 2 ;;
esac
case "$action" in
    up|up-fcm) "$@" up -d --build --wait --wait-timeout 120 ;;
esac
"$@" exec -T follow python3 -B docker_poll.py pair "$host" "$FOLLOW_PORT"
