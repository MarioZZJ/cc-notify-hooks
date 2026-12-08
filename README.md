<p align="center">
  <a href="https://mariozzj.github.io/cc-notify-hooks/">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme-hero-dark.svg">
      <source media="(prefers-color-scheme: light)" srcset="docs/assets/readme-hero-light.svg">
      <img src="docs/assets/readme-hero-light.svg" alt="cc-notify-hooks：Agent 继续跑，你不必一直等。桌面提醒与手机消息，让你在需要时回来。" width="1200">
    </picture>
  </a>
</p>

<h1 align="center">cc-notify-hooks</h1>

<p align="center">
  <strong>Agent 继续跑。你不必一直等。</strong><br>
  为 Claude Code、ChatGPT Codex、Google Antigravity、DeepSeek Harness、Magpie 与 Reasonix 接入桌面和手机通知。<br>
  需要你回复、确认或验收时，让一条消息把你叫回来。
</p>

<p align="center">
  <a href="https://github.com/MarioZZJ/cc-notify-hooks/releases"><img src="https://img.shields.io/github/v/release/MarioZZJ/cc-notify-hooks?style=flat-square&amp;color=a96d37" alt="最新发布版本"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/MarioZZJ/cc-notify-hooks?style=flat-square&amp;color=718472" alt="MIT License"></a>
  <a href="#支持的渠道"><img src="https://img.shields.io/badge/channels-12-68839a?style=flat-square" alt="支持 12 个标准通知渠道"></a>
</p>

<p align="center">
  <a href="https://mariozzj.github.io/cc-notify-hooks/"><strong>项目主页</strong></a> ·
  <a href="#安装">开始安装</a> ·
  <a href="#配置">配置通知</a> ·
  <a href="#文档">完整文档</a>
</p>

