#!/usr/bin/env bash
#
# cc-notify-hooks 独立安装脚本（Claude Code 分支）
# 部署 scripts/ 到 ~/.claude/hooks/，合并 hooks 配置到 ~/.claude/settings.json
#
# 既可被 install.sh 路由调用，也可独立运行：
#   bash install/claude.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN_ROOT="${REPO_ROOT}/plugins/cc-notify-hooks"
HOOKS_DIR="${HOME}/.claude/hooks"
SCRIPTS_DIR="${HOOKS_DIR}/scripts"
STATE_DIR="${HOOKS_DIR}/state"
CONFIG_FILE="${HOOKS_DIR}/notify.json"
SETTINGS_FILE="${HOME}/.claude/settings.json"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

PLATFORM="$(uname -s)"
IS_MACOS=false
[[ "$PLATFORM" == "Darwin" ]] && IS_MACOS=true

echo "========================================="
echo "  cc-notify-hooks - Claude Code 独立安装"
echo "  平台: $PLATFORM $(uname -m)"
echo "========================================="
echo ""

# ============================================================
#  [1/4] 检查依赖
# ============================================================
echo -e "${YELLOW}[1/4]${NC} 检查依赖..."
MISSING_DEP=0
for cmd in jq curl; do
    if ! command -v "$cmd" &>/dev/null; then
        echo -e "  ${RED}✗${NC} $cmd 未安装"
        MISSING_DEP=1
    else
        echo -e "  ${GREEN}✓${NC} $cmd"
    fi
done
if [ "$MISSING_DEP" -eq 1 ]; then
    echo ""
    echo "  请先安装缺失的依赖："
    if $IS_MACOS; then
        echo "  macOS:         brew install jq curl"
    else
        echo "  Debian/Ubuntu: sudo apt install -y jq curl"
        echo "  CentOS/RHEL:   sudo yum install -y jq curl"
    fi
    exit 1
fi

# ============================================================
#  [2/4] 交互式配置
# ============================================================
echo -e "${YELLOW}[2/4]${NC} 配置推送渠道..."
echo ""

# Channel 定义：name|display_name|default_delay|credential_fields
CHANNEL_DEFS=(
    "macos|macOS 系统通知|3|"
    "bark|Bark (iOS/macOS/Android)|15|key:Bark Key;server:Bark Server [https://api.day.app]"
    "telegram|Telegram Bot|5|bot_token:Bot Token;chat_id:Chat ID"
    "pushover|Pushover|15|app_token:App Token;user_key:User Key"
    "ntfy|ntfy (开源推送)|15|topic:Topic;server:Server [https://ntfy.sh]"
    "gotify|Gotify (自建推送)|15|server:Server URL;app_token:App Token"
    "wechat|企业微信|300|webhook:Webhook URL"
    "feishu|飞书|300|webhook:Webhook URL"
    "dingtalk|钉钉|300|webhook:Webhook URL"
    "slack|Slack|300|webhook:Webhook URL"
    "discord|Discord|300|webhook:Webhook URL"
    "linux|Linux 桌面通知|3|"
)

# 读取已有配置
_read_json() {
    local key="$1" default="$2"
    if [ -f "$CONFIG_FILE" ]; then
        local val
        val=$(jq -r "$key // empty" "$CONFIG_FILE" 2>/dev/null) || true
        if [ -n "$val" ] && [ "$val" != "null" ]; then
            echo "$val"
            return
        fi
    fi
    echo "$default"
}

if [ -f "$CONFIG_FILE" ]; then
    echo -e "  ${CYAN}检测到已有配置 ($CONFIG_FILE)${NC}"
    echo ""
fi

