#!/usr/bin/env bash
# A detached worker sends each channel only while its pending marker exists.
set -euo pipefail

channels_dir="$1"
config_file="$2"
pending_file="$3"
queue="$4"
event_json="$CC_NOTIFY_QUEUE_EVENT"
unset CC_NOTIFY_QUEUE_EVENT
elapsed=0

trap 'rm -f "$pending_file"' EXIT
title=$(jq -r '.title' <<< "$event_json")
body=$(jq -r '.body' <<< "$event_json")
while read -r channel delay; do
    wait_time=$((delay - elapsed))
    if [ "$wait_time" -gt 0 ]; then
        sleep "$wait_time"
        elapsed=$delay
    fi

    [ -f "$pending_file" ] || exit 0
    source "${channels_dir}/${channel}.sh"
    channel_config=$(jq -c --arg name "$channel" '.channels[$name]' "$config_file" 2>/dev/null || echo '{}')
    "send_${channel}" "$title" "$body" "$channel_config" "$event_json" || true
done <<< "$queue"
