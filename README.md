<div align="center">
  <img src="Assets/AppIcon.iconset/icon_256x256.png" width="104" height="104" alt="Macsoft X 图标" />
  <h1>Macsoft X</h1>
  <p>把 macOS 独立应用、App Store 与终端包管理器的更新收进一个菜单栏面板。</p>
  <p><strong>简体中文</strong> · <a href="README.en.md">English</a></p>
  <p>
    <a href="https://github.com/Jimmyzxk/MacSoftX/releases/latest"><img src="https://img.shields.io/github/v/release/Jimmyzxk/MacSoftX?style=flat-square&label=Release" alt="Latest Release" /></a>
    <img src="https://img.shields.io/badge/macOS-15%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift-5.9%2B%20%2F%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+ / SwiftUI" />
    <a href="LICENSE"><img src="https://img.shields.io/github/license/Jimmyzxk/MacSoftX?style=flat-square&label=License" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/Dependencies-0-16A34A?style=flat-square" alt="Zero Dependencies" />
  </p>
  <p>
    <a href="#安装">安装</a> ·
    <a href="#支持来源">支持来源</a> ·
    <a href="#功能">功能</a> ·
    <a href="#界面预览">界面预览</a> ·
    <a href="#安全与隐私">安全与隐私</a> ·
    <a href="#已知限制">已知限制</a> ·
    <a href="#开发与构建">开发与构建</a>
  </p>
</div>

<p align="center">
  <img src="docs/images/main-window.png" width="880" alt="Macsoft X 待更新主窗口（v1.0.17）" />
</p>

## 为什么做

Mac 上的软件更新长期分散在不同通道：手动拖进 `/Applications` 的应用、App Store 应用、Homebrew 的 formula/cask，以及终端里的 `npm`、`gem`、`uv` 工具。每个工具只管自己装的那部分，确认“哪些软件有新版”需要分别打开多个应用和终端命令。

Macsoft X 用原生 SwiftUI（零第三方依赖）把这些通道汇总到一个菜单栏面板和主窗口里，并在本地完成清单整理、按需交由 Homebrew 接管、卸载与残留移入废纸篓。

## 支持来源

所有外部工具均为可选依赖；缺少哪个工具时会自动跳过对应来源，其余来源正常工作。

| 来源 | 识别范围 | 更新方式 | 超时与备注 |
| :--- | :--- | :--- | :--- |
| **Homebrew** | Formula / Cask | `brew upgrade` | 扫描 60s / 升级 600s |
| **App Store** | 通过 `mas` 读取已购应用 | `mas upgrade` | 扫描 60s / 升级 600s（可选安装 `mas`） |
| **Sparkle 应用** | 含 `SUFeedURL` 的 `.app` | 解析 HTTPS Appcast；有匹配 Cask 可接管，否则移交应用或官方下载页 | 仅接受 `https://` feed，无 Cask 时不伪装为已更新 |
| **独立安装应用** | `/Applications` 与 `~/Applications` 下的非 App Store `.app` | 查询 Homebrew Cask 公共 API 比对版本；可选择 `--adopt` 原地接管或 `--force` 覆盖安装 | Cask 安装超时 360s；结果缓存 12h（未命中缓存 1h） |
| **npm 全局包** | `npm ls -g` / `outdated -g` | 原有 npm 源升级 | 只读扫描自动探测国内镜像（不改 `~/.npmrc`）；升级 300s |
| **RubyGems** | `gem list` / `gem outdated` | 原有 gem 源升级 | 只读扫描自动探测国内镜像（不改 gem sources）；实测 97s → 28s；升级 300s |
| **uv tool** | `uv tool list --outdated` | `uv tool upgrade` | 扫描 60s / 升级 300s |
| **本地独立 AI CLI** | `~/.local/bin` 等目录白名单探测（`claude`、`opencode`、`agy`、`muse`、`t3`、`hermes`、`omp` 等） | 仅只读展示，不自动更新或卸载 | 自动与包管理器去重；默认不执行 `--version`，防止触发静默自更新 |

## 功能

### 更新与接管

- **单面板汇总 + 状态诚实**：顶部概览卡与菜单栏弹窗严格区分「全部最新」与「部分/全部来源获取失败」；出错时不会亮绿勾，收起错误横幅也不会清空底层错误状态。
- **逐项 / 批量串行更新**：可只更新指定项目或一键更新全部可自动完成项；需管理员权限、需登录或无匹配 Cask 的应用会明确标注原因，不混入批量队列。
- **独立应用交由 Homebrew 接管**：在「全部软件 / 手动安装」详情栏可主动查询匹配 Cask，选择「原地接管（`--adopt`）」或「覆盖安装（`--force`）」。
- **双通道自更新**：启动后静默检查 GitHub Releases；独立 DMG 版下载后校验 SHA-256、Bundle ID、版本号与签名并原子替换重启，Homebrew 托管版自动走 `brew upgrade --cask`，避免 Caskroom 版本记录分裂。