# 旧配置迁移
if [ -f "${HOOKS_DIR}/notify.conf" ] && [ ! -f "$CONFIG_FILE" ]; then
    echo -e "  ${CYAN}检测到 v1 配置 (notify.conf)，将自动迁移${NC}"
    # 读取旧配置
    source "${HOOKS_DIR}/notify.conf"
    # 构建基础 JSON
    MIGRATE_JSON=$(jq -n \
        --arg bark_key "${BARK_KEY:-}" \
        --arg bark_server "${BARK_SERVER:-https://api.day.app}" \
        --arg qywx_webhook "${QYWX_WEBHOOK:-}" \
        --argjson bark_delay "${BARK_DELAY:-15}" \
        --argjson wechat_delay "${WECHAT_DELAY:-300}" \
        --argjson rate_limit "${RATE_LIMIT:-10}" \
        '{
            channels: {
                macos: {enabled: true, delay: 3, sound: "Glass", events: ["notification"]},
                bark: {enabled: ($bark_key != ""), delay: $bark_delay, key: $bark_key, server: $bark_server},
                wechat: {enabled: ($qywx_webhook != ""), delay: $wechat_delay, webhook: $qywx_webhook}
            },
            rate_limit: $rate_limit
        }')
    echo "$MIGRATE_JSON" > "$CONFIG_FILE"
    mv "${HOOKS_DIR}/notify.conf" "${HOOKS_DIR}/notify.conf.bak"
    echo -e "  ${GREEN}✓${NC} 已迁移，旧配置备份为 notify.conf.bak"
    echo ""
fi

DEFAULT_CHANNEL=""
if [ ! -f "$CONFIG_FILE" ]; then
    if $IS_MACOS; then
        DEFAULT_CHANNEL=macos
    elif [ "$PLATFORM" = "Linux" ] && command -v notify-send &>/dev/null; then
        DEFAULT_CHANNEL=linux
    fi
fi

# 列出 channel 让用户选择
echo "  可用的通知渠道："
echo ""
idx=1
for def in "${CHANNEL_DEFS[@]}"; do
    IFS='|' read -r name display delay _fields <<< "$def"
    current_enabled=$(_read_json ".channels.${name}.enabled" "false")
    if [ "$current_enabled" = "true" ] || [ "$name" = "$DEFAULT_CHANNEL" ]; then
        mark="${GREEN}✓${NC}"
    else
        mark=" "
    fi
    printf "  %s [%b] %2d. %-30s (默认延迟 %ss)\n" "" "$mark" "$idx" "$display" "$delay"
    idx=$((idx + 1))
done
echo ""
enter_hint="直接回车保持当前配置"
if [ "$DEFAULT_CHANNEL" = "linux" ]; then
    enter_hint="直接回车启用 Linux 桌面通知"
fi
echo -e "  ${CYAN}输入要启用的渠道编号（逗号分隔，如 1,2,7），$enter_hint${NC}"

printf "  选择: "
read -r selection

# 解析选择
ENABLED_CHANNELS='{}'
_enable_channel() {
    ENABLED_CHANNELS=$(printf '%s' "$ENABLED_CHANNELS" | jq --arg name "$1" '.[$name] = true')
}

_channel_enabled() {
    printf '%s' "$ENABLED_CHANNELS" | jq -e --arg name "$1" '.[$name] == true' >/dev/null
}

