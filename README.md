# Gnoix · 个人自用版

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](./LICENSE)
[![Platform: iOS 16+](https://img.shields.io/badge/iOS-16.0%2B-lightgrey.svg)](https://developer.apple.com/ios/)

> **本仓库是 [oilycn/Gnoix](https://github.com/oilycn/Gnoix) 的个人自用 fork。**
> 只给作者本人用：随时会改、随时会坏，不发布正式包、不对外提供支持、不承诺与上游兼容。
> 想找官方开源版，请直接去上游仓库。

上游是什么（一句话）：面向 iOS 16+ 的模块化宿主，内置端内自签/续签与沙盒多任务容器，业务功能全部以独立的 `.gnoixplugin` 插件分发，宿主本身不含业务代码。

---

## 1. 这份自用版改了什么

- **文档**：README / QUICKSTART / SECURITY 改写为自用说明，移除对外发布承诺、官方网址与支持入口。
- **后续改动**：直接落在 `main` 上，不再区分「开源宿主」与「个人构建」两条线。

随时查看与上游的真实差异：

```bash
git fetch upstream
git log --oneline upstream/main..main
git diff --stat upstream/main..main
```

## 2. 与上游同步

```bash
git fetch upstream
git merge --ff-only upstream/main   # 没有本地改动时直接快进
git push origin main
```

- 上游地址：<https://github.com/oilycn/Gnoix>
- 本地已有改动时：先 `git stash`，或用 `git rebase upstream/main`。
- 发生冲突的文件多半是文档；规则是**文档保留自用版写法**，代码以上游为准。

## 3. 构建（摘要）

完整步骤见 [QUICKSTART.md](./QUICKSTART.md)。

```bash
git clone https://github.com/wdlaoshu/Gnoix.git
cd Gnoix
cp Config.example.xcconfig Config.local.xcconfig   # 填 DEVELOPMENT_TEAM / GNOIX_BUNDLE_ID_PREFIX
pod install
open Gnoix.xcworkspace
```

- 只能真机或 `generic/platform=iOS` 构建：`Frameworks/` 里的预编译二进制只带 arm64 设备切片，模拟器链接必失败。
- 自用构建优先用 `Gnoix/Gnoix.Contributor.entitlements`；完整版 entitlements 需要付费账号或侧载工具重写。
- 仅验证编译：

```bash
xcodebuild -workspace Gnoix.xcworkspace -scheme Gnoix -configuration Debug \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM="" build
```

## 4. 目录结构

| 路径 | 内容 |
| :--- | :--- |
| `Gnoix/AutoSign/` | 端内签名与续签：Anisette V3、GrandSlam 票据、RSD 回环安装、证书与描述文件管理 |
| `Gnoix/Container/`、`LiveProcess/` | LiveContainer 核心、多任务浮窗、JIT/TXM 调试挂载、桌面快捷图标 |
| `Gnoix/PluginHost/`、`PluginKit/` | 插件宿主与 ABI 稳定 SDK（`GnoixPluginKit`，MIT），以 `.gnoixplugin` 动态加载 |
| `GnoixHostUI/` | 全部界面代码（`Gnoix/` 通过 fileSystemSynchronizedGroup 编进该 framework） |
| `scripts/` | 构建与同步脚本、`yingmu_bridge` 影幕 JAR 桥接 |
| `Frameworks/` | 预编译二进制，来源与重建方式见 [DEPENDENCIES.md](./DEPENDENCIES.md) |

## 5. 自用约定

- 不提 PR、不跟上游 Issues / Release 节奏；上游的问题只在上游反馈（见 [SECURITY.md](./SECURITY.md)）。
- 任何证书、密钥、Token 都不进仓库：本地放 `Config.local.xcconfig`、`scripts/release_config.env`（均已被 gitignore），提交前过一眼 `git status`。
- 发布流水线（Cloudflare Worker、R2、Telegram 上报、`build.sh` 打包）在自用场景按需启用，默认不参与。

## 6. 许可

- 宿主沿用上游 **AGPL-3.0**，`PluginKit/` 插件 SDK 为 **MIT**；fork 不改变任何许可义务。
- 第三方组件清单与完整协议文本见 [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md) 与 [`Licenses/`](./Licenses/)。
