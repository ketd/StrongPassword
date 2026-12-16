# StrongPassword

适用于 macOS 的原生账户管理器与密码生成器，采用 SwiftUI 开发，界面为简体中文。
你可以在三栏视图中浏览 gopass 目录、搜索条目、复制路径或按需读取密码，也可以切换到本机钥匙串。

项目采用 [MIT 许可证](LICENSE)，适用于从 v1.0.0 起的源代码与应用程序。

## 下载安装

在仓库的 **Releases** 页面下载最新版的 `StrongPassword-版本号-macOS-universal.zip` 和 `SHA256SUMS`。一个安装包同时支持 Apple 芯片和 Intel，系统要求为 macOS 13 或更高版本。

在下载目录运行 `shasum -a 256 -c SHA256SUMS`，确认文件名后显示 `OK`。解压并将 `StrongPassword.app` 拖入「应用程序」。发布包采用临时签名（ad hoc），未经 Apple 公证，macOS 可能会阻止首次启动。也可以使用 Xcode 从源码构建。

## 开始使用

- **账户管理**（⌘2）默认使用已配置的 [gopass](https://github.com/gopasspw/gopass)。⌘F 搜索，⌘N 新建，⇧⌘C 复制完整路径，⌥⌘C 复制密码。切换到钥匙串时不会自动迁移数据。
- **密码生成**（⌘1）可独立使用。设置长度、数量和字符类别，按 ⌘R 重新生成。保存到 gopass 时，名称可以包含目录，例如 `demo/mail`。
- **网站图标**会通过 HTTPS 访问网站首页和图标，网站可看到请求和 IP 地址。本机缓存包含缩略图和哈希值，不含明文网址。旧条目可以点「获取网站图标」单独读取。
- **同步**沿用你配置的 gopass 远端。每次本地写入或删除后，应用会尝试同步。请先确认密码库的远端配置。删除条目不会清除 Git 历史。

## 从源码构建

需要支持 Swift 6 的完整 Xcode。在项目根目录执行以下命令。

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
make app
open .build/app/StrongPassword.app
```

`make install` 将本机版本安装到 `~/Applications`。`make package` 在 `.build/dist/` 中生成通用 ZIP 和 SHA-256 校验文件。

## 自动发布

向 `main` 提交代码或发起合并请求时，GitHub Actions 会运行离线测试、打包并验证应用。维护者推送形如 `v1.2.3` 的标签后，工作流会把标签中的版本写入发布包，并在校验通过后创建 GitHub Release。构建使用 GitHub 托管的环境。只有发布任务拥有仓库内容写入权限。

请使用虚构账户复现问题。提交代码或反馈时，请移除真实的条目路径、网址、密钥、个人截图和终端日志。

## English guide

StrongPassword is a native SwiftUI account manager and password generator for macOS 13 or later. The interface is in Simplified Chinese. The universal ZIP in **Releases** supports Apple silicon and Intel Macs. It is ad hoc signed and has not been notarized by Apple. The [MIT License](LICENSE) applies to the source and app starting with v1.0.0.

It uses Apple's Security framework as the random source, avoids modulo bias,
and guarantees each enabled character class appears at least once by default.

StrongPassword opens in Accounts. Choose a folder, select an entry in
the middle column, then use the details on the right. Drag either divider
to give a pane more room. Press **⌘1** for the generator or **⌘2** to
return to accounts. In the generator,
the strength estimate reflects the current settings and accounts for required
character classes. Press **⌘R** to replace the results. Digits appear in blue
and symbols in copper. Long passwords wrap on screen without adding line breaks
to the copied text. In accounts, **⌘F** focuses search, **⌘N** creates an
account, and **⌘R** refreshes the list.

Accounts uses your existing **gopass** store by default. The storage picker
also provides access to accounts previously saved in the local macOS Keychain.
Nothing is automatically migrated or deleted when switching backends.

### Website icons

Enter a domain or URL in **网站** and press Tab to preview its icon, or save
immediately. Icon loading runs in the background. The list and details
show a key if the field is empty, the site is offline or no suitable icon
is available.

For an existing gopass entry, click **获取网站图标** to read the website
without showing or copying the password. This may prompt you to unlock
the selected entry. The app also learns the site when you reveal or copy
the password, edit the account, or save it. Browsing and copying paths
never decrypt entries. Keychain entries already include the website.

While fetching, the list and inspector show a progress indicator. If the
site doesn't respond, **重试获取图标** retries immediately. A failed
automatic lookup is cached for five minutes to avoid repeated background
requests. Retrying or saving bypasses that delay.

Requests go directly to the site over HTTPS. They start at the home page,
without the entered path, query or fragment, and use same-site icon links
or conventional icon paths. The site can see the request and your IP.
The app sends no account credentials or cookies to fetch icons. IP addresses,
local hostnames, nonstandard ports and third-party icon hosts are skipped.

The local cache at `~/Library/Caches/local.strong-password.app/WebsiteIcons`
stores a thumbnail, a site hash and a timestamp under a hashed entry ID.
No plaintext URL or entry name is stored in that cache. A recognizable
image can still identify a site. Icons stay on this Mac and can be
rediscovered if macOS removes the cache.

### Setting up gopass

Install and configure gopass first. The app searches `/opt/homebrew/bin`,
`/usr/local/bin`, and its inherited PATH. It reuses gopass's existing configuration,
encryption recipients and Git remotes. GPG agent must be able to unlock your key;
if your setup uses terminal-only pinentry, unlock from a terminal first or configure
a graphical pinentry. For Homebrew on Apple Silicon, install `pinentry-mac`, add
`pinentry-program /opt/homebrew/bin/pinentry-mac` to `~/.gnupg/gpg-agent.conf`
(preserving any existing settings), then run `gpgconf --reload gpg-agent`.
On Intel Macs, use the actual Homebrew prefix instead of `/opt/homebrew`.
The next reveal/copy/edit operation opens the GPG passphrase dialog. Enter your
private-key passphrase there, not in the app's account password field. The app
does not receive or store that passphrase. Cancelling the dialog cancels the read.
Custom environment-only configuration must also be available
to the launched app.

Unlock prompts and passphrase caching depend on your GPG agent and pinentry
configuration. Directory listing does not decrypt secrets.

### Managing accounts

- Browse or search entry paths without decrypting passwords. Press Return in
  search to move to the results, then use the arrow keys to select an entry.
  Click **复制路径** or press **⇧⌘C** for the full gopass path. The same
  action is available in the entry's context menu. **复制密码** (**⌥⌘C**)
  reads the selected password on demand. The More menu contains Delete.
- Use the collapsible directory sidebar to scope the list to a folder and its
  descendants. Root entries have their own filter. Breadcrumbs navigate to parent
  folders; search spans all folders and preserves each result's parent path.
  New entry paths start empty, regardless of the selected folder.
- Reveal or copy a password, or edit an entry, to decrypt it on demand.
- Save generated passwords using the person-plus button. The name is a gopass
  path such as `websites/example`; usernames and websites are optional.
- The account editor also has a Generate button for a 24-character password
  with uppercase/lowercase letters, digits and symbols, excluding ambiguous
  characters. Optional multiline notes are saved with the account in either store.
  For gopass, notes appear after revealing or opening the entry for editing.
- The gopass password field starts on one line. Press Shift-Return or paste
  multiple lines to expand it, even while the password is hidden. Existing
  multiline passwords open expanded. In the expanded editor, Return inserts
  another line break. Click the eye to reveal, and Save to finish. Removing
  all line breaks restores the compact field. The app preserves
  whitespace, blank lines and trailing line breaks when saving and copying.
  Entry paths/names, websites, usernames and Keychain passwords remain single-line.
- [gopass treats the first line as the password](https://github.com/gopasspw/gopass/blob/master/docs/secrets.md).
  Single-line passwords keep the standard format. For multiline passwords the
  app puts the Base64-encoded UTF-8 value on the first line and adds the field
  `strongpassword-format: multiline-base64-v1`. This keeps the entire password
  out of the entry's metadata. Encryption is still handled by gopass.
  For these entries, `gopass show -o` and other clients return the encoded
  value. Use the app's Copy button for the original text, or pipe the CLI
  output through `base64 -D` on macOS. When replacing the password with a
  single line outside the app, remove the format field too.
- For unmarked entries the app continues to use only the first line as the
  password. `username`, `user`, `login`, `email`, `url` and
  `website` fields are recognized. Unknown fields and notes are retained on edits.
  YAML documents and binary secrets are not supported by the form editor.
- The notes editor recognizes `notes:` and `note:` fields with indented
  continuation lines. Other free-form text is retained as-is when saving.
- Existing paths cannot be renamed in the form. Duplicate new paths are rejected;
  edits check whether the decrypted content changed since opening. This detects
  stale edits but is not a cross-process atomic lock; avoid concurrent writes to
  the same entry from the terminal and app.
- After each successful local save/edit/delete, the app runs `gopass sync`
  against your existing remotes and refreshes the entry list. If sync fails,
  local changes are retained and a retry action is shown. The toolbar also
  allows manual sync. The app disables gopass's implicit push/sync **only for
  its subprocesses**, so it can report local-save and remote-sync outcomes
  separately; no GitHub credentials or remotes are changed.
- Deleting a gopass entry does not erase its earlier Git history.

Secrets are passed over process stdin/stdout in memory, never command-line
arguments or plaintext temporary files. The app does not log gopass output or
stderr, because diagnostics may include secret material; only predefined error
categories are shown. Operations run off the
UI thread and report errors/timeouts. Existing gopass hooks still apply.

For local builds, macOS may request Keychain access again after the ad-hoc signed
app is rebuilt. Removing the app leaves both stores intact.

### Testing

Run `swift test` for validation, field-preservation and storage-failure tests.
To render light and dark previews using mock accounts, run
`STRONGPASSWORD_PREVIEWS=1 swift test --filter renderWorkspacePreviews`.
The images are written to `.build/previews/`.
Integration tests use isolated temporary stores/records and clean up afterwards:

```sh
STRONGPASSWORD_TEST_KEYCHAIN=1 swift test
STRONGPASSWORD_TEST_GOPASS=1 swift test
# Optional network check using the public homepage at www.apple.com
STRONGPASSWORD_TEST_WEBSITE_ICONS=1 swift test --filter fetchPublicWebsiteIcon
```

If Command Line Tools cannot find the Testing module, select the installed Xcode
for that command: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`.

### Building and installing

Use Xcode with Swift 6. Run `make app` to build `.build/app/StrongPassword.app`
or `make install` to install it in `~/Applications`. Use `make uninstall` to
remove the installed app. Run `make package` to create a universal ZIP and
`SHA256SUMS` in `.build/dist/`.
