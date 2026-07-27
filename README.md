<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" height="128" alt="MyAgentsLimit">
</p>

<h1 align="center">MyAgentsLimit</h1>

<p align="center">
  A native macOS menu bar app, desktop widgets and floating overlay that track
  your AI coding agents' usage limits in real time — Claude Code, OpenAI Codex
  and Kimi Code CLI, across as many accounts as you have.
</p>

---

## What it does

MyAgentsLimit lives in your menu bar and answers one question at a glance:
**how much of each agent's quota have I burned, and when does it reset?**

- **Every agent, every account** — Claude Code (including multi-account setups
  managed by [clausona](https://github.com/Cryptoverso/clausona)), OpenAI Codex
  and Kimi Code CLI. Accounts are auto-discovered from each CLI's own local
  credentials; there is nothing to configure.
- **Menu bar indicator** — live utilization with the reset countdown right in
  the menu bar, with Smart Color risk projection.
- **Popover dashboard** — a compact card per metric (session 5h, weekly,
  model-specific pools, extra credits) in three layout variants.
- **Main window** — an Overview of all connected accounts side by side, a
  per-agent detail screen (session hero, weekly, pacing), a History browser
  (tokens over time per account or aggregated across agents) and Settings.
- **Desktop widgets** — session ring, usage gauges, pacing graph, history
  sparkline and extra credits, each pinnable to a specific account. The
  widget footer shows today's local token usage (model, input, output) read
  from the CLIs' own session logs.
- **Per-account health** — when an account's session dies (expired token,
  revoked OAuth grant), that account — and only that account — shows an
  authorization banner with a one-click reauthorize flow.
- **Agent Watchers overlay** — a floating heads-up display of your live
  Claude Code sessions.
- **Pacing** — workweek-aware pacing tells you whether you're ahead or
  behind the ideal consumption rhythm for each window.
- **Notifications** — threshold alerts per metric, per account.
- **English and French** UI.

## Privacy and security

- **No accounts, no servers of ours.** The app talks only to each provider's
  official API, using the credentials already on your Mac.
- **Local-first.** Credentials are read from the macOS Keychain and the CLIs'
  own config files, never transmitted anywhere except the provider they
  belong to. All aggregation (history, token stats) happens on local log
  files. Nothing is collected, tracked or phoned home.
- **Minimal network surface.** Usage endpoints only:
  `api.anthropic.com`, `chatgpt.com/backend-api`, `api.kimi.com`.

## Build from source

```bash
brew install xcodegen
./build.sh
```

See [SETUP.md](SETUP.md) for the full guide (manual build, clean reset,
unsigned builds).

## Repository layout

| Path | What lives there |
|------|------------------|
| `App/` | The app host (menu bar, popover, main window, overlay, onboarding, updater) |
| `Shared/` | Models, services, stores, helpers, components and design tokens compiled into every target |
| `Widget/` | The WidgetKit extension (sandboxed, read-only) |
| `Tests/` | Swift Testing suite (~570 tests) |
| `docs/` | Update appcast |
| `scripts/` | Utility scripts |
| `project.yml` | XcodeGen project definition — the single source of truth for targets and build settings |

## Contributing

This is a private repository. See [CONTRIBUTING.md](CONTRIBUTING.md) for the
internal workflow.

## License

[MIT](LICENSE) © 2026 Cryptoverso (Guilherme Loiola). Not affiliated with
Anthropic, OpenAI or Moonshot AI; provider names and logos belong to their
respective owners and are shown solely to identify each monitored account.