[v2.6.0](https://github.com/MarioZZJ/cc-notify-hooks/releases/tag/v2.6.0) 增加 Google Antigravity 原生插件和 Linux 桌面通知。

## 让提醒跟上你的工作节奏

| 长通知 · 离开电脑，也能及时回来 | 短通知 · 多个窗口，各自推进 |
| --- | --- |
| 把复杂任务交给 Agent，去喝杯咖啡、做点别的。手机收到消息，打开看到项目和结果摘要，再回电脑验收。 | 同时推进几个项目，不必轮流查看每个窗口。右上角的系统通知告诉你谁在等待，切回对应会话继续处理。 |
| [观看长通知场景 ↗](https://mariozzj.github.io/cc-notify-hooks/demo.html?scene=long) | [观看短通知场景 ↗](https://mariozzj.github.io/cc-notify-hooks/demo.html?scene=short) |

<a id="为什么需要分级通知"></a>
<a id="工作原理"></a>

- **提醒有先后。** 秒级渠道先到，分钟级渠道随后送达；每个渠道都能单独设置延迟与事件。
- **会话各自独立。** 一个项目需要处理时，其他会话继续工作，通知队列按会话隔离。
- **回来处理，就取消后续待发提醒。** 宿主报告新输入、提问结束等活动后，清除对应待发标记；已经发出的消息保留。

通知延迟从插件收到事件开始计算。真实事件范围与取消时机见[兼容性说明](docs/compatibility.md)。

## 安装

### 让 Agent 帮你安装

将下面这段话发给你正在使用的 Agent，它可以读取[纯文本安装指南](https://mariozzj.github.io/cc-notify-hooks/llms.txt)，按当前环境完成接入：

```text
请读取 https://mariozzj.github.io/cc-notify-hooks/llms.txt，
帮我在当前使用的 Agent 中安装并配置 cc-notify-hooks。

优先根据环境确认接入方式；无法确定时再问我。
保留已有 hooks 和通知配置，按我需要的渠道完成配置，
最后告诉我启用情况和生效步骤。
```

### 手动安装

先确保运行插件的环境有 **Bash、`jq` 和 `curl`**。macOS 桌面通知使用 `osascript`。Linux 桌面通知使用 `notify-send`，要求能访问脚本运行用户的 D-Bus 桌面通知服务。依赖安装方法见[安装指南](docs/getting-started.md#依赖)。

选择你使用的宿主。ChatGPT Codex 接入要求运行环境支持**本地插件与 hooks**，下面保留终端安装命令及桌面端审阅入口。

<details open>
<summary><strong>Claude Code</strong> · 插件市场安装</summary>

在 Claude Code 2.1.275 及以上版本中执行：

```text
/plugin install cc-notify-hooks --marketplace MarioZZJ/cc-notify-hooks
```

随后运行 `/reload-plugins`，再执行 `/cc-notify-hooks:config` 选择渠道、填写凭据与设置延迟。

也可[分两步注册来源并安装](docs/getting-started.md#claude-code)。

</details>

<details>
<summary><strong>ChatGPT Codex</strong> · 本地插件与 hooks</summary>

在终端中执行：

```bash
codex plugin marketplace add MarioZZJ/cc-notify-hooks
codex plugin add cc-notify-hooks@cc-notify-hooks
```

启动新会话，在 `/hooks` 中审阅并信任 hooks；桌面端使用 **Settings > Hooks**。随后使用插件的 `config` 技能或安装后的 setup 入口配置渠道。

命令行 0.169.0 的 hooks 默认开启；若此前关闭过，请在 `${CODEX_HOME:-~/.codex}/config.toml` 中恢复 `[features].hooks = true`。插件脚本升级后需要重新审阅。完整步骤见 [ChatGPT Codex 安装说明](docs/getting-started.md#chatgpt-codex)。

</details>

<details>
<summary><strong>Google Antigravity</strong> · 原生插件</summary>

已有 `agy` 1.5.13 或更新版本时，从 GitHub 安装：

```bash
agy plugin install https://github.com/MarioZZJ/cc-notify-hooks/tree/main/plugins/cc-notify-hooks
```

也可克隆仓库后在仓库根目录运行 `bash install.sh agy`。安装器支持仅安装 Antigravity App 或 IDE 的环境。同机同一用户的 App、CLI、IDE 和编辑器扩展共享全局插件。

在插件数据目录的 `notify.json` 或 `${GEMINI_HOME:-~/.gemini}/cc-notify-hooks/notify.json` 中启用所需渠道。结构化提问和异常使用 `notification`，需要正常回合完成提醒时订阅 `stop`。完整步骤见 [Google Antigravity 安装说明](docs/getting-started.md#google-antigravity)。

</details>

<details>
<summary><strong>DeepSeek Harness</strong> · 原生插件</summary>

在终端中执行：

```bash
git clone https://github.com/MarioZZJ/cc-notify-hooks.git
cd cc-notify-hooks
bash install.sh dsh web
```

启用渠道并填写 `${DSH_HOME:-~/.dsh}/cc-notify-hooks/notify.json`。包名为 `dsh-notify-hooks`，使用 0.2.2-rc.3 或更新的兼容版本；未开启 HMR 时重启对应宿主。

桌面版附带的命令可安装到已初始化的 `desktop` profile；普通 npm CLI 不支持管理该 profile。另有[自定义插件索引与桌面版安装说明](docs/getting-started.md#deepseek-harness)。本地安装后请保留仓库目录。

</details>

<details>
<summary><strong>Magpie</strong> · 网关 hook 插件</summary>

在终端中执行：

```bash
git clone https://github.com/MarioZZJ/cc-notify-hooks.git
cd cc-notify-hooks
bash install.sh magpie
```

启用渠道并填写 `~/.config/cc-notify-hooks/notify.json`。包名为 `agent-notify-hooks`，建议使用 0.1.4174 或更新的兼容版本。本地安装后请保留仓库目录。

Magpie 通知表示**模型响应完成或模型请求异常**；一次模型响应可能只是 Agent 任务的一步。完整配置、远程安装及事件说明见 [Magpie 安装指南](docs/getting-started.md#magpie)。

</details>

<a id="方式五本地-claude-插件模式"></a>
<a id="方式六claude--codex-独立安装"></a>

其他入口：[Reasonix 原生插件](docs/getting-started.md#reasonix) · [Claude 本地插件模式](docs/getting-started.md#claude-本地插件模式) · [Claude / ChatGPT Codex 独立安装](docs/getting-started.md#独立安装) · [更新、迁移与卸载](docs/getting-started.md#更新与迁移)

## 配置

Claude Code 可运行 `/cc-notify-hooks:config`。ChatGPT Codex 与 Google Antigravity 可使用插件的 `config` 技能，也可手动编辑 `notify.json`。DeepSeek Harness、Magpie 与 Reasonix 可直接编辑各自的配置文件。各宿主的路径和查找顺序见[配置指南](docs/configuration.md)。

下面是“桌面及时提醒 + 飞书离席通知”的示例，填写自己的 Webhook 后再启用：

```json
{
  "channels": {
    "macos": {
      "enabled": true,
      "delay": 3,
      "events": ["notification", "stop"]
    },
    "linux": {
      "enabled": true,
      "delay": 3,
      "events": ["notification", "stop"]
    },
    "feishu": {
      "enabled": true,
      "delay": 300,
      "events": ["notification", "stop"],
      "format": "card",
      "webhook": "https://open.feishu.cn/open-apis/bot/v2/hook/your-token"
    }
  },
  "rate_limit": 10
}
```

[配置模板](plugins/cc-notify-hooks/config/notify.example.json)默认启用 `macos` 和 `linux`，两者均延迟 3 秒并只订阅 `notification`。插件按脚本运行环境的操作系统分发桌面通知。上面的示例额外订阅 `stop`，接收原生 Agent 的正常回合结束提醒。已有配置可手动合并 `linux` 项。

`notification` 覆盖等待确认、结构化提问、异常，以及 Magpie 的网关响应；`stop` 用于原生 Agent 的正常回合结束。长通知的默认延迟为插件收到事件后的 5 分钟，可按自己的工作习惯调整。各渠道凭据的获取方法见[配置指南](docs/configuration.md#渠道凭据)。

## 支持的渠道

| 渠道 | 默认延迟 | 适合的接收方式 |
| --- | --- | --- |
| macOS | 3 秒 | 本机系统通知 |
| Linux | 3 秒 | `notify-send` 桌面通知 |
| Telegram | 5 秒 | Bot 消息 |
| Bark · Pushover · ntfy · Gotify | 15 秒 | 手机推送、跨平台推送或自建服务 |
| 企业微信 · 飞书 · 钉钉 · Slack · Discord | 5 分钟 | 工作群与异步消息 |

12 个标准渠道均可独立启用、设置延迟与筛选事件。另附可手动配置的 cmux 渠道。[查看每个渠道的格式与凭据 →](docs/configuration.md#渠道与默认值)

## 常见问题

<details>
<summary><strong>点击通知，能直接跳回 Agent 吗？</strong></summary>

通知提供项目和上下文，返回对应会话由你手动完成。手机通知可打开相应消息应用；当前没有会话直达链接或手机远程审批功能。

</details>

<details>
<summary><strong>已经回来处理，还会继续提醒吗？</strong></summary>

宿主报告后续输入、提问结束或支持的工具事件后，会取消该会话尚未发送的提醒。具体时机取决于宿主信号；仅查看通知不会触发取消。[事件与取消边界](docs/configuration.md#事件覆盖与取消)列出了各入口的行为。

</details>

<details>
<summary><strong>在远程服务器运行，也能收到通知吗？</strong></summary>

桌面通知显示在运行脚本的主机上。通过 SSH 在 Linux 运行时，`notify-send` 只能通知远端主机上该运行用户可访问的桌面会话。Linux 主机没有可用的桌面通知服务，或你想在另一台设备上接收提醒时，请配置 Telegram、Bark 等手机渠道。Google Antigravity 支持在本机或 SSH 主机上运行的宿主；云端托管的 Remote Agents 不加载本地命令 hooks。

</details>

<details>
<summary><strong>应该装原生插件，还是 Magpie 插件？</strong></summary>

需要结构化提问、回合结束等会话事件时，选择对应 Agent 的原生入口。权限等待取决于各宿主提供的信号，Google Antigravity 暂无这类外部 hook。需要观察经过 Magpie 的模型请求时，选择网关插件。两个入口同时启用会分别通知。适配版本、事件范围与市场状态见[兼容性说明](docs/compatibility.md)。

</details>

## 文档

| 你想做什么 | 从这里开始 |
| --- | --- |
| 安装、更新、迁移或卸载 | [安装指南](docs/getting-started.md) |
| 配置渠道、凭据、延迟与事件 | [配置指南](docs/configuration.md) |
| <a id="事件覆盖与取消"></a><a id="监听事件"></a><a id="通知内容"></a>了解通知内容与取消时机 | [事件与通知内容](docs/configuration.md#事件覆盖与取消) |
| 核对宿主版本与插件市场状态 | [兼容性说明](docs/compatibility.md) |
| <a id="过滤规则"></a><a id="文件结构"></a>理解实现、测试或排查问题 | [开发与排错](docs/development.md) |
| <a id="卸载"></a>移除插件 | [卸载说明](docs/getting-started.md#卸载) |
| <a id="插件市场"></a>维护目录提交与分发 | [分发参考](docs/development.md#插件分发) |

## License

[MIT](LICENSE) · Made by [MarioZZJ](https://github.com/MarioZZJ)
