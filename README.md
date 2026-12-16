# StrongPassword

**English** · [简体中文](README.zh-CN.md)

A native macOS app for browsing [gopass](https://github.com/gopasspw/gopass) entries, managing local Keychain accounts, and generating passwords. Search folders and copy entry paths without unlocking a password. The generator also works on its own.

[Download for macOS](https://github.com/ketd/StrongPassword/releases/latest) · [Build from source](#build-from-source) · [MIT license](LICENSE)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/accounts-dark.png"><img src="docs/screenshots/accounts-light.png" alt="Three-pane account browser with the Demo entry selected and its password hidden" width="100%"></picture>

| Password generator | Multiline password editor |
| :---: | :---: |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/generator-dark.png"><img src="docs/screenshots/generator-light.png" alt="Five sample passwords with digits and symbols highlighted" width="100%"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/editor-multiline-dark.png"><img src="docs/screenshots/editor-multiline-light.png" alt="An example account with a masked three-line password and notes" width="100%"></picture> |

*The app interface is in Simplified Chinese. Screenshots use fictional accounts. Never reuse the example passwords.*

## Installation

The universal build runs on **macOS 13 or later** on both Apple silicon and Intel Macs.

1. Download the universal ZIP and `SHA256SUMS` from the [latest release](https://github.com/ketd/StrongPassword/releases/latest). Keep them in the same directory.
2. In that directory, run `shasum -a 256 -c SHA256SUMS` in Terminal. Check that the ZIP is marked `OK`.
3. Unzip the archive and drag `StrongPassword.app` into Applications.

The app is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. You can also [build it locally](#build-from-source).

## Getting started

StrongPassword opens in Accounts and uses your existing gopass store by default. The storage picker also provides access to accounts saved by StrongPassword in the local macOS Keychain. Switching stores leaves both sets of entries intact.

| Shortcut | Action |
| --- | --- |
| ⌘1 / ⌘2 | Switch to the generator or accounts |
| ⌘F | Search all folders |
| ⌘N | Add an account |
| ⇧⌘C | Copy the full gopass entry path |
| ⌥⌘C | Read and copy the selected password |
| ⌘R | Refresh accounts or generate a new batch |

### Manage accounts

Select a folder on the left to include its subfolders. Pick an entry in the middle to see details on the right. Drag the dividers to resize the panes. Search results include parent paths. Press Return to focus the results, then use the arrow keys to navigate.

Browsing, searching and copying paths leave gopass entries encrypted. Revealing or copying a password and editing an account decrypt the selected entry on demand. Delete is in the More menu.

Give a new entry a full path such as `demo/mail`. The username, website and notes are optional. Both stores support multiline notes. The editor's Generate button creates a 24-character password with uppercase and lowercase letters, digits and symbols, excluding ambiguous characters.

### Generate passwords

Choose a length, count and character classes. StrongPassword uses Apple's Security framework for randomness, avoids modulo bias and includes each enabled class at least once by default. The strength estimate follows the current settings. Digits appear in blue and symbols in copper. Long passwords wrap on screen without adding line breaks when copied. Use the person-plus button to save a result as an account.

## Website icons and privacy

Enter a domain or URL in the website field and press Tab to preview the icon, or save the entry directly. For an existing gopass entry, use the icon action in the inspector to read its website without displaying or copying the password. This can prompt you to unlock that entry. Revealing, copying or editing the password also makes the website available to the icon loader.

- The app contacts the site's home page and same-site icons directly over HTTPS. Requests omit the path, query and fragment of the entered URL. They carry no account credentials or cookies. The site can see the request and your IP address.
- IP addresses, local hostnames, nonstandard ports and third-party icon hosts are skipped. A key appears when no icon is available. After a failed request, automatic lookups pause for five minutes. Retry or save again to bypass the delay.
- The cache in `~/Library/Caches/local.strong-password.app/WebsiteIcons` stores a thumbnail, a site hash and a timestamp under a hashed entry ID. It contains no plaintext URL or entry name. A recognizable icon can still identify a site. The app can fetch icons again if macOS clears the cache.

## Using gopass

### Setup and unlocking

Install and configure gopass first. StrongPassword checks `/opt/homebrew/bin`, `/usr/local/bin` and the app's inherited `PATH`. It uses your existing encryption recipients and Git remotes.

If GPG uses a terminal-only pinentry, unlock from the terminal first or configure a graphical pinentry such as `pinentry-mac`. Enter the private-key passphrase in the GPG dialog. StrongPassword never receives that passphrase. Cancelling the dialog stops the read. Unlock prompts and caching follow your GPG agent and pinentry settings.

### Edits and sync

**Check the remotes configured for your password store before making changes.** After a successful local save or deletion, the app runs `gopass sync` and refreshes the list. If sync fails, the local changes remain available. Retry or sync manually from the toolbar. Deleting an entry leaves its earlier Git history intact.

New paths must be unique. The editor checks for changes since opening an entry and keeps its path fixed. Avoid concurrent writes to the same entry from the app and the terminal. Passwords pass through process input and output in memory. StrongPassword keeps them out of command-line arguments and plaintext temporary files, and does not log gopass output or errors. Existing gopass hooks still apply.

### Multiline passwords and other clients

Press Shift-Return in the gopass password field or paste multiple lines to expand the editor. Saving and copying preserve spaces, blank lines and trailing line breaks. Keychain passwords, paths, usernames and websites are single-line.

[gopass treats the first line as the password](https://github.com/gopasspw/gopass/blob/master/docs/secrets.md). Single-line entries use the standard format. For multiline passwords, StrongPassword stores the Base64-encoded UTF-8 value on the first line and adds `strongpassword-format: multiline-base64-v1`. gopass handles encryption.

For these entries, `gopass show -o` and other clients return the encoded value. Copy the original text in the app or pipe the CLI output through `base64 -D` on macOS. Remove the format field if you replace the password with a single line outside the app.

The editor recognizes `username`, `user`, `login`, `email`, `url`, `website`, `notes` and `note`. Notes support indented continuation lines. Unknown fields and free-form text are retained on edits. The form does not support YAML documents or binary entries.

## Build from source

Install Xcode with Swift 6 support, then run these commands from the project root.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
make app
open .build/app/StrongPassword.app
```

- `make install` installs the app in `~/Applications`. macOS may request Keychain access again after a rebuild.
- `make uninstall` removes the installed app and leaves both stores intact.
- `make package` creates a universal ZIP and `SHA256SUMS` in `.build/dist/`.

### Tests and previews

The default tests run offline. Opt in to render sample screens, test isolated stores or check icon loading from a public site.

```sh
STRONGPASSWORD_PREVIEWS=1 swift test --filter renderWorkspacePreviews
STRONGPASSWORD_TEST_KEYCHAIN=1 swift test
STRONGPASSWORD_TEST_GOPASS=1 swift test
STRONGPASSWORD_TEST_WEBSITE_ICONS=1 swift test --filter fetchPublicWebsiteIcon
```

Light and dark previews are written to `.build/previews/`. Use fictional accounts when reporting issues. Keep real account screenshots, entry paths, private URLs, keys and unreviewed logs out of public reports.

### Releases

On pushes and pull requests to `main`, [GitHub Actions](.github/workflows/release.yml) runs the offline tests, packages the app and verifies the archive. Pushing a tag such as `v1.2.3` sets the version in the app bundle and publishes a GitHub release with the verified ZIP and checksum file. Only the release job has permission to write repository contents.

## License

The [MIT License](LICENSE) covers the source and app starting with v1.0.0.
