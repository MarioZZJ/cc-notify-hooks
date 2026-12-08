#!/usr/bin/env bash

safe_state_key() {
    local value="${1:-unknown}"
    value=$(printf '%s' "$value" | LC_ALL=C tr -c '[:alnum:]_.-' '_' | cut -c1-96)
    printf '%s' "${value:-unknown}"
}

clear_pending_call() {
    local prefix="$1" file suffix
    for file in "${prefix}"*; do
        suffix=${file#"$prefix"}
        # Pending filenames end with a timestamp and PID.
        # A longer tool ID can start with this prefix too.
        if [[ "$suffix" =~ ^[0-9]+_[0-9]+$ ]]; then
            rm -f -- "$file"
        fi
    done
}