### 软件清单与常用推荐

- **全盘软件清单**：列出应用、命令行包及本地独立 CLI，标注来源与是否受包管理器托管；支持搜索、来源筛选、类型筛选与键盘导航。
- **常用软件目录**：整理了 33 项 AI 桌面端、AI 编程 CLI、开发终端与常用效率工具（token 均经 `formulae.brew.sh` 校验），实时对照本机状态并支持通过 Homebrew 安装或前往接管。

### 卸载与残留清理

- **按来源卸载**：包管理器托管软件调用对应卸载命令；独立应用直接移入废纸篓。
- **残留扫描与安全复核**：仅在软件清单完整加载后执行残留匹配；按占用大小排序并区分确认/疑似项，清理前再次复核文件存在性与修改时间，统一通过 `trashItem` 移入废纸篓。

### 菜单栏与系统集成

- **简体中文 / English 双语切换**：内置「跟随系统 / 简体中文 / English」，设置中切换后即时生效，时间/日期格式同步跟随所选语言。
- 菜单栏图标按壁纸明暗自动反色（Template Icon），旁侧直接显示待更新数量。
- 仅在出现新的待更新集合时推送通知，避免重复打扰。
- 支持定时扫描、忽略规则（永久 / 指定天数 / 跳过本次）、开机自启、深色 / 浅色 / 跟随系统。

## 界面预览

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/menubar-light.png" width="320" alt="菜单栏弹窗（浅色）" /><br />
      <sub>菜单栏弹窗（浅色）</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/menubar-dark.png" width="320" alt="菜单栏弹窗（深色）" /><br />
      <sub>菜单栏弹窗（深色）</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/all-software-dark.png" width="100%" alt="全部软件与检查器（深色）" /><br />
      <sub>全部软件与右侧检查器（深色 · 含本地 AI CLI）</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/recommended.png" width="100%" alt="常用软件目录" /><br />
      <sub>常用软件目录（按本机状态区分安装 / 接管）</sub>
    </td>
  </tr>
</table>

## 安装

### 方式一：Homebrew（推荐）

```bash
brew tap Jimmyzxk/tap
# Homebrew 6+ 若启用了第三方 tap 信任校验，先执行：
brew trust jimmyzxk/tap
brew install --cask macsoftx
```

升级与卸载：

```bash
brew upgrade --cask macsoftx
brew uninstall --cask macsoftx
```

### 方式二：下载 DMG

