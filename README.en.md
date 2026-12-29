<div align="center">
  <img src="Assets/AppIcon.iconset/icon_256x256.png" width="104" height="104" alt="Macsoft X icon" />
  <h1>Macsoft X</h1>
  <p>A native SwiftUI menu bar app that gathers macOS app, App Store, and CLI package manager updates into one panel.</p>
  <p><a href="README.md">简体中文</a> · <strong>English</strong></p>
  <p>
    <a href="https://github.com/Jimmyzxk/MacSoftX/releases/latest"><img src="https://img.shields.io/github/v/release/Jimmyzxk/MacSoftX?style=flat-square&label=Release" alt="Latest Release" /></a>
    <img src="https://img.shields.io/badge/macOS-15%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift-5.9%2B%20%2F%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+ / SwiftUI" />
    <a href="LICENSE"><img src="https://img.shields.io/github/license/Jimmyzxk/MacSoftX?style=flat-square&label=License" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/Dependencies-0-16A34A?style=flat-square" alt="Zero Dependencies" />
  </p>
  <p>
    <a href="#install">Install</a> ·
    <a href="#supported-sources">Supported Sources</a> ·
    <a href="#features">Features</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#security--privacy">Security &amp; Privacy</a> ·
    <a href="#known-limitations">Known Limitations</a> ·
    <a href="#development">Development</a>
  </p>
</div>

<p align="center">
  <img src="docs/images/main-window.png" width="880" alt="Macsoft X main window" />
</p>

## Why

Software updates on macOS are split across separate tools: apps dragged into `/Applications`, Mac App Store apps, Homebrew formulae/casks, and global `npm`, `gem`, or `uv` packages. Each tool only tracks what it installed, so checking what has a new version means opening multiple apps and running multiple terminal commands.

Macsoft X uses native SwiftUI (with zero third-party dependencies) to collect those sources into one menu bar popover and main window, along with an installed software inventory, optional Homebrew adoption, uninstall plans, and Trash-based leftover cleanup. The interface supports Simplified Chinese and English (`System`, `简体中文`, or `English`) with instant switching in Settings.

## Supported Sources

Every external tool is optional. Missing tools are skipped automatically while other sources keep working.

| Source | Coverage | Update Method | Timeouts & Notes |
| :--- | :--- | :--- | :--- |
| **Homebrew** | Formulae / Casks | `brew upgrade` | Scan 60s / upgrade 600s |
| **App Store** | Installed purchases via `mas` | `mas upgrade` | Scan 60s / upgrade 600s (optional `mas` install) |
| **Sparkle Apps** | `.app` bundles with `SUFeedURL` | Parses HTTPS Appcast; adopts via Cask if matched, otherwise opens app or download page | Only `https://` feeds accepted; never marks handoffs as updated |
| **Standalone Apps** | Non-MAS `.app` bundles in `/Applications` and `~/Applications` | Checks Homebrew Cask public API; offers `--adopt` or `--force` | Cask install timeout 360s; cached 12h (misses 1h) |
| **npm Global** | `npm ls -g` / `outdated -g` | Uses your configured npm registry | Read-only scan probes mirrors without editing `~/.npmrc`; upgrade 300s |
| **RubyGems** | `gem list` / `gem outdated` | Uses your configured gem sources | Read-only scan probes mirrors without editing gem config (measured 97s → 28s); upgrade 300s |
| **uv tools** | `uv tool list --outdated` | `uv tool upgrade` | Scan 60s / upgrade 300s |
| **Local AI CLIs** | Allowlisted standalone CLIs in `~/.local/bin`, etc. (`claude`, `opencode`, `agy`, `muse`, `t3`, `hermes`, `omp`, etc.) | Read-only inventory display | Deduplicated against package managers; `--version` is not executed by default to prevent silent self-updates |

## Features

### Updates & Homebrew Adoption

- **Single panel with honest status**: The overview card and menu bar popover distinguish between "Up to Date" and partial/total source failures. Errors never show a green check mark, and hiding the error banner never clears the underlying error state.
- **Individual or sequential batch updates**: Update one item or all eligible items in order. Items requiring `sudo`, sign-in, or manual app updates are flagged and excluded from the batch queue.
- **Adopt standalone apps with Homebrew**: Inspect any unmanaged app in All Software / Manual to look up a matching Cask and choose `Adopt (--adopt)` or `Force (--force)`.
- **Dual-channel self-update**: Checks GitHub Releases after launch. Standalone DMG installs verify SHA-256, Bundle ID, version, and signature before replacing atomically and relaunching. Homebrew-managed installs run `brew upgrade --cask` so Caskroom stays in sync.

### Inventory & Curated Catalog

- **Software inventory**: Lists apps, package-managed CLI tools, and standalone local CLIs with source and management status, plus search, source filters, category filters, and keyboard shortcuts.
- **Curated catalog**: 33 AI desktop apps, AI coding CLIs, dev/terminal tools, and utilities (tokens checked against `formulae.brew.sh`), showing real local install status with one-click Homebrew install or adoption jump.

### Uninstall & Leftover Cleanup

- **Source-aware uninstall**: Package-managed items use their manager's uninstall command; standalone apps move to Trash.
- **Verified leftover cleanup**: Leftover scanning waits for a complete inventory. Items are sorted by size and split into confirmed vs. review-recommended groups. Files are rechecked for existence and modification time before moving via `trashItem`.

### Localization & macOS Integration

- **Bilingual UI**: Simplified Chinese (`zh-Hans`) and English (`en`), with a `System` option and instant switching in Settings.
- Template menu bar icon adapts to light/dark wallpapers and shows the pending update count.
- Notifications fire only when the set of pending updates changes.
- Supports scheduled scans, ignore rules (forever / snooze / skip once), launch at login, and Light / Dark / System themes.

