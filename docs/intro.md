# Macsoft X

Mac 菜单栏软件更新管理器。免费开源，MIT 协议。

## 为什么做

Mac 上的软件更新散在四个互不相通的地方：手动拖进 `/Applications` 的应用、App Store 应用、Homebrew 的包、终端里的命令行工具（npm / gem / uv）。每个工具只认自己装过的东西，所以「哪些软件该更新」得挨个去问。

手动拖进来的那些应用尤其麻烦——它们没有统一的更新机制，只能一个个打开、点菜单、等它自己检查。

## 能做什么

- 四个渠道一次扫完，每个软件都标出来源
- **手动安装的应用可以直接更新**：从 Homebrew 的 cask 定义里查到最新版本号做比对，执行 `brew install --cask --force` 装上新版，之后这个应用就归 Homebrew 管了
- 一键全部更新，或只更新指定的几个
- 软件清单：全盘扫描，标注来源与是否被包管理器托管
- 卸载与残留清理，所有删除进废纸篓可恢复
- 菜单栏常驻显示待更新数量，支持通知、定时扫描、忽略规则

npm 与 RubyGems 的只读扫描会自动使用国内镜像，不改动你的 `~/.npmrc` 和 gem sources。实测把 gem 扫描从 97 秒降到 28 秒。

## 安装

可以通过 Homebrew 安装：

```bash
brew tap Jimmyzxk/tap
# Homebrew 6+ 若启用了第三方 tap 信任校验，先执行：
brew trust jimmyzxk/tap
brew install --cask macsoftx
```

也可以直接下载 [Releases](https://github.com/Jimmyzxk/MacSoftX/releases/latest) 里的 `MacsoftX-1.0.11.dmg`，打开后把 Macsoft X 拖进「应用程序」。需要 **macOS 15 或更高**。

应用没有做 Apple 公证，首次打开需在「系统设置 → 隐私与安全性」点「仍要打开」，或执行：

```bash
xattr -d com.apple.quarantine /Applications/Macsoft\ X.app
```

## 隐私

没有内购、订阅、广告，不需要注册账号。不采集数据，不上传信息。唯一的网络请求是查询 Homebrew 公共 API 的应用版本号，以及读取各个应用自己公布的更新源。

## 已知限制

- 少数应用用自带 GUI 安装器（如夸克网盘），安装器会静默挂起。这类更新会在 6 分钟后超时并提示改为手动处理
- 更新是串行执行的，一次指定多个软件时按顺序来，中途可随时退出
- 对需要管理员权限或登录凭据的更新，只做提示，不会代你提权

## 参与

代码全部在 GitHub 上，可以自己审计、编译、修改，也欢迎提 issue。

- 仓库：https://github.com/Jimmyzxk/MacSoftX
- 贡献指南：[CONTRIBUTING.md](CONTRIBUTING.md)
- 代码审计报告：[docs/14-audit-20260924.md](docs/14-audit-20260924.md)
