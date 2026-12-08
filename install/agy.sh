#!/usr/bin/env bash
# Google Antigravity 安装入口：自动选择 CLI 注册或桌面插件目录。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$REPO_ROOT/install/native.sh" agy "$@"