从 [Releases](https://github.com/Jimmyzxk/MacSoftX/releases/latest) 下载 `MacsoftX-1.1.2.dmg`（Universal 通用二进制，`arm64` + `x86_64`），打开后将 `Macsoft X.app` 拖入「应用程序」。需要 **macOS 15 或更高**（Apple Silicon / Intel）。

### 首次打开被 Gatekeeper 拦截

项目目前使用 ad-hoc 签名，未经 Apple 公证（需要每年 99 美元的 Developer ID 账号）。首次打开若被拦截，可在「系统设置 → 隐私与安全性」点击「仍要打开」，或执行：

```bash
xattr -dr com.apple.quarantine "/Applications/Macsoft X.app"
```

### 可选依赖

| 工具 | 用途 | 安装 |
| :--- | :--- | :--- |
| Homebrew | Formula / Cask 更新与常用软件安装 | [brew.sh](https://brew.sh) |
| `mas` | Mac App Store 更新 | 应用设置内一键安装，或 `brew install mas` |
| Node.js | npm 全局包更新 | [nodejs.org](https://nodejs.org) |
| Ruby | RubyGems 更新 | macOS 自带 |
| `uv` | `uv tool` 更新 | [astral.sh/uv](https://astral.sh/uv) |

## 安全与隐私

- **零遥测、零账号、零广告、零第三方依赖**：项目仅使用 macOS 系统框架；网络请求仅限于查询 Homebrew 公共 API、各应用公布的 HTTPS Appcast、GitHub Releases，以及只读扫描时的 npm/RubyGems 镜像探测。
- **用户文件删除一律可恢复**：应用与残留清理均使用 `FileManager.trashItem` 移入废纸篓，并在删除前解析 `realpath`、拒绝符号链接本身、校验路径位于允许父目录白名单内。仅 `SelfUpdateService` 会用 `removeItem` 清理自身创建的临时下载与解包目录。
- **无 shell 字符串拼接**：子进程统一通过 `Process.arguments` 参数数组执行；Cask token 严格校验正则白名单。
- **输入源与自更新校验**：`AppcastFetcher` 仅允许 `https://`；`SelfUpdateParser` 限制仅接受 `github.com` / `*.githubusercontent.com` 的 HTTPS 下载地址，并核验 SHA-256、Bundle ID、版本号与签名。
- **最小权限与配置保护**：`state.json` 通过 `StateStore.update` 单入口原子写入，保留 `.bak` 与损坏备份，权限收紧至 `0o600`；默认不自动枚举 `/Volumes/*`，避免每次启动或升级后触发「可移除宗卷」权限弹窗。
- **只读探测本地 CLI**：`LocalCliScanner` 默认不启动 `--version`（实测 `agy`、`muse` 会在 `--version` 时触发静默自更新），优先从符号链接路径或纯文本版本文件读取版本号，并避免探测指向外置卷的目标。

完整的三线审计记录见 [docs/14-audit-20260924.md](docs/14-audit-20260924.md)。

## 已知限制

- **GUI 安装器挂起**：少数软件（如夸克网盘）自带图形化安装器，在无交互环境下会静默挂起；此类更新会在 6 分钟后超时并提示改为手动处理。
- **串行执行更新**：批量更新按顺序逐项执行，以便明确失败位置并支持退出中断。
- **不代为提权或登录**：涉及 `sudo` 管理员权限或账号登录的更新仅做提示。
- **本地独立 AI CLI 仅只读展示**：不代为检查新版本、更新或卸载，避免破坏各工具自身的安装器或触发副作用。
- **外置卷权限**：默认不扫描 `/Volumes/*`；若手动添加外置盘目录，或 `npm` / `node` 软链在外置 SSD 上，ad-hoc 签名升级后 macOS 可能要求重新授权「可移除宗卷」。
- **未经 Apple 公证**：首次安装需手动放行 Gatekeeper。

## 常见问题

<details>
<summary><strong>升级后 npm 突然报错，但终端里执行正常？</strong></summary>

如果本机的 `node`、`npm` 或 `~/.npm` 软链到了外置盘（如 `/Volumes/...`），ad-hoc 签名版本升级后签名哈希变化，macOS 会拦截应用访问可移除宗卷。前往「系统设置 → 隐私与安全性 → 文件与文件夹 → Macsoft X」重新开启「可移除宗卷」后重新扫描即可。

</details>

<details>
<summary><strong>外置盘 `/Volumes` 上的应用没有被扫到？</strong></summary>

为了避免启动时频繁弹出系统权限提示，应用默认仅扫描 `/Applications` 和 `~/Applications`。如需扫描外置盘，请在「设置 → 扫描范围」手动添加对应目录。

</details>

<details>
<summary><strong>为什么运行要求是 macOS 15，构建要求却是 Xcode 26？</strong></summary>

部署目标为 macOS 15.0，但工具栏布局使用了 macOS 26 SDK 引入的 `ToolbarSpacer`。用更早的 Xcode 构建会报 `cannot find 'ToolbarSpacer' in scope`。

</details>

<details>
<summary><strong>配置文件存放在哪里？</strong></summary>

用户配置、忽略规则、自定义扫描目录与 Cask 版本缓存存放在 `~/Library/Application Support/upmac/state.json`。

</details>

## 命令行与脚本模式

除了图形界面，可执行文件也提供 JSON 输出模式，便于排查问题或接入脚本：

```bash
.build/debug/upmac --scan          # 全源扫描（含 Cask 版本检测）
.build/debug/upmac --scan-fast     # 快速扫描（跳过 Cask 网络检测）
.build/debug/upmac --inventory     # 已安装软件清单（含本地 CLI）
```

## 开发与构建

- **运行要求**：macOS 15.0 或更高（Apple Silicon / Intel）
- **构建要求**：Xcode 26 或更高、Swift 5.9+

```bash
git clone https://github.com/Jimmyzxk/MacSoftX.git
cd MacSoftX

swift build -Xswiftc -warnings-as-errors   # 零警告构建
swift test -Xswiftc -warnings-as-errors    # 197 项单元测试（含多语言对齐校验）
swift build -c release --arch arm64 --arch x86_64  # Universal 通用构建（Apple Silicon + Intel）
./Scripts/make-app.sh                              # 生成 build/Macsoft X.app（ad-hoc 签名）
./Scripts/make-dmg.sh                      # 生成可分发 DMG
```

架构约定与安全红线见 [CONTRIBUTING.md](CONTRIBUTING.md)；新增包管理器只需实现 `UpdateProvider` 协议。

## 文档

| 文档 | 内容 |
| :--- | :--- |
| [docs/01-architecture.md](docs/01-architecture.md) | 架构与 `UpdateProvider` 协议 |
| [docs/08-design-spec.md](docs/08-design-spec.md) | 设计规范与状态诚实性约束 |
| [docs/13-install.md](docs/13-install.md) | 安装、升级、卸载与故障排查 |
| [docs/14-audit-20260924.md](docs/14-audit-20260924.md) | 性能、安全与稳定性代码审计报告 |
| [docs/intro.md](docs/intro.md) | 项目简介短版（适合发布公告 / Discussion） |
| [CONTRIBUTING.md](CONTRIBUTING.md) | 贡献指南与开发红线 |

## 许可

[MIT](LICENSE)
