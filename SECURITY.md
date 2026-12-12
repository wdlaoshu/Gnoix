# 安全说明 / Security

## 仓库性质

本仓库是 [oilycn/Gnoix](https://github.com/oilycn/Gnoix) 的**个人自用 fork**：

- **不接收安全报告，也不提供安全支持**，没有维护窗口与披露流程。
- 本仓库的代码问题请直接提给上游。

## 上游报告渠道

发现宿主 / `PluginKit` / 签名与安装链路的安全问题，走上游：

- GitHub 私密漏洞报告：<https://github.com/oilycn/Gnoix/security/advisories/new>
- 邮件（不含利用细节）：`i@oily.cn`，说明受影响版本与联系方式

报告时尽量带上：受影响版本 / Build、最小复现步骤或 PoC、影响范围（宿主、插件加载、签名流程等）、是否已公开。

## 自用版的密钥纪律

- 仓库内不包含 `.p12` / `.p8` / `.key` / `.mobileprovision`，也不包含 R2、Telegram、GitHub Token。
- 本地凭据只放在已被 gitignore 的文件里：`Config.local.xcconfig`、`scripts/release_config.env`；提交前用 `git status` 复核一遍。
- 第三方 `.gnoixplugin` 不得把内容解密密钥、接口签名密钥或账号凭据硬编码进仓库，这类数据留在私有插件或服务端。
- 怀疑凭据已泄露：先在对应平台轮换，再考虑是否同步上游。

## 范围

上游列出的受理范围（宿主、插件加载、签名与配对文件处理、更新下载链路完整性、敏感信息泄露）依然成立，只是受理方是上游而不是本仓库。

以下不在任何一方范围内：第三方 `.gnoixplugin` 自身的实现问题、自建的 Anisette / 代理 / 自签服务、需要越狱或物理接触才能触发的问题（除非能进一步提权）、Apple ID 账号本身的安全问题。
