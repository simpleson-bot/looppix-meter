[简体中文](README.md) | [繁體中文](README.zh-Hant.md) | English

# Looppix Meter

**See your remaining AI limits at a glance.**

Looppix Meter is a lightweight desktop utility for the Windows system tray and macOS menu bar. Check your Claude, Antigravity, and Codex limits without opening a browser, and inspect your current connection's network purity whenever you need. Windows supports Simplified Chinese, Hong Kong Traditional Chinese, and English starting in 0.10.0; multi-language support for Mac is coming in the next release.

> Download: Windows & Mac 0.9.9 beta · By Looppix Studio · Not an official OpenAI, Anthropic, or Google product

<img src="Design/readme/demo.gif" width="900" alt="Demo: click the tray icon to open the panel, switch between Claude, Antigravity, and Codex limits, check network purity, and create a weekly report image">

| Claude limits | Antigravity limits | Codex limits | Network purity |
|:---:|:---:|:---:|:---:|
| <img src="Design/readme/claude.png" width="200" alt="Claude limits panel: 38% left, runs out in about 40 min, with token usage below"> | <img src="Design/readme/antigravity.png" width="200" alt="Antigravity limits panel: 46% lowest remaining, showing 5-hour and weekly limits by model group"> | <img src="Design/readme/codex.png" width="200" alt="Codex limits panel: 72% left, showing 5-hour and weekly limits, resets available, and token usage"> | <img src="Design/readme/purity.png" width="200" alt="Network purity panel: grade A+, score 96, no issues found, home broadband in Tokyo, Japan, all 6 AI sites on the same exit"> |

<sub>GIF and screenshots are from the Windows app using simulated data. Since 0.9.9, Windows and Mac share the same features and scoring rules.</sub>

## What it does

- **Check remaining limits**: Green, yellow, and red status indicators with 5-hour, weekly, and other limit windows plus reset times.
- **See where tokens go**: Local Codex token breakdown by project or task. Since 0.9.9, also shows local Claude Code tokens by project and day.
- **Weekly report** (since 0.9.9): Turn the last 7 days of Claude and/or Codex usage into a single shareable image you can copy or save. Project names are hidden by default.
- **Network purity**: Compares the exit IP seen by six AI-related sites and scores from 96 down into grades A+, A, B, C, D, and F, with exit country and city (city is for reference only). Higher means cleaner; scores are reference-only and do not reflect how AI platforms judge your connection. Since 0.9.9, both platforms share updated scoring rules (higher penalties for data centers and VPNs, capped at 88 when home broadband cannot be confirmed — not directly comparable with earlier versions) and let you compare up to 5 recent exits side by side.
- **Update alerts**: Automatically checks for updates and shows a small dot beside "Settings" when a new release is ready. Windows downloads and installs only when you click update; Mac opens the release page in your browser.
- **Make it yours**: Light/dark themes, four text sizes, custom colors, and background transparency. Starting in 0.10.0 on Windows, you can switch between Simplified Chinese, Traditional Chinese, and English right in Settings without restarting (Mac coming in the next release).

## Platform support

| Feature | Windows | Mac |
|---|:---:|:---:|
| Codex limits & token usage | ✓ | ✓ |
| Antigravity limits | ✓ | ✓ Untested with live limits |
| Claude limits | ✓ | ✓ |
| Local Claude token usage | ✓ | ✓ |
| Run-out estimates & limit alerts | ✓ Alerts on by default | ✓ Alerts on by default |
| Weekly report | ✓ | ✓ |
| Network purity | ✓ | ✓ Untested on live networks |
| Compare checks | ✓ | ✓ |
| In-app updates | ✓ | Notify only (opens release page). Verified on Mac in 0.9.8 |
| Multi-language UI (zh-Hans / zh-Hant / en) | ✓ Since 0.10.0 | Coming in the next release |
| Prebuilt installers | ✓ Beta | Beta, since 0.9.8 |

Windows 11 is recommended for Windows; Windows 10 and ARM64 have not been tested on real hardware yet. Mac Antigravity limits have only been tested with simulated data.

## Download

