#!/usr/bin/env bash
# Linux desktop notifications through the user's D-Bus session.

send_linux() {
    local title="$1" body="$2"
    local user_bus="${XDG_RUNTIME_DIR:-/run/user/$UID}/bus"
    if ! command -v notify-send >/dev/null 2>&1; then
        printf '%s\n' 'notify-send is required for Linux desktop notifications.' >&2
        return 127
    fi

    # Notification bodies can contain markup. Treat summaries as plain text.
    body=$(printf '%s' "$body" | sed -e 's/\&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "$user_bus" ]; then
        DBUS_SESSION_BUS_ADDRESS="unix:path=$user_bus" notify-send --app-name=cc-notify-hooks -- "$title" "$body"
    else
        notify-send --app-name=cc-notify-hooks -- "$title" "$body"
    fi
}
