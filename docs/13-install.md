# 13 · 安装说明

> 适用于 Macsoft X 1.0.4+，未使用 Apple 付费证书签名属开源项目常见情况，本页说明如何安全安装、更新与卸载。

## 系统要求

- macOS 15.0 及以上
- Apple Silicon / Intel

## 方式一（推荐）：Homebrew 安装

```bash
# 添加 tap
brew tap Jimmyzxk/tap

# Homebrew 6+ 若启用了 $HOMEBREW_REQUIRE_TAP_TRUST，需先信任该 tap
brew trust jimmyzxk/tap

# 安装
brew install --cask macsoftx

# 更新
brew upgrade --cask macsoftx
```

首次打开若被 Gatekeeper 拦截，在「系统设置 → 隐私与安全性」点击「仍要打开」，或执行：

```bash
xattr -dr com.apple.quarantine "/Applications/Macsoft X.app"
```

## 方式二：下载 DMG 手动安装

1. 从 [Releases](https://github.com/Jimmyzxk/MacSoftX/releases/latest) 下载 `MacsoftX-<version>.dmg`
2. 双击打开 DMG，将 `Macsoft X.app` 拖入 `Applications` 快捷方式
3. 首次打开若被拦截：
   - 点击「完成」（不要点「移到废纸篓」）
   - 打开「系统设置 → 隐私与安全性」→ 点击「仍要打开」
   - 或直接执行 `xattr -dr com.apple.quarantine "/Applications/Macsoft X.app"`

## 应用内自更新

Macsoft X 启动后会静默检查 GitHub Releases 新版本，发现新版时可在「设置 → 关于与更新」升级：

- **独立 DMG 安装版**：下载对应 DMG，校验 SHA-256、Bundle ID、版本号与签名，确认无误后在同目录原子替换并自动重启。
- **Homebrew Cask 托管版**：自动执行 `brew upgrade --cask macsoftx`（仅快进拉取 `jimmyzxk/tap`），避免 Caskroom 版本记录与实际版本不一致；更新日志写入 `~/Library/Logs/MacsoftX-update.log`。

## 为什么需要解除隔离属性

Macsoft X 当前使用 ad-hoc 签名（`codesign -s -`），未使用 Apple Developer ID 付费证书签名，因此首次在他人机器上会被 Gatekeeper 拦截。源码公开可审计（MIT 协议）。

## 卸载

- Homebrew 安装的：

```bash
brew uninstall --cask macsoftx
```

- 手动安装的：直接将 `/Applications/Macsoft X.app` 移入废纸篓

`~/Library/Application Support/upmac/` 下的用户配置可按需手动删除。

## 常见问题

**Q：通知权限如何开启？**
A：首次发现可更新项时系统会弹出通知授权请求；若误点拒绝，可在「设置 → 通知 → Macsoft X」中重新开启，或点击应用设置页的「前往系统设置」。

**Q：扫描不到外置盘 `/Volumes` 上的应用？**
A：默认不自动枚举 `/Volumes/*` 以避免每次升级后触发「可移除宗卷」弹窗。如需扫描外置盘应用，请在「设置 → 扫描范围」中添加对应目录。

**Q：升级后 npm 突然报错，但终端里执行正常？**
A：如果本机 `npm`、`node` 或 `~/.npm` 软链到了外置盘 `/Volumes/...`，ad-hoc 签名升级后哈希变化，macOS 可能拦截应用访问可移除宗卷。前往「系统设置 → 隐私与安全性 → 文件与文件夹 → Macsoft X」确认开启「可移除宗卷」后重新扫描。

**Q：如何反馈问题？**
A：[GitHub Issues](https://github.com/Jimmyzxk/MacSoftX/issues) 提交日志与系统版本，或本地运行 `.build/debug/upmac --scan` 贴出 JSON（脱敏后）。