Get the latest build from [Releases](https://github.com/simpleson-bot/looppix-meter/releases).

- **Windows**: Download the file ending in `Setup.exe` and double-click to install (no administrator rights needed). Because beta installers are not code-signed yet, Windows may show a security prompt — see [CONTRIBUTING.md](CONTRIBUTING.md) for details.
- **Mac** (Apple Silicon, macOS 14+): Download the file ending in `arm64.dmg`. See [Mac version](#mac-version) below for installation and first-launch steps.

Before using Looppix Meter, sign in locally to Codex or Antigravity (and Claude Code, supported since 0.9.9).

## Privacy

- Never reads passwords or sign-in credentials and never uploads conversations. Limits are read via your locally signed-in Codex and Antigravity CLIs.
- Since 0.9.9, Claude limits are read by running your local Claude Code `/usage` command without touching sign-in data. Actual billing is determined by Claude Code, so queries cannot be guaranteed to consume zero quota; automatic reads pause if any conversation turns or cost are reported.
- Token stats are processed locally only.
- Weekly report images (0.9.9+) are generated locally and never uploaded.
- Update checks contact GitHub once after launch and once daily (can be disabled). GitHub sees your IP address; requests carry no account or device identifiers.
- Network purity connects to the internet only when you click "Check". Results are not saved, and compared exits clear on quit. It queries `api.anthropic.com`, `claude.ai`, `platform.claude.com`, `anthropic.auth0.com`, `challenges.cloudflare.com`, and `chatgpt.com`, then sends the most frequent public IPv4/IPv6 address to `proxycheck.io` (skipped if all six fail). Both platforms have retired `ipify.org`. Since 0.9.9, hosting ASNs are also checked locally offline using [ipverse/as-metadata](https://github.com/ipverse/as-metadata) (CC0 1.0).

Full privacy policies: [Windows](Windows/Docs/Privacy.en.md) · [Mac](Docs/Privacy.en.md)

## Rights & Licensing

© 2026 Looppix Studio. All rights reserved. Source code is published for inspection and contribution, **without an open-source license at this time**. You may download and use the installers; you may not reuse the code, logo, or UI in other products, redistribute, or sell them without written permission. Viewing and forking permitted under GitHub's Terms of Service are unaffected. Third-party components follow their respective licenses; see [Windows/Assets/Notices](Windows/Assets/Notices).

## More docs

- [Contributing](CONTRIBUTING.md): installation, issue reporting, pull requests
- [Usage analysis spec (Chinese)](Docs/用量分析.md)
- [Windows guide & build instructions](Windows/README.en.md)
- [Progress](PROGRESS.md) and [collaboration rules](AGENTS.md)
- Mac usage and development guide below

---

# Mac version

> Current download is the 0.9.9 beta for Apple Silicon. Multi-language support for Mac is coming in the next release.

## Getting started

1. Download the `arm64.dmg` from [Releases](https://github.com/simpleson-bot/looppix-meter/releases), open it, and drag Looppix Meter into Applications. Quit any running copy before replacing it during an update, or build from source below.
1. macOS will block the first launch because the beta is not notarized by Apple yet. Double-click once, dismiss the prompt, then open System Settings → Privacy & Security, scroll down to Looppix Meter, and click "Open Anyway". Future updates may require repeating this step.
1. Click the Looppix mark in the top menu bar to view your limits.
1. If it asks you to sign in, sign in with your ChatGPT account inside Codex and click refresh.

Requires Apple Silicon, macOS 14 or later, and an installed, signed-in Codex app. Looppix Meter reuses your local sign-in with no API key required. Since 0.9.3, it automatically detects running and registered Codex installs along with common CLI paths; if not found, pick `Codex.app` directly under Codex → Advanced in Settings.

Over 65% left shows green, 35%–65% yellow, and below 35% red (based on the tightest valid window). Offline, signed-out, unknown, or stale states show gray. Percentages reflect OpenAI limit windows, not account balance or request counts.

Limits refresh on launch, every 5 minutes in the background, when opening the panel if data is older than 1 minute, and at most once every 15 seconds manually. Settings support Start at sign-in (off by default), menu bar percentage, four text sizes, healthy color, token chart colors, light/dark mode, and background style (Solid, Translucent, Frosted with 0–100% transparency; falls back to solid when macOS "Reduce transparency" is enabled).

Available reset credits are shown at the bottom as view-only — hovering or clicking displays known expiry times and never consumes a reset. Plus/Pro windows follow whatever the server returns with no hardcoded plans.

This beta uses ad-hoc local signing only and is **not Developer ID signed or notarized**. Download only from this repository's Releases, allow only Looppix Meter via "Open Anyway", and never disable Gatekeeper globally.

## What's new in 0.9.9

Verified with simulated data and tested on an Apple Silicon Mac. Features and rules match Windows 0.9.9 (see [Windows guide](Windows/README.en.md)); Mac-specific notes:

- **Three tools**: Tabs, menu bar text, and Settings follow Claude, Antigravity, Codex order; missing tools take no tab. When Codex is missing, the first available tool is shown without saving the automatic choice.
- **Claude**: Under Settings → Claude → Advanced, you can pick the `claude` CLI binary (not Claude Desktop) or the `.claude` config folder.
- **Limit alerts**: Silent macOS notifications, on by default. macOS requests permission only when the first alert fires; clicking a notification opens the corresponding tool tab.
- **Weekly report**: Opened from the panel's Settings menu or the Usage window; copies directly to the clipboard or saves as PNG. Closing the window, disabling Claude, or switching config folders immediately clears held data and resets "Hide project names" to checked.
- **Settings window**: Top-left back arrow and Esc return to the panel; clicking outside does not dismiss it.
- **Quit**: Waits up to ~4 seconds for child processes it launched to exit cleanly.
- **Paths**: Your home directory is abbreviated as `~` in Settings, tooltips, and VoiceOver.

## Antigravity limits & Network purity

- **Antigravity limits**: Requires a signed-in `agy` CLI (1.5.22+). Can be toggled off or manually located in Settings.
- **Network purity**: Click "Network" in the top-right corner, then click "Check". Connects only on demand to six AI sites and `proxycheck.io`, showing per-site progress live. Leaving the page or hiding the panel lets a running check finish; sleep, disconnect, network changes, key edits, or quitting cancels it. Exit IPs are masked by default (click the eye icon to reveal temporarily). Optional `proxycheck.io` keys are stored in the local macOS Keychain.

## Update alerts

Added in 0.9.8 and verified live on Mac. Checks once ~30 seconds after launch and daily thereafter, showing a small dot beside "Settings" and an update entry in the menu without popups or notifications. Mac does not download or install updates; clicking Download opens the release page in your browser.

## Project & task usage analysis

The Codex panel shows a 7-day "Token usage" card (by project or task, top 3 + "Other") that opens the full Usage window (Today / Last 7 days / Last 30 days / All, by task or chat, local redacted prompt excerpts up to 1,200 characters, input/output/cached breakdown). Stats count local input + output tokens (including cached input) and do not represent plan quota deductions. See [Docs/用量分析.md](Docs/用量分析.md) for full details.

## Development

Requires Swift, macOS system frameworks, and Codex only (no npm, Node.js, Python runtime, or remote backend).

```sh
./Scripts/build.sh
python3 Scripts/run-tests.py
python3 Scripts/run-app-tests.py
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check-usage
```

`--check` and `--check-usage` read real local data; preview and `--render-previews` commands use simulated data only and never touch live accounts or preferences:

```sh
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --render-previews "$PWD/.build/previews"
swift Scripts/ContactSheet.swift "$PWD/.build/previews"
python3 Scripts/check-preview-layout.py .build/previews
```

Preview updates and 0.9.9 scenes:

```sh
open "dist/Looppix Meter.app" --args --preview green --update available --show
open "dist/Looppix Meter.app" --args --preview green --scene claude --show-weekly
```

Build and package a release DMG:

```sh
./Scripts/build.sh
./Scripts/package.sh
```

## Project layout

`MeterCore` holds platform-independent quota parsing, status rules, and refresh policy; `CodexRPC` manages the standalone local JSON-RPC process; `LooppixMeter` provides the macOS menu bar app, SwiftUI panel, and network/sleep observers. Windows shares the protocol, brand SVG, and quota fixtures.

Not an official OpenAI, Anthropic, or Google product. Original Looppix logo preserved intact; implemented independently with no copied third-party source code.
