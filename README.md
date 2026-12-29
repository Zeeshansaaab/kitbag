<p align="center"><img src="docs/icon.png" width="128" height="128" alt="Kitbag icon: a leather tool bag holding a screwdriver and a pencil"></p>

# Kitbag

A small macOS menu bar app that puts several everyday utilities in one place: a window switcher, clipboard history, screenshots with annotation, screen recording, OCR and a power timer. Everything runs locally. Kitbag makes no network requests and collects no telemetry.

Requires macOS 14 (Sonoma) or later. Works on Apple Silicon and Intel Macs.

## Screenshots

| Window switcher | Clipboard history |
|---|---|
| ![Window switcher showing window thumbnails](docs/screenshots/window-switcher.png) | ![Clipboard history panel](docs/screenshots/clipboard.png) |
| **Screenshot annotation** | **Menu bar** |
| ![Annotating a screenshot with arrows and text](docs/screenshots/annotate.png) | ![Kitbag menu bar menu](docs/screenshots/menu.png) |

## Features

| Feature | Default shortcut | What it does |
|---|---|---|
| Window switcher | `⌥ Tab` (`⌥ ⇧ Tab` goes backwards) | Shows thumbnails of every open window, including minimized and hidden ones. Release `⌥` to switch. Click a card to pick it with the mouse. |
| Clipboard history | `⌘ ⇧ V` | Searchable history of up to 300 copied text items. Pin the ones you want to keep. |
| Screenshot area | `⌘ ⇧ 2` | Select an area, then annotate it: rectangle, circle, arrow, line, pen, marker, text, numbered markers and pixelate (to hide private info). |
| Screenshot full screen | `⌘ ⇧ 1` | The same as above, for the whole screen. |
| Copy text from screen (OCR) | `⌃ ⌥ ⌘ O` | Select an area, and the text in it is copied to the clipboard. |
| Record area | `⌘ ⇧ 8` | Records a screen area. Press again to stop. |
| Pin last capture | `⌘ ⇧ 9` | Floats the last screenshot on top of other windows. |
| Power timer | menu bar | Sleep, shut down or restart the Mac after a delay. |

You can change or turn off every shortcut in **Settings**. You can also set the screenshot save folder (Desktop by default), choose whether captures are copied to the clipboard, and turn on launch at login.

> Some default shortcuts (`⌘ ⇧ 1`, `⌘ ⇧ 2`, `⌘ ⇧ 8`, `⌘ ⇧ 9`) may clash with shortcuts in other apps. Change them in Settings if they do.

## Download

Get the latest `Kitbag-<version>-macOS-universal.zip` from the **Releases** page. It's one universal app that runs natively on both Apple Silicon (M-series) and Intel Macs.

1. Unzip it.
2. **Drag Kitbag.app into Applications before you open it.** If you open it straight from Downloads, macOS runs a temporary copy that can't be given Screen Recording or Accessibility permission. Kitbag will offer to move itself if this happens.
3. Open it from Applications.

Kitbag is macOS only. It's built on macOS frameworks (AppKit, ScreenCaptureKit, Accessibility), so there are no Windows or Linux versions.

### Opening the app the first time

Release builds are not notarized by Apple unless the maintainer has set up a Developer ID certificate, so macOS blocks the first launch ("Apple could not verify…" or "…is damaged"). To open it anyway, do one of these:

- Try to open it once, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
- Or run this once in Terminal:

  ```sh
  xattr -dr com.apple.quarantine /Applications/Kitbag.app
  ```

## Build and install from source

You need the Xcode command line tools (`xcode-select --install`), or Xcode.

```sh
git clone https://github.com/Zeeshansaaab/kitbag Kitbag
cd Kitbag
scripts/build-app.sh              # builds build/Kitbag.app for this Mac's architecture
scripts/build-app.sh --install    # also copies it to /Applications and launches it
scripts/build-app.sh --universal  # one app for both Apple Silicon and Intel
```

Kitbag shows up as an icon in the menu bar. It has no Dock icon.

### Keep permissions across rebuilds (optional)

By default the app is signed ad hoc. macOS treats every ad-hoc build as a new app, so it forgets the permissions after each rebuild. To avoid this, create a self-signed code-signing certificate named **Kitbag Dev** once:

1. Open **Keychain Access** → **Certificate Assistant** → **Create a Certificate…**
2. Name: `Kitbag Dev`, Identity Type: *Self-Signed Root*, Certificate Type: *Code Signing*.

`build-app.sh` finds the certificate and uses it automatically. You can also choose another identity with `SIGN_IDENTITY="…" scripts/build-app.sh`.

## Permissions

Kitbag asks for these the first time a feature needs them. You can also open them from the **Permissions** menu in the menu bar.

| Permission | Needed for |
|---|---|
| Accessibility | Global shortcuts, the window switcher and pasting from clipboard history |
| Screen Recording | Window thumbnails, screenshots, recording and OCR |
| Automation (System Events) | Only for the power timer's shut down and restart |

After you grant Screen Recording, quit and relaunch Kitbag.

### Updating

To update, quit Kitbag and replace `/Applications/Kitbag.app` with the new version. Release builds aren't signed with an Apple Developer ID, so macOS may treat each new version as a different app and ask for Screen Recording and Accessibility again. If a feature stops working after an update, open **System Settings → Privacy & Security**, select Kitbag in the list, remove it with **−**, then turn it on again.

### Troubleshooting

**Kitbag isn't listed under Screen & System Audio Recording or Accessibility, or "+" won't add it.**
Kitbag was probably opened from Downloads, so macOS is running a temporary copy. Quit Kitbag, drag Kitbag.app into Applications, and open it from there. If that doesn't help, reset its permissions in Terminal and open it again:

```sh
tccutil reset ScreenCapture dev.local.kitbag
tccutil reset Accessibility dev.local.kitbag
```

**The switcher shows app icons instead of window previews.** Screen Recording isn't on yet, or Kitbag hasn't been relaunched since you turned it on.

## Privacy

- Clipboard history is stored as **plain text** in `~/Library/Application Support/Kitbag/clipboard.json`. Delete this file to clear it.
- Items that password managers mark as secret (the [nspasteboard.org](http://nspasteboard.org) concealed and transient types) are never saved.
- Kitbag only keeps text in clipboard history. It doesn't keep images or files.

## Making a release

Releases are built by GitHub Actions (`.github/workflows/release.yml`). Push a version tag:

```sh
git tag v1.0.0
git push origin v1.0.0
```

The workflow builds the universal app, stamps the version from the tag into it, and publishes a GitHub release with the zip and its SHA-256 checksum. To test a build without releasing, open **Actions → Release → Run workflow**. The zip is then attached to the workflow run.

**Optional, signing and notarization:** with a paid Apple Developer account, add the secrets `MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD` to the repository. The workflow then signs the app with your Developer ID and notarizes it, so it opens with no Gatekeeper warning. The top of the workflow file explains each secret.

## Project layout

```
Sources/Kitbag/
  App/        app entry point and menu bar
  Core/       shortcuts, settings, permissions, shared UI
  Modules/    WindowSwitcher, Clipboard, Screenshot, PowerTimer
  Settings/   settings window
Resources/Info.plist
Resources/AppIcon.icns     generated by scripts/make-icon.swift
scripts/build-app.sh
scripts/make-icon.swift    draws the app icon (also writes docs/icon.png)
.github/workflows/release.yml
```

## Contributing and security

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). To report a security problem, follow [SECURITY.md](SECURITY.md) and don't open a public issue.

## License

[MIT](LICENSE) © 2026 Zeeshan Ali
