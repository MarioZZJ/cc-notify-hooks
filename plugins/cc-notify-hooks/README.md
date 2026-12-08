# cc-notify-hooks

<img src="assets/dsh-icon.jpg" alt="cc-notify-hooks" width="96" height="96">

cc-notify-hooks sends tiered notifications when your coding agent needs a reply,
requests permission, finishes a task, or reports a supported failure event.
Configure a short delay for desktop or phone notifications and a longer delay
for team messaging. Further interaction cancels pending notifications for the
same session. Other sessions keep their own queues.

Supported hosts are Claude Code, ChatGPT Codex, Google Antigravity, DeepSeek
Harness, and Reasonix. Magpie uses the gateway plugin at the repository root.
Each host provides a different set of notification and cancellation events.

The plugin runs local Bash scripts and requires `jq` and `curl`. The 12 standard
channels are macOS, Linux, Bark, Telegram, Pushover, ntfy, Gotify, WeCom, Feishu,
DingTalk, Slack, and Discord. An optional cmux channel is also bundled.

## Installation and configuration

Use the agent-specific installation instructions in the
[repository README](https://github.com/MarioZZJ/cc-notify-hooks#安装).
On Claude Code 2.1.275 or later, register the marketplace and install with:

```text
/plugin install cc-notify-hooks --marketplace MarioZZJ/cc-notify-hooks
```

The actual plugin directory is `plugins/cc-notify-hooks`.
Claude Code loads `hooks/hooks.json`; Codex uses the explicit
`hooks/codex-hooks.json` declaration in `.codex-plugin/plugin.json`.

<details>
<summary><strong>Google Antigravity</strong> · Native plugin</summary>

With Antigravity CLI (`agy`) 1.5.13 or later, run:

```bash
agy plugin install https://github.com/MarioZZJ/cc-notify-hooks/tree/main/plugins/cc-notify-hooks
```

From a local clone, run `bash install.sh agy` at the repository root. The
installer also supports App or IDE installations without `agy` on `PATH`.
Antigravity App, CLI, IDE, and editor extensions share the user's global plugin
installation. The host reads `.antigravity-plugin/plugin.json` and the
plugin-root `hooks.json`.

Use the bundled `config` skill or edit `notify.json` in the host's plugin data
directory or in `${GEMINI_HOME:-~/.gemini}/cc-notify-hooks/`. Subscribe to
`notification` for `ask_question` and failure events and to `stop` for
normal turn completion. Antigravity does not expose a permission-prompt hook.
See the [Google Antigravity installation guide](https://github.com/MarioZZJ/cc-notify-hooks/blob/main/docs/getting-started.md#google-antigravity).

</details>

DeepSeek Harness installs this directory as the **`dsh-notify-hooks`** package.
Its `package.json` declares `dsh-plugin/cordis.patch.yml`; the bundle includes
the native event module and shared notification scripts. From the repository
root, run `bash install.sh dsh web` (or `desktop` for the desktop profile).
Remove a profile installation with
`dsh plugin --profile <profile> remove dsh-notify-hooks`.

Reasonix loads `reasonix-plugin.json`. Use `bash install.sh reasonix` from
the repository root to set up the notification configuration and register the
linked plugin. Restart the Reasonix session to load its hooks.

In Claude Code, run `/cc-notify-hooks:config`. Codex can invoke the bundled
`config` skill. dsh and Magpie use the configuration files created by their
installers; `config/notify.example.json` supplies a manual setup template.
`CC_NOTIFY_CONFIG` selects an explicit
configuration file. Store credentials in the user's configuration or plugin
data directory, outside the installed plugin bundle.

The template enables `macos` and `linux` with a three-second delay for
`notification` events. Desktop delivery follows the operating system running
the script. macOS uses `osascript`. Linux uses `notify-send` and needs access
to the running user's D-Bus desktop notification service. Over SSH, the Linux
channel can reach only that user's desktop on the remote host. On a headless
host, configure a phone channel such as Telegram or Bark. To add the Linux
channel to an existing configuration, merge its entry from the template.
Without a configuration file, the script tries to deliver `notification`
events after three seconds on macOS or on Linux with `notify-send` installed.

Codex requires review and trust of installed hooks. Use `/hooks` in the CLI
or **Settings > Hooks** on desktop, including after bundled scripts change.

## Data and execution

`scripts/notify.sh` receives event JSON through standard input, filters events,
builds a notification, and starts a delayed local sender. It calls only the
channels enabled in your configuration. `scripts/pre_tool_use.sh` routes
supported structured questions. `scripts/clear_pending.sh` cancels queued
notifications for the current session.

Notifications can contain the agent name, project, event type, a short message
or first question, tool name, model, working directory, hostname, and session
identifier. Rich messages can also include the first question's option labels.
Enabled network channels send that information to their configured service or
webhook. The macOS and Linux desktop channels pass the title and a short body
to the local notification service. Channel credentials authenticate requests
to the chosen provider.

The script currently appends incoming hook payloads to
`/tmp/claude-hooks-debug.log`; payloads can contain prompts and tool arguments.
Pending markers and rate-limit records are stored in the plugin's state
directory. Consult the repository README for configuration locations, event
coverage, cancellation timing, and uninstall instructions.

## License and support

MIT License. Report problems through the
[issue tracker](https://github.com/MarioZZJ/cc-notify-hooks/issues).
Detailed data handling and directory submission information are available in the
[submission guide](https://github.com/MarioZZJ/cc-notify-hooks/blob/main/docs/marketplace-submission.md).
