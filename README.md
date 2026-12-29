# Toolbox

A small macOS menu bar app that puts several everyday utilities in one place: a window switcher, clipboard history, screenshots with annotation, screen recording, OCR and a power timer. Everything runs locally. Toolbox makes no network requests and collects no telemetry.

Requires macOS 14 (Sonoma) or later. Works on Apple Silicon and Intel Macs.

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

## Build and install

You need the Xcode command line tools (`xcode-select --install`), or Xcode.

```sh
git clone <this repo> Toolbox
cd Toolbox
scripts/build-app.sh            # builds build/Toolbox.app
scripts/build-app.sh --install  # also copies it to /Applications and launches it
```

Toolbox shows up as an icon in the menu bar. It has no Dock icon.

### Keep permissions across rebuilds (optional)

By default the app is signed ad hoc. macOS treats every ad-hoc build as a new app, so it forgets the permissions after each rebuild. To avoid this, create a self-signed code-signing certificate named **Toolbox Dev** once:

1. Open **Keychain Access** → **Certificate Assistant** → **Create a Certificate…**
2. Name: `Toolbox Dev`, Identity Type: *Self-Signed Root*, Certificate Type: *Code Signing*.

`build-app.sh` finds the certificate and uses it automatically. You can also choose another identity with `SIGN_IDENTITY="…" scripts/build-app.sh`.

## Permissions

Toolbox asks for these the first time a feature needs them. You can also open them from the **Permissions** menu in the menu bar.

| Permission | Needed for |
|---|---|
| Accessibility | Global shortcuts, the window switcher and pasting from clipboard history |
| Screen Recording | Window thumbnails, screenshots, recording and OCR |
| Automation (System Events) | Only for the power timer's shut down and restart |

After you grant Screen Recording, quit and relaunch Toolbox.

## Privacy

- Clipboard history is stored as **plain text** in `~/Library/Application Support/Toolbox/clipboard.json`. Delete this file to clear it.
- Items that password managers mark as secret (the [nspasteboard.org](http://nspasteboard.org) concealed and transient types) are never saved.
- Toolbox only keeps text in clipboard history. It doesn't keep images or files.

## Project layout

```
Sources/Toolbox/
  App/        app entry point and menu bar
  Core/       shortcuts, settings, permissions, shared UI
  Modules/    WindowSwitcher, Clipboard, Screenshot, PowerTimer
  Settings/   settings window
Resources/Info.plist
scripts/build-app.sh
```

## License

[MIT](LICENSE) © 2026 Zeeshan Ali
