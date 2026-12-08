#!/usr/bin/env bash
# Adapt Antigravity's synchronous, camelCase hook protocol to the shared notifier.

# Emit the host response even when the dispatch subshell fails.
set +e

dispatch() (
    set -euo pipefail
    command -v jq >/dev/null 2>&1 || exit 0

    local script_dir event_data session_key handoff_file tool_name tool_id reason
    local handoff_at now summary transcript_path
    script_dir="$(cd "$(dirname "$0")" && pwd)"
    source "${script_dir}/lib/state_key.sh"

    event_data=$(jq -ces --arg action "$1" '
        def text: select(type == "string" and length > 0);
        select(length == 1) | .[0] | objects
        | select(.conversationId | text)
        | select((.parentConversationId // "") == ""
            and ((.rootConversationId // "") == "" or .rootConversationId == .conversationId))
        | {
            session_id: .conversationId,
            cwd: ((.cwd | text) // (.workspacePaths[0] | text)? // ""),
            model: .modelName,
            transcript_path: .transcriptPath,
            hook_event_name: .hookEventName
        } + (if $action == "pre-invocation" and (.invocationNum // 0) == 0 then
            {prompt: .lastUserInput}
        elif $action == "pre-tool-use" or $action == "post-tool-use" then
            {tool_use_id: .toolCall.id, tool_name: .toolCall.name, tool_input: .toolCall.args}
        elif $action == "stop" then
            {
                termination_reason: ((.terminationReason // "") | ltrimstr("EXECUTOR_TERMINATION_REASON_")),
                fully_idle: .fullyIdle,
                last_assistant_message: .finalModelOutput,
                error: .error
            }
        else {} end)
    ')

    export CC_NOTIFY_AGENT=agy
    local config_dir="${GEMINI_HOME:-${HOME}/.gemini}/cc-notify-hooks"
    if [ -z "${CC_NOTIFY_CONFIG:-}" ]; then
        if [ -n "${PLUGIN_DATA:-}" ] && [ -f "${PLUGIN_DATA}/notify.json" ]; then
            export CC_NOTIFY_CONFIG="${PLUGIN_DATA}/notify.json"
        elif [ -f "${config_dir}/notify.json" ]; then
            export CC_NOTIFY_CONFIG="${config_dir}/notify.json"
        fi
    fi
    export CC_NOTIFY_STATE_DIR="${CC_NOTIFY_STATE_DIR:-${PLUGIN_DATA:-$config_dir}/state}"
    umask 077

    clear_pending() {
        bash "${script_dir}/clear_pending.sh" "$@" <<< "$event_data"
    }

    session_key=$(safe_state_key "$(jq -r '.session_id' <<< "$event_data")")
    handoff_file="${CC_NOTIFY_STATE_DIR}/handoff_${session_key}"
    case "$1" in
        pre-invocation)
            clear_pending
            ;;
        pre-tool-use)
            tool_name=$(jq -r '.tool_name // empty' <<< "$event_data")
            case "$tool_name" in
                ask_question)
                    jq -e '.tool_input.questions | arrays | length > 0' <<< "$event_data" >/dev/null || exit 0
                    # Queue synchronously so PostToolUse can cancel immediately.
                    # notify.sh starts the delayed sender in a separate session.
                    bash "${script_dir}/notify.sh" notification user_input <<< "$event_data"
                    ;;
                exit_plan_mode)
                    clear_pending
                    date +%s > "$handoff_file"
                    ;;
                *)
                    clear_pending
                    ;;
            esac
            ;;
        post-tool-use)
            tool_name=$(jq -r '.tool_name // empty' <<< "$event_data")
            if [ "$tool_name" = "ask_question" ]; then
                tool_id=$(jq -r '.tool_use_id // empty' <<< "$event_data")
                clear_pending user_input "${tool_id:-no-call}"
            else
                clear_pending notification
            fi
            ;;
        stop)
            reason=$(jq -r '.termination_reason' <<< "$event_data")
            if [ "$reason" = "USER_CANCELED" ]; then
                clear_pending
                rm -f "$handoff_file"
                exit 0
            fi

            if [ -f "$handoff_file" ]; then
                IFS= read -r handoff_at < "$handoff_file" || handoff_at=""
                rm -f "$handoff_file"
                now=$(date +%s)
                # Discard stale markers from a handoff that never reached Stop.
                if [[ "$handoff_at" =~ ^[1-9][0-9]{0,10}$ ]] &&
                   (( now >= handoff_at && now - handoff_at < 60 )); then
                    exit 0
                fi
            fi
            jq -e '.fully_idle != false' <<< "$event_data" >/dev/null || exit 0

            case "$reason" in
                ERROR|MAX_INVOCATIONS|MAX_FORCED_INVOCATIONS|MAX_TOKEN_BUDGET_EXCEEDED)
                    event_data=$(jq -c --arg reason "$reason" '
                        .error |= (if . == null or . == "" then "任务停止（" + $reason + "）" else . end)
                    ' <<< "$event_data")
                    bash "${script_dir}/notify.sh" notification error <<< "$event_data"
                    ;;
                NO_TOOL_CALL|INJECTED_RESPONSE)
                    summary=$(jq -r '.last_assistant_message // empty' <<< "$event_data")
                    if [ -z "$summary" ]; then
                        transcript_path=$(jq -r '.transcript_path // empty' <<< "$event_data")
                        case "$transcript_path" in
                            "~/"*) transcript_path="$HOME/${transcript_path:2}" ;;
                        esac
                        if [ -f "$transcript_path" ] && [ -r "$transcript_path" ]; then
                            # Bound the read even when a transcript line is large or incomplete.
                            summary=$(tail -c 262144 -- "$transcript_path" | tail -n 100 | jq -Rrs '
                                [split("\n")[] | fromjson? | objects
                                 | select(.type == "PLANNER_RESPONSE" or .type == "EXECUTOR_RESPONSE")
                                 | .content | strings | select(length > 0)] | last // empty
                            ') || summary=""
                        fi
                        event_data=$(jq -c --arg summary "${summary:0:4096}" '
                            .last_assistant_message = $summary
                        ' <<< "$event_data")
                    fi
                    bash "${script_dir}/notify.sh" stop <<< "$event_data"
                    ;;
            esac
            ;;
    esac
)

dispatch "${1:-}" >/dev/null 2>&1
case "${1:-}" in
    pre-tool-use) printf '%s\n' '{"decision":"allow"}' ;;
    *) printf '%s\n' '{}' ;;
esac
exit 0
