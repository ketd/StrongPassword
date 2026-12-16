# StrongPassword

[English](README.md) · **简体中文**

StrongPassword 是一款用 SwiftUI 开发的 macOS 原生账户管理器和密码生成器，界面为简体中文。你可以在三栏视图中浏览 gopass 目录、搜索账户、复制条目路径，也可以切换到本机钥匙串。密码生成器可以独立使用。

[下载 macOS 版](https://github.com/ketd/StrongPassword/releases/latest) · [从源码构建](#从源码构建) · [MIT 许可证](LICENSE)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/accounts-dark.png"><img src="docs/screenshots/accounts-light.png" alt="在账户管理的三栏视图中选中模拟条目 Demo，密码保持隐藏" width="100%"></picture>

| 密码生成 | 多行密码编辑 |
| :---: | :---: |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/generator-dark.png"><img src="docs/screenshots/generator-light.png" alt="密码生成器显示五个仅供演示的随机密码" width="100%"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/editor-multiline-dark.png"><img src="docs/screenshots/editor-multiline-light.png" alt="模拟账户的编辑表单，含示例域名、三行隐藏密码和备注" width="100%"></picture> |

*截图使用虚构账户。密码生成器中的示例仅供展示，请勿使用。*

## 下载安装

支持 **macOS 13 及以上版本**。同一个安装包适用于 Apple 芯片和 Intel Mac。

1. 从 [最新版本](https://github.com/ketd/StrongPassword/releases/latest) 下载 `StrongPassword-版本号-macOS-universal.zip` 和 `SHA256SUMS`，放在同一目录。
2. 在该目录打开终端，运行 `shasum -a 256 -c SHA256SUMS`。确认 ZIP 文件名后显示 `OK`。
3. 解压 ZIP，将 `StrongPassword.app` 拖入「应用程序」。

发布包采用临时签名（ad hoc），未经 Apple 公证。macOS 可能会阻止首次启动，你也可以[从源码构建](#从源码构建)。

## 开始使用

应用启动后进入「账户管理」。默认使用已配置的 [gopass](https://github.com/gopasspw/gopass)。在存储选择器中切换到 macOS 钥匙串，可以查看之前由 StrongPassword 保存在本机钥匙串中的账户。切换时不会迁移或删除任何条目。

| 快捷键 | 操作 |
| --- | --- |
| ⌘1 / ⌘2 | 切换到密码生成 / 账户管理 |
| ⌘F | 搜索所有目录 |
| ⌘N | 新建账户 |
| ⇧⌘C | 复制完整的 gopass 条目路径 |
| ⌥⌘C | 读取并复制所选账户的密码 |
| ⌘R | 刷新账户列表，或在生成器中重新生成密码 |

### 管理账户

在左栏选择目录，中栏会列出该目录及其子目录中的条目。选中条目后，在右栏查看详情。拖动分隔线可以调整栏宽。搜索结果会保留父目录路径，按回车键进入结果列表，再用方向键选择条目。

浏览、搜索和复制路径都不会解密 gopass 条目。显示或复制密码、编辑账户时，应用会按需解密所选条目。删除操作在「更多」菜单中。

新建 gopass 条目时，请填写完整路径，例如 `demo/mail`。用户名、网站和备注均可选。两种存储都支持多行备注。编辑器中的「生成」按钮会创建一个 24 位密码，包含大小写字母、数字和符号，并排除易混淆字符。

### 生成密码

设置长度、数量和字符类别。生成器使用 Apple Security 框架提供的随机数，默认保证每类已选字符至少出现一次。强度估算会随设置变化。长密码在界面中自动折行，复制时不会插入换行符。点击带加号的人像按钮即可将结果保存到账户。

## 网站图标与隐私

在「网站」中填入域名或网址，按 Tab 预览图标，或直接保存。已有的 gopass 条目可点击「获取网站图标」，这可能触发解锁提示，但不会显示或复制密码。自动获取失败后，应用会等待五分钟再尝试。点击「重试获取图标」或重新保存可以立即重试。

- 应用通过 HTTPS 直接访问网站首页和同站图标。请求不携带你输入的网址路径、查询参数、片段、账户凭据或 Cookie。目标网站可以看到请求和你的 IP 地址。
- 应用跳过 IP 地址、本地主机名、非标准端口和第三方图标服务。没有合适的图标时，列表和详情会显示钥匙图标。
- 缓存位于 `~/Library/Caches/local.strong-password.app/WebsiteIcons`。应用用条目 ID 的哈希值索引缩略图、站点哈希值和时间戳，不保存明文网址或条目名。图标本身仍可能让人辨认出网站。系统清理缓存后，应用可以重新获取图标。

## 使用 gopass

### 配置与解锁

请先安装并配置 gopass。应用会在 `/opt/homebrew/bin`、`/usr/local/bin` 和启动时继承的 `PATH` 中查找它，并沿用已有的加密接收者和 Git 远端配置。

使用 GPG 时，如果解锁提示只能在终端中显示，可以先在终端解锁，或配置图形化的 `pinentry-mac`。请在 GPG 对话框中输入私钥口令。StrongPassword 不接收或保存该口令。取消解锁会终止本次读取。

### 同步与编辑

每次本地保存或删除成功后，应用会运行 `gopass sync`，并刷新列表。**请先确认密码库的远端配置。** 同步失败时，本地更改会保留，可以点击重试或从工具栏手动同步。删除条目不会清除它在 Git 中的历史记录。

应用会拒绝重复的新路径，编辑时也会检查条目是否已被修改。表单不支持重命名已有路径。请避免同时在终端和应用中写入同一个条目。

应用通过子进程的标准输入和输出传递密码，不把密码写入命令行参数或明文临时文件，也不记录 gopass 的输出或错误流。已有的 gopass 钩子仍会运行。

### 多行密码与其他客户端

在 gopass 密码框中按 ⇧Return 或粘贴多行文字即可展开编辑器。保存和复制时会保留空格、空行及末尾换行符。钥匙串密码、条目路径、用户名和网站均为单行。

[gopass 默认将首行作为密码](https://github.com/gopasspw/gopass/blob/master/docs/secrets.md)。单行密码沿用标准格式。多行密码会以 UTF-8 编码后转换为 Base64，写入首行，并附加 `strongpassword-format: multiline-base64-v1` 标记。加密仍由 gopass 负责。

对于带标记的条目，`gopass show -o` 和其他客户端读到的是编码后的值。可在应用内复制原文，或在 macOS 中将命令输出通过管道传给 `base64 -D`。如果在其他客户端改回单行密码，请一并删除格式标记。

编辑器识别 `username`、`user`、`login`、`email`、`url`、`website` 和 `notes`、`note` 字段。备注支持缩进续行。编辑时会保留未知字段和其他自由文本。表单不支持 YAML 文档或二进制条目。

## 从源码构建

安装支持 Swift 6 的完整 Xcode，在项目根目录执行以下命令。

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
make app
open .build/app/StrongPassword.app
```

- `make install` 将应用安装到 `~/Applications`。重新构建后，macOS 可能再次请求钥匙串访问权限。
- `make uninstall` 移除本机安装的应用，保留两种存储中的数据。
- `make package` 在 `.build/dist/` 下生成通用 ZIP 和 `SHA256SUMS`。

### 测试与预览

`swift test` 默认运行离线测试。按需选择以下命令，分别生成模拟账户截图、运行隔离存储测试或访问公开网站测试图标获取。

```sh
STRONGPASSWORD_PREVIEWS=1 swift test --filter renderWorkspacePreviews
STRONGPASSWORD_TEST_KEYCHAIN=1 swift test
STRONGPASSWORD_TEST_GOPASS=1 swift test
STRONGPASSWORD_TEST_WEBSITE_ICONS=1 swift test --filter fetchPublicWebsiteIcon
```

浅色和深色预览图保存在 `.build/previews/`。反馈问题时请使用模拟数据，避免上传真实账户截图、条目路径、私密网址、密钥或未经检查的终端日志。

### 自动发布

向 `main` 推送代码或提交合并请求时，[GitHub Actions](.github/workflows/release.yml) 会运行离线测试、打包并验证应用。维护者推送形如 `v1.2.3` 的标签后，工作流会将标签版本写入应用，校验成功后创建 GitHub Release 并附上 ZIP 和校验文件。只有发布任务拥有仓库内容写入权限。

## 许可证

自 v1.0.0 起，源代码与应用程序均采用 [MIT 许可证](LICENSE)。