## Screenshots

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/menubar-light.png" width="320" alt="Menu bar popover (Light)" /><br />
      <sub>Menu bar popover (Light)</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/menubar-dark.png" width="320" alt="Menu bar popover (Dark)" /><br />
      <sub>Menu bar popover (Dark)</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/all-software-dark.png" width="100%" alt="All Software and inspector (Dark)" /><br />
      <sub>All Software &amp; inspector (Dark · Local AI CLIs)</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/recommended.png" width="100%" alt="Curated catalog" /><br />
      <sub>Curated catalog (live install &amp; adoption state)</sub>
    </td>
  </tr>
</table>

## Install

### Option 1: Homebrew (Recommended)

```bash
brew tap Jimmyzxk/tap
# On Homebrew 6+ with third-party tap trust enabled:
brew trust jimmyzxk/tap
brew install --cask macsoftx
```

Upgrade and uninstall:

```bash
brew upgrade --cask macsoftx
brew uninstall --cask macsoftx
```

### Option 2: Download DMG

Download `MacsoftX-1.1.1.dmg` (Universal binary, `arm64` + `x86_64`) from [Releases](https://github.com/Jimmyzxk/MacSoftX/releases/latest), open it, and drag `Macsoft X.app` into Applications. Requires **macOS 15 or later** (Apple Silicon / Intel).

### First launch & Gatekeeper

Builds are ad-hoc signed and not notarized with Apple (which requires a $99/year Developer ID account). If macOS blocks the first launch, click **Open Anyway** in **System Settings → Privacy & Security**, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/Macsoft X.app"
```

### Optional Dependencies

| Tool | Purpose | Install |
| :--- | :--- | :--- |
| Homebrew | Formula / Cask updates and catalog installs | [brew.sh](https://brew.sh) |
| `mas` | Mac App Store updates | One-click inside Settings, or `brew install mas` |
| Node.js | npm global updates | [nodejs.org](https://nodejs.org) |
| Ruby | RubyGems updates | Included with macOS |
| `uv` | `uv tool` updates | [astral.sh/uv](https://astral.sh/uv) |

## Security & Privacy

- **No telemetry, no account, no ads, zero third-party dependencies**: Uses Apple system frameworks only. Network calls are limited to the Homebrew public API, HTTPS Appcast feeds declared by installed apps, GitHub Releases, and read-only npm/RubyGems mirror probes.
- **Recoverable deletion**: App and leftover cleanup always use `FileManager.trashItem`, resolving `realpath`, rejecting symlinks, and validating parent directory allowlists first. Only `SelfUpdateService` calls `removeItem` on its own temporary staging folders.
- **No shell string interpolation**: Subprocesses run via `Process.arguments` arrays only; Cask tokens are validated against an allowlist regex.
- **Feed & self-update verification**: `AppcastFetcher` accepts `https://` only. `SelfUpdateParser` accepts HTTPS downloads from `github.com` / `*.githubusercontent.com` only, verifying SHA-256, Bundle ID, version, and signature before replacing.
- **Least privilege & state safety**: `state.json` is written atomically via `StateStore.update` with `0o600` permissions, `.bak` fallback, and corrupt backups. `/Volumes/*` is excluded from scanning by default to avoid removable-volume prompts.
- **Read-only local CLI detection**: `LocalCliScanner` leaves `allowVersionProbe = false` by default (`agy` and `muse` were observed to self-update on `--version`), reading versions from symlink paths or plain-text files instead and avoiding targets on external volumes.

Full audit notes are available in [docs/14-audit-20260924.md](docs/14-audit-20260924.md).

## Known Limitations

- **GUI installers that hang**: Some apps (such as QuarkCloudDrive) ship interactive GUI installers that stall in non-interactive mode. Updates time out after 6 minutes and suggest updating manually.
- **Sequential updates**: Batch updates run one item at a time so failures are clear and quitting can interrupt safely.
- **No silent elevation or login**: Updates requiring `sudo` or account sign-in are surfaced as prompts only.
- **Local AI CLIs are read-only**: Macsoft X does not check, upgrade, or uninstall standalone CLI binaries to avoid side effects.
- **External volume permissions**: `/Volumes/*` is not scanned by default. If you manually add an external folder or keep `npm`/`node` symlinked on an external SSD, macOS may re-prompt for Removable Volumes after an ad-hoc signed upgrade.
- **Not Apple-notarized**: First launch requires allowing the app past Gatekeeper.

## CLI Modes

The executable also exposes JSON modes for debugging or scripting:

```bash
.build/debug/upmac --scan          # Full scan (includes Cask API checks)
.build/debug/upmac --scan-fast     # Fast scan (skips Cask network checks)
.build/debug/upmac --inventory     # Installed software inventory (includes local CLIs)
```

## Development

- **Runtime**: macOS 15.0 or later (Apple Silicon / Intel)
- **Build**: Xcode 26 or later (uses `ToolbarSpacer` from the macOS 26 SDK), Swift 5.9+

```bash
git clone https://github.com/Jimmyzxk/MacSoftX.git
cd MacSoftX

swift build -Xswiftc -warnings-as-errors   # Zero-warning build
swift test -Xswiftc -warnings-as-errors    # 194 unit tests (incl. localization parity)
swift build -c release --arch arm64 --arch x86_64  # Universal release build (Apple Silicon + Intel)
./Scripts/make-app.sh                              # Builds build/Macsoft X.app (ad-hoc signed)
./Scripts/make-dmg.sh                      # Builds distributable DMG
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture rules and security constraints. Adding a new package manager only requires conforming to `UpdateProvider`.

## License

[MIT](LICENSE)
