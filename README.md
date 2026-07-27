<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" height="128" alt="MyAgentsLimit">
</p>

<h1 align="center">MyAgentsLimit</h1>

<p align="center">
  Your AI coding agents' usage limits, live in the macOS menu bar.<br>
  Claude Code, OpenAI Codex and Kimi Code CLI — every account, one glance.
</p>

<p align="center">
  <a href="https://github.com/Cryptoverso/MyAgentsLimit/releases/latest"><img alt="Download" src="https://img.shields.io/badge/Download-latest%20DMG-E8956D"></a>
  <img alt="Platform" src="https://img.shields.io/badge/macOS-14%2B-2A2521">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2A2521">
  <img alt="Notarized" src="https://img.shields.io/badge/Apple-notarized-A6D189">
</p>

---

## Supported agents

<table>
  <tr>
    <th></th>
    <th>Agent</th>
    <th>Accounts</th>
    <th>What is tracked</th>
  </tr>
  <tr>
    <td><img src="static/agents/claude.png" width="36" alt="Claude"></td>
    <td><b>Claude Code</b></td>
    <td>Single account, or many via <a href="https://github.com/Cryptoverso/clausona">clausona</a> profiles</td>
    <td>Session (5h), weekly, Sonnet/Opus pools, extra credits, pacing, token history</td>
  </tr>
  <tr>
    <td><img src="static/agents/codex.png" width="36" alt="Codex"></td>
    <td><b>OpenAI Codex</b></td>
    <td>Auto-discovered from the <code>codex</code> CLI sign-in</td>
    <td>Session (5h), weekly, pacing, token history</td>
  </tr>
  <tr>
    <td><img src="static/agents/kimi.png" width="36" alt="Kimi"></td>
    <td><b>Kimi Code CLI</b></td>
    <td>Auto-discovered from the <code>kimi</code> CLI sign-in</td>
    <td>Session (5h), rolling quota, pacing, token history</td>
  </tr>
</table>

There is nothing to configure: MyAgentsLimit finds each agent's own local
credentials and starts monitoring. Adding a second account later is just
signing in with the CLI — it shows up on its own.

## See it in action

<p align="center"><b>Overview — every account at a glance</b></p>
<p align="center"><img src="static/overview.png" alt="Overview of all connected accounts" width="900"></p>

<p align="center"><b>Agent detail — session hero, quota and pacing</b></p>
<p align="center"><img src="static/kimi.png" alt="Per-agent detail screen" width="900"></p>

<p align="center"><b>History — tokens over time, all agents or per account</b></p>
<p align="center"><img src="static/history.png" alt="Token usage history" width="900"></p>

<p align="center"><b>Desktop widgets — pinnable per account, with today's model + tokens</b></p>
<p align="center"><img src="static/widget.png" alt="Desktop widget" width="520"></p>

## Features

- **Menu bar indicator** — live utilization and reset countdown, with Smart
  Color risk projection.
- **Popover dashboard** — compact cards per metric in three layout variants.
- **Main window** — Overview of all accounts, per-agent detail, History and
  Settings, in a warm dark design.
- **Desktop widgets** — session ring, gauges, pacing graph, history
  sparkline and extra credits; each widget pins to the account you choose.
- **Per-account health** — a dead session (expired token, revoked grant)
  flags only that account, with a one-click reauthorize flow.
- **Local token stats** — today's model, input and output tokens per
  account, read from the CLIs' own session logs.
- **Agent Watchers overlay** — floating heads-up display of live Claude
  Code sessions.
- **Workweek pacing** — know whether you're ahead or behind the ideal
  rhythm for each window.
- **Notifications, themes, English & French.**

## Download

Grab the latest notarized DMG from
[**GitHub Releases**](https://github.com/Cryptoverso/MyAgentsLimit/releases/latest)
— signed with Developer ID and notarized by Apple, so it opens with no
Gatekeeper prompt.

On first launch, a short onboarding connects your accounts (click
**Always Allow** on the Keychain prompt, once per account). To add the
widgets: right-click the desktop → **Edit Widgets** → **MyAgentsLimit**.

## Build from source

```bash
brew install xcodegen
./build.sh
```

See [SETUP.md](SETUP.md) for the full guide and [CONTRIBUTING.md](CONTRIBUTING.md)
for the development workflow. Releases are built, signed and notarized by CI
on every version tag.

## Privacy

- **No accounts, no servers of ours.** The app talks only to each provider's
  official API (`api.anthropic.com`, `chatgpt.com/backend-api`,
  `api.kimi.com`), using the credentials already on your Mac.
- **Local-first.** Credentials stay in the macOS Keychain and the CLIs' own
  config files; history and token stats are computed from local log files.
  Nothing is collected or phoned home.

## License

[MIT](LICENSE) © 2026 Cryptoverso (Guilherme Loiola). Not affiliated with
Anthropic, OpenAI or Moonshot AI; provider names and logos belong to their
respective owners and are shown solely to identify each monitored account.
