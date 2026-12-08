# cc-notify-hooks

为 Claude Code、ChatGPT Codex、Google Antigravity、DeepSeek Harness、Magpie 与 Reasonix 提供 12 个标准渠道的分级延迟通知，另附 cmux 渠道。原生宿主的会话活动和 Magpie 的后续网关请求会清理同会话的待发通知。

## 技术栈

- **语言**: Bash（核心脚本）+ JavaScript（DeepSeek Harness 原生插件与 Magpie 网关适配）
- **依赖**: `jq`（JSON 解析）和 `curl`（HTTP 请求）。macOS 桌面通知使用 `osascript`，Linux 使用 `notify-send` 和运行用户的 D-Bus 桌面通知服务
- **集成**: Claude Code、ChatGPT Codex、Google Antigravity 与 Reasonix 的生命周期 hooks，DeepSeek Harness 的 Cordis 事件与服务，Magpie 的异步网关 hooks

## 项目结构

```
package.json                                      # Magpie 网关插件 agent-notify-hooks
adapters/magpie/hooks.mjs                         # 异步网关 onRequest / onResponse
plugins/cc-notify-hooks/                          # 共用插件根目录
├── .claude-plugin/plugin.json
├── .codex-plugin/plugin.json
├── .antigravity-plugin/plugin.json
├── reasonix-plugin.json                          # Reasonix 原生插件清单
├── package.json                                  # DeepSeek Harness 包 dsh-notify-hooks
├── dsh-plugin/                                   # Cordis 模块与补丁
├── hooks.json                                    # Antigravity 生命周期 hooks
├── hooks/hooks.json                              # Claude Code hooks
├── hooks/codex-hooks.json                         # ChatGPT Codex hooks
├── scripts/agy_hook.sh                            # Antigravity 事件桥接
├── scripts/notify.sh                              # 过滤、格式化和分级延迟分发
├── scripts/clear_pending.sh                       # 清理会话或工具请求的待发通知
├── scripts/pre_tool_use.sh                        # 提问工具分发
├── scripts/channels/                             # 12 个标准渠道与 cmux
├── config/notify.example.json
├── skills/config/SKILL.md
└── test_notify.sh
install.sh                                        # 安装路由
install/{claude,codex,agy,dsh,reasonix,native}.sh    # 各宿主安装器，Magpie 走 native.sh
docs/                                             # GitHub Pages、安装与兼容性指南、dsh 索引
```

根目录的 `scripts`、`hooks`、`config`、`skills`、`test_notify.sh` 链接到插件子目录。根目录的 `AGENTS.md` 链接到本文件。

## 常用命令

```bash
# 安装
bash install.sh                  # 交互选择安装目标
bash install.sh agy
bash install.sh dsh web
bash install.sh magpie
bash install.sh reasonix

# 测试
bash test_notify.sh agy          # Antigravity 清单与事件适配
bash test_notify.sh codex-plugin-hooks
bash test_notify.sh user-input
bash test_notify.sh state
bash test_notify.sh render
bash test_notify.sh agents
node plugins/cc-notify-hooks/dsh-plugin/test/plugin.test.mjs  # dsh 插件单元测试

# 宿主校验与本地插件
claude plugin validate ./plugins/cc-notify-hooks
agy plugin validate ./plugins/cc-notify-hooks
claude --plugin-dir ./plugins/cc-notify-hooks
agy plugin install ./plugins/cc-notify-hooks
reasonix plugin install ./plugins/cc-notify-hooks --link --yes
```

`bash test_notify.sh`、指定渠道名、`hook` 和 `codex` 会按实际配置尝试发送通知。

## 核心机制

- **分级延迟**: 短通知（秒级，如 macOS、Linux、Bark、Telegram）→ 长通知（分钟级，如企业微信、飞书、钉钉、Slack）
- **Pending 取消**: 发送前创建标记文件，用户响应时清除，后台进程检查标记决定是否发送
- **速率限制**: 同类事件默认 10 秒内不重复推送
- **事件过滤**: 跳过子 agent、Stop 循环保护、/exit 静默

## 配置

