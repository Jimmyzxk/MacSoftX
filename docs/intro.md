# Macsoft X：把 Mac 上散落的软件更新，收进一个面板

原生 SwiftUI 菜单栏软件更新管理器。免费开源，MIT 协议，零第三方依赖。

## 为什么做

Mac 上的软件更新散在互不相通的通道里：手动拖进 `/Applications` 的应用、App Store 应用、Homebrew 的 formula/cask、终端里的 `npm` / `gem` / `uv` 工具。每个工具只认自己装过的东西，要知道「哪些软件该更新」，只能挨个打开应用和终端命令去查。

## 能做什么

- **多源统一扫描**：汇总 Homebrew（Formula / Cask）、App Store（`mas`）、Sparkle 应用（Appcast）、独立 `.app`（Homebrew Cask 比对）、`npm`、`gem`、`uv`，并只读识别 `~/.local/bin` 等目录中独立安装的 AI CLI（自动去重，不执行 `--version` 防静默自更新）
- **独立应用交由 Homebrew 接管**：在详情栏查询对应 Cask，支持原地接管（`--adopt`）或覆盖安装（`--force`）
- **状态诚实**：部分或全部来源失败时明确提示失败数，绝不在出错时显示「已是最新」
- **常用软件目录**：整理了 33 项 AI 桌面端、AI CLI、开发终端与装机工具，实时对照本机状态，支持 Homebrew 安装或跳转接管
- **卸载与残留清理**：受管软件走原包管理器卸载，独立应用与残留经路径校验后一律 `trashItem` 移入废纸篓
- **双通道自更新**：DMG 版校验 SHA-256、Bundle ID、版本号与签名后原子替换重启；Homebrew 托管版自动走 `brew upgrade --cask`
- **双语界面与菜单栏常驻**：支持「跟随系统 / 简体中文 / English」即时切换；图标随壁纸明暗反色并显示待更新数，支持增量通知、定时扫描、忽略规则与深浅色外观

只读扫描 `npm` 与 RubyGems 时会自动探测国内镜像，不修改 `~/.npmrc` 和 gem sources。实测把 gem 扫描从 97 秒降到 28 秒。

## 安装

通过 Homebrew 安装（推荐）：

```bash
brew tap Jimmyzxk/tap
# Homebrew 6+ 若启用了第三方 tap 信任校验，先执行：
brew trust jimmyzxk/tap
brew install --cask macsoftx
```

也可以直接下载 [Releases](https://github.com/Jimmyzxk/MacSoftX/releases/latest) 里的 `MacsoftX-1.1.2.dmg`（Universal 通用二进制，支持 Apple Silicon 与 Intel），打开后将 `Macsoft X.app` 拖进「应用程序」。需要 **macOS 15 或更高**。

应用采用 ad-hoc 签名，未做 Apple 公证。首次打开需在「系统设置 → 隐私与安全性」点「仍要打开」，或执行：

```bash
xattr -dr com.apple.quarantine "/Applications/Macsoft X.app"
```

## 隐私

无内购、无订阅、无广告、无需账号。不采集数据，不上传信息。网络请求仅限于查询 Homebrew 公共 API、应用自身的 HTTPS Appcast、GitHub Releases 与只读扫描镜像探测。

## 已知限制

- 少数应用自带 GUI 安装器（如夸克网盘），无交互安装时会静默挂起，6 分钟后超时并提示改为手动处理
- 批量更新串行执行，便于定位失败并支持随时中断
- 需要管理员权限或登录凭据的更新仅做提示，不代为提权
- 本地独立 AI CLI 仅只读展示，不自动更新或卸载
- 默认不扫描 `/Volumes/*` 外置盘；若手动添加外置盘目录，或 `npm` / `node` 软链在外置盘上，升级后可能需要重新授权「可移除宗卷」

## 参与

- 仓库：https://github.com/Jimmyzxk/MacSoftX
- 贡献指南：[CONTRIBUTING.md](../CONTRIBUTING.md)
- 代码审计报告：[docs/14-audit-20260924.md](14-audit-20260924.md)
