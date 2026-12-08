#!/usr/bin/env bash
# 原生插件安装入口，支持 dsh、Magpie 与 Google Antigravity。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:?请指定 dsh、magpie 或 agy}"
case "$TARGET" in
    dsh|magpie|agy) ;;
    *) echo "支持的目标: dsh, magpie, agy" >&2; exit 1 ;;
esac
for dependency in bash jq curl; do
    command -v "$dependency" >/dev/null 2>&1 || {
        echo "请先安装 $dependency" >&2
        exit 1
    }
done

initialize_agy_config() (
    local config_file="$1" template="$2" destination="${3:-}" config_dir candidate parent staged_config
    umask 077
    config_dir="$(dirname "$config_file")"
    if [ -n "$destination" ]; then
        # 通知配置单独保存，桌面插件更新时会整体替换插件目录。
        if [[ "$config_file" != "$destination/"* ]]; then
            mkdir -p "$config_dir"
        fi
        candidate="$config_file"
        while :; do
            parent="$(dirname "$candidate")"
            if [[ "$candidate" == "$destination/"* || "$(cd "$parent" && pwd -P)/" == "$destination/"* ]]; then
                echo "请将通知配置放在 Antigravity 插件目录之外: $config_file" >&2
                return 1
            fi
            [ -L "$candidate" ] && [ -e "$candidate" ] || break
            candidate="$(readlink "$candidate")"
            [[ "$candidate" == /* ]] || candidate="$parent/$candidate"
        done
    fi
    if [ -e "$config_file" ] || [ -L "$config_file" ]; then
        return
    fi

    mkdir -p "$config_dir"
    staged_config="$(mktemp "$config_dir/.notify.XXXXXX")"
    trap 'rm -f -- "$staged_config"' EXIT
    cat "$template" > "$staged_config"
    # 同时运行的安装器只会有一个成功创建配置，其他安装器保留已创建的文件。
    if ! link "$staged_config" "$config_file" 2>/dev/null &&
       [ ! -e "$config_file" ] && [ ! -L "$config_file" ]; then
        echo "无法初始化通知配置: $config_file" >&2
        return 1
    fi
)

publish_agy_plugin() {
    local staged="$1" destination="$2"
    if [ -L "$destination" ] || { [ -e "$destination" ] && [ ! -d "$destination" ]; }; then
        echo "Antigravity 插件路径应为实际目录: $destination" >&2
        return 1
    fi

    # 已安装的非空目录需要系统的原子交换操作。交换后的旧目录随暂存区清理。
    case "$(uname -s)" in
        Darwin)
            /usr/bin/ruby - "$staged" "$destination" <<'RUBY'
require "fiddle"

source, destination = ARGV
begin
  File.rename(source, destination)
rescue Errno::EEXIST, Errno::ENOTEMPTY
  rename_swap = 2
  rename = Fiddle::Function.new(
    Fiddle::Handle::DEFAULT["renamex_np"],
    [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT],
    Fiddle::TYPE_INT
  )
  if rename.call(source, destination, rename_swap) != 0
    raise SystemCallError.new("无法替换 Antigravity 插件目录 #{destination}", Fiddle.last_error)
  end
end
RUBY
            ;;
        Linux)
            if [ ! -e "$destination" ] && mv -T -- "$staged" "$destination" 2>/dev/null; then
                return
            fi
            if mv --exchange --no-copy -T -- "$staged" "$destination" 2>/dev/null; then
                return
            fi
            if ! command -v python3 >/dev/null 2>&1; then
                echo "原子替换 Antigravity 插件目录需要支持 --exchange 的 mv 或 Python 3。" >&2
                return 1
            fi
            python3 - "$staged" "$destination" <<'PYTHON'
import ctypes
import os
import sys

source, destination = sys.argv[1:]
at_fdcwd = -100
rename_exchange = 2
rename = ctypes.CDLL(None, use_errno=True).renameat2
rename.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
rename.restype = ctypes.c_int
if rename(at_fdcwd, os.fsencode(source), at_fdcwd, os.fsencode(destination), rename_exchange):
    error = ctypes.get_errno()
    sys.exit(f"无法替换 Antigravity 插件目录 {destination}: {os.strerror(error)}")
PYTHON
            ;;
        *)
            echo "Antigravity 桌面安装器支持 macOS 和 Linux。" >&2
            return 1
            ;;
    esac
}

install_agy_desktop() (
    local source="$1" config_file="$2" plugins_dir="$3"
    local destination staging staged file mode dir channel_files
    # 仅安装 Antigravity 使用的文件，包括配置技能所引用的渠道测试入口。
    local files=(
        .antigravity-plugin/plugin.json hooks.json assets/icon.png config/notify.example.json
        skills/config/SKILL.md README.md LICENSE test_notify.sh
        scripts/{agy_hook,clear_pending,notify,pre_tool_use}.sh
        scripts/lib/{notify_format,send_queue,state_key}.sh
    )
    for dir in "$source" "$source"/{.antigravity-plugin,assets,config,skills,skills/config,scripts,scripts/channels,scripts/lib}; do
        if [ ! -d "$dir" ] || [ -L "$dir" ]; then
            echo "缺少 Antigravity 插件目录或目录为软链: $dir" >&2
            return 1
        fi
    done
    # 示例配置列出默认渠道，另随包提供 cmux。
    if [ -L "$source/config/notify.example.json" ]; then
        echo "配置模板不能是软链: $source/config/notify.example.json" >&2
        return 1
    fi
    channel_files="$(jq -er '
        (.channels | keys) + ["cmux"] | unique[] |
        if test("^[a-z][a-z0-9_]*$") then "scripts/channels/\(.).sh"
        else error("无效的通知渠道名") end
    ' "$source/config/notify.example.json")"
    while IFS= read -r file; do
        files+=("$file")
    done <<< "$channel_files"

    mkdir -p "$plugins_dir"
    plugins_dir="$(cd "$plugins_dir" && pwd -P)"
    destination="$plugins_dir/cc-notify-hooks"
    source="$(cd "$source" && pwd -P)"
    if [[ "$source/" == "$destination/"* || "$destination/" == "$source/"* ]] ||
       [ "$source" -ef "$destination" ]; then
        echo "Antigravity 插件部署目录与仓库插件目录重叠: $destination" >&2
        return 1
    fi
    staging="$(mktemp -d "$plugins_dir/.cc-notify-hooks.XXXXXX")"
    trap 'rm -rf -- "$staging"' EXIT
    staged="$staging/plugin"
    mkdir -p "$staged"
    for file in "${files[@]}"; do
        if [ ! -f "$source/$file" ] || [ -L "$source/$file" ]; then
            echo "缺少 Antigravity 插件文件或文件为软链: $source/$file" >&2
            return 1
        fi
        if [[ "$file" == */* ]]; then
            mkdir -p "$staged/${file%/*}"
        fi
        case "$file" in
            scripts/lib/notify_format.sh|scripts/lib/state_key.sh) mode=0644 ;;
            *.sh) mode=0755 ;;
            *) mode=0644 ;;
        esac
        install -m "$mode" "$source/$file" "$staged/$file"
    done

    initialize_agy_config "$config_file" "$staged/config/notify.example.json" "$destination"
    publish_agy_plugin "$staged" "$destination"
    echo "已部署 Google Antigravity 插件: $destination"
)