共享配置查找顺序见[配置指南](docs/configuration.md#配置文件位置)。`notify.sh` 优先使用 `CC_NOTIFY_CONFIG` 指定的现有文件，再检查宿主数据目录和用户配置目录。Antigravity 桥接在共享链之前优先检查自己的插件数据目录和 `GEMINI_HOME` 下的配置。dsh 的 `configFile` 和 Magpie 的 `configPath` 可显式绑定配置路径。

```json
{
  "channels": {
    "channel_name": {
      "enabled": true,
      "delay": 3,
      "events": ["notification", "stop"]
    }
  },
  "rate_limit": 10
}
```

## 开发注意

- 渠道脚本定义 `send_<channel>` 函数，参数依次为标题、短正文、渠道配置 JSON 和归一事件 JSON
- 渠道发送用 `|| true` 包裹，单个失败不影响其他渠道
- 模板启用 `macos` 和 `linux`，延迟均为 3 秒，默认订阅 `notification`。按脚本运行的操作系统分发对应桌面渠道。通过 SSH 在 Linux 上运行时，只能通知远端主机上该用户可访问的桌面会话。无可用桌面通知服务时可启用手机渠道
- 无配置文件时，macOS 和装有 `notify-send` 的 Linux 仍会为 `notification` 尝试发送 3 秒桌面提醒

## 开发规范

### 插件开发

**Claude Code**:
- 清单 `.claude-plugin/plugin.json`，hook 配置 `hooks/hooks.json`
- 路径引用 `${CLAUDE_PLUGIN_ROOT}`（插件根）和 `${CLAUDE_PLUGIN_DATA}`（持久数据）
- 插件变更后从仓库根目录运行 `claude plugin validate ./plugins/cc-notify-hooks`；本地测试使用 `claude --plugin-dir ./plugins/cc-notify-hooks`
- skill 交互注意 AskUserQuestion 限制：每个问题 2-4 个选项

**ChatGPT Codex**

- 清单 `.codex-plugin/plugin.json`，hook 配置 `hooks/codex-hooks.json`
- hook 命令以会话 `cwd` 执行，通过 `PLUGIN_ROOT` 定位脚本，`PLUGIN_DATA` 保存用户配置与状态
- Marketplace 使用 `.agents/plugins/marketplace.json`，保留 `installation`、`authentication`、`category` 策略字段
- CLI 0.169.0 默认开启 hooks。此前关闭过时可在 `${CODEX_HOME:-~/.codex}/config.toml` 的 `[features]` 中恢复 `hooks = true`。`codex_hooks` 是旧别名
- 审批使用 `PermissionRequest`，共享脚本兼容 Codex 的 `prompt` 与 Claude 的 `message`。插件安装及脚本变化后通过 `/hooks` 或桌面设置审阅

**Google Antigravity**

- `.antigravity-plugin/plugin.json` 使用官方 schema。插件根目录的 `hooks.json` 为具名 hook 组，工具事件带 `matcher`，命令从插件根目录以 `./scripts/agy_hook.sh` 定位
- 桥接器归一 camelCase 载荷、过滤子代理及内部回合流转并按会话清理。配置和状态目录优先使用宿主注入的 `PLUGIN_DATA`，也可指定 `CC_NOTIFY_CONFIG` 和 `CC_NOTIFY_STATE_DIR`
- hook 必须以退出码 0 返回一个 JSON 对象。`PreToolUse` 返回 `{"decision":"allow"}` 并交由宿主权限策略判断，其他事件返回 `{}`。延迟发送与 hook 进程组分离并关闭继承的标准流
- 专项检查使用 `bash test_notify.sh agy`。有 `agy` 时运行 `agy plugin validate ./plugins/cc-notify-hooks --json`，核对多宿主目录的诊断

**Reasonix**:
- 清单 `reasonix-plugin.json`（`reasonix.io/plugin/v2`，严格解析：不允许 author/license/keywords 等未知字段）
- hook 用 exec form（`command: "bash"` + `args`）+ `payloadFormat: "claude"`——exec+claude 组合豁免插件根路径拼接，脚本才能收到 Claude 形状 stdin（`hook_event_name`/`session_id`/`message`/`notification_type`…）
- Reasonix 支持 11 个事件：PreToolUse/PostToolUse/UserPromptSubmit/Stop/Notification/SessionStart/SessionEnd/SubagentStop/PreCompact/PostLLMCall/PermissionRequest
- 审批等待触发 `Notification`（`notification_type=permission_prompt`），提问工具叫 `ask`（Claude 名 `AskUserQuestion`，输入 schema 与 notify.sh 解析兼容）
- 安装/验证：`reasonix plugin install <dir> --dry-run`（看 compatibility）→ `--link --yes` → `reasonix hook list --json` / `reasonix doctor capabilities --json`
- 原生 hook 的 stdin 用 `event`/`sessionId`/`lastAssistantText` 字段（脚本已兜底兼容）；插件导入格式才带 `hook_event_name`
- hooks 在会话构建时加载：改配置后要重启会话，`/new` 不会重载

**DeepSeek Harness（dsh）**

- 从插件目录的 `package.json` 读取包名 `dsh-notify-hooks` 与 `dsh.bundle.patch`。新安装通过 `dsh plugin --profile <profile> add <插件目录>` 注册
- `session/event` 的审批事件使用请求 ID 排队和取消。`user-questions/request` 透传 `next()`，返回后清理。最终 `turn/end` 用于区分正常完成、异常和取消
- 旧 home 级 `cc-notify-hooks` 条目继续使用 `~/node_modules/@dsh-local/dsh-cc-notify` 兼容链接。安装器会复用该注册，保留 `configFile` 和 `stateDir`
- 通过 `node plugins/cc-notify-hooks/dsh-plugin/test/plugin.test.mjs` 验证事件和脚本调用

**Magpie**

- 仓库根包 `agent-notify-hooks` 的 `magpie.hooks` 指向 `adapters/magpie/hooks.mjs`，通过异步 `onRequest` / `onResponse` 观察网关请求
- 完整文本响应和请求异常使用 `notification`。同会话新请求清理上次的待发通知，缺少会话 ID、子代理和工具调用响应按[兼容性说明](docs/compatibility.md#magpie)过滤
- 安装器绑定 `configPath` 和 `gatewayTimeoutMs: 3000`。本地安装引用仓库根目录

**共享脚本**

- `CC_NOTIFY_AGENT` 优先指定显示名称。共享脚本还识别 Reasonix 和 dsh 环境，以及 Antigravity 与 Claude Code 的 transcript 路径
- `CC_NOTIFY_STATE_DIR` 覆盖默认状态目录。共享脚本优先使用插件数据目录，兜底为 `~/.claude/hooks/state`。通知与清理应指向同一目录，待发标记按会话和适用的工具调用 ID 隔离

### 版本与发布

- 版本号遵循语义化版本（MAJOR.MINOR.PATCH）
- 更新版本号前必须向用户确认目标版本号，不得自行决定
- 同步更新根目录 `package.json`、`.claude-plugin/marketplace.json`、`.agents/plugins/marketplace.json`
- 同步更新 `plugins/cc-notify-hooks/` 下的 `.claude-plugin/plugin.json`、`.codex-plugin/plugin.json`、`.antigravity-plugin/plugin.json`、`reasonix-plugin.json`、`package.json`、`dsh-plugin/package.json`。根目录的 Claude 与 Codex 插件清单链接到这里
- 发布后在 `docs/dsh-index.json` 添加新版本、发布提交和发布时间，保留旧版本条目。同步 `docs/index.html` 的发布链接。文档引用索引查询版本对应的提交
- 功能变更须同步更新 README、适用的指南与 `docs/index.html`（GitHub Pages）
- 发布流程：commit → push → `gh release create vX.Y.Z`

### README 维护

- 新增功能必须更新 README 的对应章节（配置、文件结构等）
- 用户不一定需要重启 Claude Code，`/reload-plugins` 即可刷新插件

## 参考文档

- [Claude Code 插件开发指南](https://code.claude.com/docs/en/plugins.md)
- [Claude Code 插件参考](https://code.claude.com/docs/en/plugins-reference.md)
- [Codex Hooks 文档](https://developers.openai.com/codex/hooks)
- [Codex 配置参考](https://developers.openai.com/codex/config-reference)
- [Antigravity 插件开发](https://antigravity.google/docs/build-plugins)
- [Antigravity Hooks](https://antigravity.google/docs/hooks)
- [Reasonix 插件包文档](https://github.com/esengine/DeepSeek-Reasonix/blob/main-v2/docs/PLUGIN_PACKAGES.md)
- [Reasonix Desktop Hooks 文档](https://github.com/esengine/DeepSeek-Reasonix/blob/main-v2/docs/DESKTOP_HOOKS.zh-CN.md)
- dsh 拦截点 Agent Note：`~/.dsh/source/current/.agents/notes/implemented/feature/2026-06-30-interception-extension-points.md`
- dsh 审批 seam Agent Note：`~/.dsh/source/current/.agents/notes/implemented/feature/2026-07-06-approval-seam.md`
