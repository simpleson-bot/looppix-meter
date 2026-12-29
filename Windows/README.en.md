[简体中文](README.md) | [繁體中文](README.zh-Hant.md) | English

# Looppix Meter · Windows Beta

The Looppix icon in the bottom-right system tray shows your limit status; click it to open the 340 px panel. Supports 64-bit Intel/AMD (x64) and Windows ARM64, with Windows 11 recommended (Windows 10 transparency and platform behavior still need separate verification). Starting in 0.10.0, both the app and installer support Simplified Chinese, Hong Kong Traditional Chinese, and English — matching your Windows display language by default, or switchable instantly at the top of Settings → Appearance (Mac multi-language is coming in the next release).

Features marked "since 0.9.9" are also in Mac 0.9.9. For Mac-specific differences, see [Mac version](../README.en.md#mac-version).

## Install & get started

1. Run the universal **`Looppix-Meter-<version>-beta-windows-Setup.exe`** installer. It detects Intel/AMD (x64) or ARM64 automatically and installs only the matching build — no architecture choice or runtime download needed. 32-bit Windows is not supported.
2. Installs per-user with no administrator rights required. Launch from the Start menu after setup; Windows may place the icon inside the tray's "Show hidden icons" overflow area.
3. Install and sign in to Codex for Windows or the Codex CLI with your ChatGPT account first. No API key, password, or token paste is required.
4. If Codex isn't found, pick the native `codex.exe` in Settings. An npm `.cmd` shim is not a native binary; Looppix Meter looks for the bundled native CLI in the install folder.
5. Limits refresh automatically after reconnecting or waking from sleep, every 5 minutes in the background, when opening the panel if data is older than 1 minute, and at most once every 15 seconds manually.

### Antigravity limits

When the Antigravity CLI (`agy.exe` 1.5.22+) is installed, a tool switcher bar appears below the panel header and remembers your last selection. The Antigravity tab lists 5-hour and weekly limits under "Gemini models" and "Claude & GPT models". Unused windows show "Not started". If signed out, run `agy login` in a terminal, then click "I've signed in, retry". You can turn Antigravity off or pick `agy.exe` manually in Settings. When disabled or not found, its tab is hidden (and when only one tool is available, the switcher bar hides too).

### Claude limits (since 0.9.9)

When Claude Code is installed, a Claude tab appears in Claude → Antigravity → Codex order. Before you click a tab, Codex is shown by default; if Codex isn't found, the first available tool (Claude, then Antigravity) is shown automatically without saving that fallback choice, and Usage follows it. Once you pick a tab, your choice sticks. Looppix Meter runs Claude Code's built-in `/usage` command to read 5-hour and weekly limits without touching sign-in files. The shared weekly window is labeled "Weekly limit"; model-specific windows include their group name.

- If Claude Code isn't found, its tab is hidden while Settings → Claude stays available. Under "Advanced", you can manually pick `claude.exe` (CLI only, not Claude Desktop) or the `.claude` config folder, or reset to auto-detect/default.
- Actual billing is controlled by Claude Code, so queries cannot be guaranteed to consume zero quota. If Claude Code reports any conversation turns or cost, Looppix Meter pauses automatic reads ("Auto-read paused"). Opening the panel or auto-selecting the Claude tab will not resume reads; click refresh on the Claude tab, or toggle "Read Claude limits" off and back on in Settings. Refreshing on another tab will not resume Claude reads.
- Below the Claude limits sits "Token usage" for the last 7 days, sourced from local Claude Code `projects` logs (still visible even if limits fail to load). Total = input + cache write + cache read + output; this is not your plan quota, and web/other devices are excluded.
- Because Claude Code logs record projects, dates, and replies rather than tasks, Usage lists Claude usage by day instead of by task or chat.
- Logs are indexed only while Claude reading is on; turning it off stops scanning and clears displayed numbers. See [Privacy Policy](Docs/Privacy.en.md) for file scope and cache contents.

### Run-out estimates & limit alerts (since 0.9.9)

- Beside a 5-hour window's reset time, Looppix Meter may show a yellow warning such as "Runs out in ~40 min, before reset" (or "~1.5 hr" once an hour or more; shortened when tight at larger text sizes). Estimated from the last 30 minutes of consumption, and omitted when samples are too sparse, usage is slow, or it won't run out before reset. Applies to all three tools.
- Low-limit and recovery alerts are on by default (turning them off stays off). The first read after launch sets the baseline only. Silent Windows notifications fire at 20% and 5% remaining, and again when a depleted window recovers. Clicking a notification opens the panel.

### Weekly report (since 0.9.9)

Open from the tray menu ("Weekly report…") or the top of the Usage window ("Weekly report"). The preview renders the exact exported 1080 × 1350 PNG, unaffected by display scaling, text size, or color settings.

- Pick a source at the top right: "All", "Claude", or "Codex". Defaults to "All" when both have data, or whichever tool has data. Unavailable sources are disabled with a tooltip explaining why. This choice is not saved.
- Shows 7-day total, active days, daily bars, project share, and cached share (plus task count for Codex alone, and "vs last week" when every selected tool has a complete prior week).
- Under "All", usage from both tools in the same folder merges into one project, and active days merge by date.
- "Hide project names" starts checked every time ("Project A", "Project B"); unchecking reveals folder names only (never full paths).
- Switch between Light and Dark (starting with the active theme). "Copy image" writes directly to the clipboard; "Save image…" exports a PNG. Press Esc to close.
- Both buttons disable when there is no usage in the last 7 days; incomplete logs are noted in both the window and the image.

The system tray keeps a single icon whose color and optional number follow whichever enabled tool has the lowest remaining limit; hover to see each tool's status.

### Network purity

Click the "Network" shield in the top bar. **Connects to the internet only when you click "Check"**, with a 15-second cooldown between checks. Windows fetches `/cdn-cgi/trace` concurrently from `api.anthropic.com`, `claude.ai`, `platform.claude.com`, `anthropic.auth0.com`, `challenges.cloudflare.com`, and `chatgpt.com` (up to 5 seconds per site). The most frequent public exit IP (ties broken by the list order; IPv4 and IPv6 counted separately) is sent to `proxycheck.io` within a 20-second overall timeout. `ipify.org` has been retired.

Since 0.9.9, both platforms share the rules below (Mac 0.9.8 used older rules, so scores are not directly comparable). Scores are reference-only and do not represent any AI platform's judgment.

Deductions from 96 (cumulative):

| Condition | Penalty |
|---|---|
| Unsupported region | 50 |
| VPN or proxy (counted once if both) | 32 |
| 3 or more exits | 30 |
| Data center | 24 |
| Abuse reports | 24 |
| 2 exits | 22 |
| WARP on | 8 |
| Recent attack reports | 8 |

Caps applied afterward (lowest cap wins):

| Condition | Max score |
|---|---|
| Tor detected | 20 |
| Not a data center, but home/mobile broadband cannot be confirmed | 88 |
| One or more of the 6 sites did not respond | 89 |

Final scores clamp to 10–99 (higher is cleaner), listing only penalties and caps that actually affected the score. Examples: home broadband 96, business broadband 88, data center 72, home broadband + VPN 64, data center + VPN 40. "Unconfirmed home broadband" means insufficient evidence rather than a bad connection — many normal residential lines are labeled Business by `proxycheck.io`.

Data centers are detected when `proxycheck.io` flags hosting or sets type to Hosting; if type is Residential or Wireless without a hosting flag, `proxycheck.io` is trusted. Otherwise (Business, missing, or unknown type), the ASN is checked offline against a bundled hosting ASN list from [ipverse/as-metadata](https://github.com/ipverse/as-metadata) (CC0 1.0, ASN numbers only; commit/date/count in `Assets/Notices/ipverse-as-metadata.txt`). If the list is unreadable, checks continue without it.

| A+ | A | B | C | D | F |
|---|---|---|---|---|---|
| 90–99 | 80–89 | 68–79 | 52–67 | 35–51 | 10–34 |

Region uses `proxycheck.io`'s country code first, falling back to the first valid site region. Unsupported regions currently include CN, HK, MO, RU, BY, KP, IR, SY, CU, VE, AF, CF, SD, and SS. WARP uses the first reported site value (anything other than `off` counts as on). Missing region or WARP incurs no penalty.

"Exit location" shows `Country · City · Supported/Unsupported` (e.g., `United States · New York · Supported`), falling back to region/state or country alone, without repeating identical names (e.g., Singapore, Hong Kong). City is shown only when `proxycheck.io`'s country matches the main exit sites' country, and is for reference only. The 6 site rows show country only.

- While checking, all 6 sites start as "Waiting" and fill in latency and country as responses arrive, followed by "Checking network flags…". No verdict is shown until the check finishes; any previous result is temporarily hidden and restored if cancelled.
- Results show grade and score, deduction reasons, Check button, connection facts, 6 AI sites, and an expandable "Compare checks" section at the bottom. Scroll with mouse wheel, arrow keys, Page Up/Down, Home, or End when content exceeds screen height.
- Offline checks are not scored. If online but all 6 sites fail to respond, the score is fixed at 20 (F) without contacting `proxycheck.io`.
- If `proxycheck.io` fails or any required flag (hosting, VPN, proxy, Tor, abuse) is missing, the 6 site results and reason are kept and the verdict shows "Can't score" with no numeric score or grade bar. A "Set API key in Settings" button appears when a key can help.
- "Compare checks" (since 0.9.9) stays folded into one summary line by default (count, best exit, score) and remembers its expanded state in memory until quit. Checking again after switching nodes adds a row with region, reachable sites, rough latency, score, and grade, tagging the top entry "Best". Click the pencil icon to rename (up to 16 chars; Enter or click outside to save, Esc to cancel), remove individual entries, or clear all. Keeps the last 5 exits (re-checking the same exit IP updates its row) and never displays exit IPs.
- Results and comparisons stay in memory only and clear on quit. Exit IPs are masked by default (click the eye icon to reveal temporarily). On network change, wake from sleep, or check failure, kept data is labeled "Previous result" in gray without auto-rechecking.

Note: Proxy-only VPN switches do not trigger Windows network-address change events; click "Check again" manually after switching proxies.

Results are for reference only and do not represent any AI platform's judgment; split-tunneling rules affect which route reaches the test sites. Country and place names follow your selected UI language (English keeps original English names; Simplified and Hong Kong Traditional Chinese look up bundled tables, keeping English for unlisted places). ISP names are shown verbatim from `proxycheck.io`.

Over 65% left shows green, 35%–65% yellow, below 35% red, and unknown/offline/stale gray, based on the tightest valid window. Plans are never hardcoded. Reset credits are view-only.

The top-right ↻ button has a 15-second cooldown (grayed out with remaining seconds in the tooltip). When signed out, opening the panel retries automatically if more than 1 minute has elapsed.

## UI & Settings

Settings are organized into eight groups — General, Appearance, Limit alerts, Claude, Antigravity, Codex, Network purity, and Updates — always opening at the top. When an update is available, a banner at the top jumps straight to Updates. Executable paths, auto-detect resets, and log folders sit under each tool's "Advanced" disclosure (auto-expanding when a tool is missing or its folder has no logs; Claude also expands on sign-in, unavailable, or invalid folder states unless turned off). Opening Settings from the panel aligns it to the panel's right/bottom edge; opening from the tray centers it on screen. The frameless window matches the panel's border and corners, drags by its top blank strip, keeps its taskbar button, and returns to the panel on back arrow or Esc (Alt+F4 closes Settings only). "Appearance" gathers Language (Match system / 简体中文 / 繁體中文 / English, since 0.10.0), four text sizes, Healthy color, Token chart colors, Light/Dark/Match system, three backgrounds, and transparency slider. Text size never widens the panel; transparency affects only the background and falls back to Solid when Windows transparency is off.

In the tray, the optional percentage renders inside the icon (up to 1 decimal, omitting `%` to fit the slot); hover to read full percentages, states, and windows. Start at sign-in is off by default.

The Codex panel's 7-day Token usage card switches between Projects and Tasks (top 3 + Other) and opens Usage (Today / Last 7 days / Last 30 days / All, project filter, Tasks / Chats). Changing time range preserves the selected project; changing log folder resets to All projects. Orca-dispatched tasks use the task prompt body as title (falling back to "Orca task" + time). Hover or click a task for redacted prompt excerpts and input/output/cached breakdown.

At the top of Usage, switch between Claude and Codex (opening on whichever tool you clicked from). "Cached" shows cached reads as a percentage of total tokens for both tools.

Codex stats count local input + output tokens (including cached input) for finished tasks only, **not actual ChatGPT plan deductions**. Active tasks are counted after completion; incomplete logs are flagged and never guessed.

Windows and WSL may use separate sign-in/log folders; Looppix Meter reads the current Windows user's `CODEX_HOME` or `.codex` by default and never reads WSL or other users' credentials automatically.

## Quit, updates & uninstall

Use "Updates" at the bottom of Settings to check the current version, check manually, or turn off auto-checks. When an update is ready, a dot appears beside "Settings" and an item appears in the tray menu. Nothing downloads or installs until you click "Update & restart". Portable builds, unregistered installs, or volumes without transactional file support show "Download page" instead.

Quit from the tray menu or the bottom of Settings. Quit before manually running an installer; in-app updates exit and relaunch automatically and can be cancelled before files are swapped. Uninstall via Windows "Installed apps" — this removes the startup entry and program files while keeping your settings and usage caches, and never touches Codex or original logs. For portable ZIP builds, extract to a permanent folder and run `LooppixMeter.exe` from there (do not pull out the EXE alone).

## Verification & release status

This is an unsigned Windows beta and not an official OpenAI, Anthropic, or Google product. Self-contained runtime — no Node.js or .NET installation required. Tested on a Windows 11 (x64) PC for install, upgrade, launch, and quota reads; Windows 10, ARM64, high DPI, and uninstall still await real-machine verification. See [PROGRESS.md](../PROGRESS.md).

## Development & building from source

Requires .NET 10 SDK, NSIS 3, and Python 3 (build/test tools only, not end-user prerequisites).

- Windows: run `Windows/Scripts/build.ps1` from the repo root.
- Mac: run `Windows/Scripts/build.sh` (set `LOOPPIX_DOTNET` if needed).
- Core checks: `dotnet run --project Windows/LooppixMeter.Checks -c Release` (subprocess mocks require Python 3).
- Offscreen visual checks: `dotnet run --project Windows/LooppixMeter.VisualChecks -c Release -- .build/visual-checks` (simulated data only; does not replace real Windows testing).
- Split/parallel runs: build once, then pass `--theme light|dark`, `--lang zh-Hans|zh-Hant|en`, and/or `--size small|standard|large|extraLarge`. Use `--purity-shots`, `--update-shots`, `--claude-shots`, `--page-shots`, `--scene-shots <dir> --only ...`, or `--owner <dir>` to export screenshots.
- Preview modes (all simulated, no network or settings writes): `--preview --update available`, `--preview --claude paused --estimate 40 --usage partial`, `--preview --open settings|weekly|weekly-partial|weekly-none|compare`, `--preview --purity two-exits`.
- Isolated clipboard test: pass `--test-clipboard` to VisualChecks (runs in a separate Window Station without touching your clipboard).
- Hosting ASN update: download `as.json` (~70 MB, keep out of git) from `ipverse/as-metadata` and run `python Windows/Scripts/update-hosting-asns.py <as.json> --commit <sha> --date <date>`.
- Package verification: `python3 Windows/Scripts/verify-packages.py` (requires 7-Zip).