if [ "$TARGET" = "agy" ]; then
    GEMINI_HOME_DIR="${GEMINI_HOME:-${HOME}/.gemini}"
    GEMINI_CONFIG_PATH="${GEMINI_CONFIG_DIR:-$GEMINI_HOME_DIR/config}"
    CONFIG_FILE="${CC_NOTIFY_CONFIG:-$GEMINI_HOME_DIR/cc-notify-hooks/notify.json}"
    [[ "$CONFIG_FILE" == /* ]] || CONFIG_FILE="$PWD/$CONFIG_FILE"
    [[ "$GEMINI_CONFIG_PATH" == /* ]] || GEMINI_CONFIG_PATH="$PWD/$GEMINI_CONFIG_PATH"
    PLUGIN_DIR="$REPO_ROOT/plugins/cc-notify-hooks"
    if command -v agy >/dev/null 2>&1; then
        initialize_agy_config "$CONFIG_FILE" "$PLUGIN_DIR/config/notify.example.json"
        agy plugin install "$PLUGIN_DIR"
        echo "已通过 agy 注册 Google Antigravity 插件。"
    else
        install_agy_desktop "$PLUGIN_DIR" "$CONFIG_FILE" "$GEMINI_CONFIG_PATH/plugins"
    fi
    echo "通知配置: $CONFIG_FILE"
    echo "编辑配置以选择渠道、凭证和延迟。"
    exit 0
fi

if [ "$TARGET" = "dsh" ]; then
    DSH_HOME_DIR="${DSH_HOME:-${HOME}/.dsh}"
    PATCH_FILE="${DSH_HOME_DIR}/cordis.patch.yml"
    if [ -f "$PATCH_FILE" ] &&
       grep -Eq "^[[:space:]]*(-[[:space:]]*)?id:[[:space:]]*['\"]?cc-notify-hooks['\"]?([[:space:]]*(#.*)?)?$" "$PATCH_FILE"; then
        PLUGIN_LINK="${HOME}/node_modules/@dsh-local/dsh-cc-notify"
        mkdir -p "$(dirname "$PLUGIN_LINK")"
        ln -sfn "$REPO_ROOT/plugins/cc-notify-hooks/dsh-plugin" "$PLUGIN_LINK"
        echo "已更新 dsh-notify-hooks；保留旧安装的软链名称: $PLUGIN_LINK"
        echo "继续使用 $PATCH_FILE 中的 cc-notify-hooks 注册及其配置。"
        echo "已有通知配置和 stateDir 保持不变；本地安装引用本仓库，请保留该目录。"
        echo "重新启动对应 dsh 宿主以加载更新后的模块。"
        exit 0
    fi
    CONFIG_FILE="${CC_NOTIFY_CONFIG:-${DSH_HOME_DIR}/cc-notify-hooks/notify.json}"
else
    CONFIG_FILE="${CC_NOTIFY_CONFIG:-${HOME}/.config/cc-notify-hooks/notify.json}"
fi

command -v "$TARGET" >/dev/null 2>&1 || {
    echo "请先安装 $TARGET" >&2
    exit 1
}

if [ ! -f "$CONFIG_FILE" ]; then
    (umask 077
        mkdir -p "$(dirname "$CONFIG_FILE")"
        cp "$REPO_ROOT/plugins/cc-notify-hooks/config/notify.example.json" "$CONFIG_FILE"
    )
fi

case "$TARGET" in
    dsh)
        PROFILE="${2:-web}"
        dsh plugin --profile "$PROFILE" add "$REPO_ROOT/plugins/cc-notify-hooks"
        echo "已注册 dsh-notify-hooks 到 $PROFILE；未启用 HMR 的 profile 请重新启动。"
        echo "桌面版使用: bash install.sh dsh desktop"
        ;;
    magpie)
        magpie plugin add "$REPO_ROOT"
        OPTIONS=$(jq -n --arg config "$CONFIG_FILE" '{configPath: $config, gatewayTimeoutMs: 3000}')
        magpie plugin options "$REPO_ROOT" "$OPTIONS"
        echo "已注册 Magpie 网关 hook 插件 agent-notify-hooks。"
        ;;
esac

echo "通知配置: $CONFIG_FILE"
echo "编辑配置以选择渠道、凭证和延迟；本地安装引用本仓库，请保留该目录。"