if [ -n "$selection" ]; then
    IFS=',' read -ra NUMS <<< "$selection"
    for num in "${NUMS[@]}"; do
        num=$(echo "$num" | tr -d ' ')
        if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le ${#CHANNEL_DEFS[@]} ]; then
            IFS='|' read -r name _ _ _ <<< "${CHANNEL_DEFS[$((num - 1))]}"
            _enable_channel "$name"
        fi
    done
else
    # 保持当前配置
    if [ -f "$CONFIG_FILE" ]; then
        while IFS= read -r name; do
            _enable_channel "$name"
        done < <(jq -r '.channels // {} | to_entries[] | select(.value.enabled == true) | .key' "$CONFIG_FILE" 2>/dev/null)
    elif [ -n "$DEFAULT_CHANNEL" ]; then
        _enable_channel "$DEFAULT_CHANNEL"
    fi
    # macOS fallback
    if $IS_MACOS && [ "$ENABLED_CHANNELS" = '{}' ]; then
        _enable_channel macos
    fi
fi

echo ""

# 为每个启用的 channel 收集凭证
CHANNEL_CONFIGS='{}'

for def in "${CHANNEL_DEFS[@]}"; do
    IFS='|' read -r name display delay fields <<< "$def"

    if ! _channel_enabled "$name"; then
        continue
    fi

    if [ -z "$fields" ]; then
        continue
    fi

    echo -e "  ${CYAN}配置 ${display}:${NC}"

    IFS=';' read -ra FIELD_DEFS <<< "$fields"
    for fdef in "${FIELD_DEFS[@]}"; do
        IFS=':' read -r fkey fdesc <<< "$fdef"

        # 提取默认值提示
        default_hint=""
        if [[ "$fdesc" =~ \[(.+)\] ]]; then
            default_hint="${BASH_REMATCH[1]}"
            fdesc=$(echo "$fdesc" | sed 's/ *\[.*\]//')
        fi

        current=$(_read_json ".channels.${name}.${fkey}" "$default_hint")
        if [ -n "$current" ]; then
            if [ ${#current} -gt 20 ]; then
                hint="${current:0:20}..."
            else
                hint="$current"
            fi
        else
            hint="必填"
        fi

        printf "    %s [%s]: " "$fdesc" "$hint"
        read -r input
        CHANNEL_CONFIGS=$(printf '%s' "$CHANNEL_CONFIGS" | jq \
            --arg key "${name}.${fkey}" --arg value "${input:-$current}" '.[$key] = $value')
    done
    echo ""
done

# 构建 JSON 配置
CONFIG_JSON='{"channels":{},"rate_limit":10}'

if [ -f "$CONFIG_FILE" ]; then
    CONFIG_JSON=$(jq '.channels //= {} | .rate_limit //= 10' "$CONFIG_FILE")
fi

for def in "${CHANNEL_DEFS[@]}"; do
    IFS='|' read -r name display delay fields <<< "$def"

    enabled="false"
    _channel_enabled "$name" && enabled="true"

    ch_json=$(jq --arg name "$name" --argjson enabled "$enabled" --argjson delay "$delay" '
        (if $name == "macos" then {sound: "Glass", events: ["notification"]}
         elif $name == "linux" then {events: ["notification"]}
         else {} end)
        + {delay: $delay} + (.channels[$name] // {}) + {enabled: $enabled}
    ' <<< "$CONFIG_JSON")

    # 添加凭证字段
    if [ -n "$fields" ]; then
        IFS=';' read -ra FIELD_DEFS <<< "$fields"
        for fdef in "${FIELD_DEFS[@]}"; do
            IFS=':' read -r fkey fdesc <<< "$fdef"
            val=$(printf '%s' "$CHANNEL_CONFIGS" | jq -r --arg key "${name}.${fkey}" '.[$key] // empty')

            # 尝试从已有配置读取
            if [ -z "$val" ] && [ -f "$CONFIG_FILE" ]; then
                val=$(jq -r ".channels.\"${name}\".\"${fkey}\" // empty" "$CONFIG_FILE" 2>/dev/null) || true
            fi

            # 提取方括号中的默认值
            if [ -z "$val" ] && [[ "$fdesc" =~ \[(.+)\] ]]; then
                val="${BASH_REMATCH[1]}"
            fi

            if [ -n "$val" ]; then
                ch_json=$(echo "$ch_json" | jq --arg v "$val" --arg k "$fkey" '.[$k] = $v')
            fi
        done
    fi

    CONFIG_JSON=$(echo "$CONFIG_JSON" | jq --argjson ch "$ch_json" --arg name "$name" '.channels[$name] = $ch')
done

# 写入配置文件
mkdir -p "$HOOKS_DIR"
echo "$CONFIG_JSON" | jq '.' > "$CONFIG_FILE"
echo -e "  ${GREEN}✓${NC} 配置已写入 $CONFIG_FILE"

# ============================================================
#  [3/4] 安装脚本
# ============================================================
echo -e "${YELLOW}[3/4]${NC} 安装脚本..."
mkdir -p "$STATE_DIR" "$SCRIPTS_DIR/channels"
cp -R "$PLUGIN_ROOT/scripts/." "$SCRIPTS_DIR/"
chmod +x "$SCRIPTS_DIR/notify.sh" "$SCRIPTS_DIR/clear_pending.sh" \
    "$SCRIPTS_DIR/pre_tool_use.sh" "$SCRIPTS_DIR/channels/"*.sh
echo -e "  ${GREEN}✓${NC} 脚本已复制到 $SCRIPTS_DIR"

# ============================================================
#  [4/4] 配置 hooks
# ============================================================
echo -e "${YELLOW}[4/4]${NC} 配置 hooks..."

# 生成 hooks JSON，显式指定本次安装的脚本、配置和状态目录
HOOKS_JSON=$(jq --arg scripts "$SCRIPTS_DIR" --arg config "$CONFIG_FILE" --arg state "$STATE_DIR" '
    .hooks |= with_entries(
        .value |= map(.hooks |= map(
            .command |= (
                reduce ["notify.sh", "clear_pending.sh", "pre_tool_use.sh"][] as $script (.;
                    split("\"${CLAUDE_PLUGIN_ROOT}/scripts/" + $script + "\"")
                    | join(($scripts + "/" + $script | @sh))
                )
                | "CC_NOTIFY_CONFIG=" + ($config | @sh)
                    + " CC_NOTIFY_STATE_DIR=" + ($state | @sh) + " " + .
            )
        ))
    )
' "$PLUGIN_ROOT/hooks/hooks.json")

if [ -f "$SETTINGS_FILE" ]; then
    BACKUP="${SETTINGS_FILE}.backup.$(date +%Y%m%d%H%M%S)"
    cp "$SETTINGS_FILE" "$BACKUP"
    echo "  已备份原配置到: $BACKUP"

    # 只替换本安装目录的通知 hooks；保留其他 hook、matcher 和 settings。
    jq -s --arg scripts "$SCRIPTS_DIR" --arg config "$CONFIG_FILE" --arg state "$STATE_DIR" '
        [
            ["notify.sh", "clear_pending.sh", "pre_tool_use.sh"][] as $script
            | ($scripts + "/" + $script) as $path
            | [$path, ("\"" + $path + "\""), ($path | @sh)][]
            | ., ("bash " + .)
            | ., ("CC_NOTIFY_AGENT=claude " + .)
            | ., ("CC_NOTIFY_CONFIG=" + ($config | @sh)
                + " CC_NOTIFY_STATE_DIR=" + ($state | @sh) + " " + .)
        ] as $owned_commands
        | def owned_hook:
            .command? as $command
            | (.type == "command") and ($command | type == "string")
              and any($owned_commands[];
                  . as $prefix
                  | $command == $prefix or ($command | startswith($prefix + " "))
              );
        .[1].hooks as $incoming
        | .[0]
        | .hooks = ((.hooks // {}) | with_entries(
            .value |= map(
                .hooks |= map(select(owned_hook | not))
                | select(.hooks | length > 0)
            )
        ))
        | reduce ($incoming | to_entries[]) as $event (.;
            .hooks[$event.key] = ((.hooks[$event.key] // []) + $event.value)
        )
    ' "$SETTINGS_FILE" <(printf '%s' "$HOOKS_JSON") > "${SETTINGS_FILE}.tmp"
    mv "${SETTINGS_FILE}.tmp" "$SETTINGS_FILE"

    echo -e "  ${GREEN}✓${NC} hooks 已合并到 settings.json"
else
    mkdir -p "$(dirname "$SETTINGS_FILE")"
    echo "$HOOKS_JSON" > "$SETTINGS_FILE"
    echo -e "  ${GREEN}✓${NC} 已创建 settings.json"
fi

# ============================================================
#  验证
# ============================================================
echo ""
ENABLED_COUNT=$(printf '%s' "$ENABLED_CHANNELS" | jq 'length')

if [ "$ENABLED_COUNT" -eq 0 ]; then
    echo -e "  ${YELLOW}⚠${NC} 未启用任何推送渠道"
else
    echo "  已启用的渠道："
    for def in "${CHANNEL_DEFS[@]}"; do
        IFS='|' read -r name display _ _ <<< "$def"
        if _channel_enabled "$name"; then
            delay=$(_read_json ".channels.${name}.delay" "15")
            echo -e "  ${GREEN}✓${NC} ${display} (延迟 ${delay}s)"
        fi
    done
fi

echo ""
echo "========================================="
echo -e "  ${GREEN}✅ 安装完成！${NC}"
echo ""
echo "  下一步:"
echo "  1. 测试: bash $REPO_ROOT/test_notify.sh"
echo "  2. settings.json 保存后通常自动加载用户 hooks；用 /hooks 查看，未更新时启动新会话"
echo "  3. 调试: tail -f /tmp/claude-hooks-debug.log"
echo ""
echo "  修改配置: 编辑 $CONFIG_FILE"
echo "  插件模式: claude --plugin-dir $REPO_ROOT/plugins/cc-notify-hooks"
echo "========================================="
