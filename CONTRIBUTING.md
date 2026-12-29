# Contributing to Kitbag

Thanks for helping. Bug reports, fixes and new ideas are all welcome.

## Reporting bugs and asking for features

Open an issue. For a bug, include:

- your macOS version, and whether your Mac is Apple Silicon or Intel
- the Kitbag version, or the commit if you built it yourself
- what you did, what you expected, and what happened instead
- for window switcher problems, the apps involved and a debug log. Turn logging on with `defaults write dev.local.kitbag debugSwitcher -bool true`, open the switcher once, then attach `~/Library/Logs/Kitbag/switcher.log`. Check it first and remove any window titles you don't want to share.

Security problems go through private reporting instead. See [SECURITY.md](SECURITY.md).

For a big change or a new module, open an issue first so we can agree on the approach before you put time into it.

## Building

You need macOS 14 or later and the Xcode command line tools (`xcode-select --install`), or Xcode.

```sh
swift build                      # quick compile check
scripts/build-app.sh --install   # build Kitbag.app, install it to /Applications and launch it
scripts/build-app.sh --universal # check that the Apple Silicon + Intel build still works
```

macOS ties the Accessibility and Screen Recording permissions to the app's signature. With ad-hoc signing you have to grant them again after every rebuild. To avoid that, create a self-signed **Kitbag Dev** certificate as described in the [README](README.md#keep-permissions-across-rebuilds-optional).

## Project layout

```
Sources/Kitbag/
  App/        entry point (main.swift) and the menu bar (AppDelegate)
  Core/       shortcuts, settings, permissions, floating panels, toasts
  Modules/    one folder per feature: WindowSwitcher, Clipboard, Screenshot, PowerTimer
  Settings/   settings window
```

A new feature normally gets its own folder under `Modules/`. If it needs a global shortcut, add a case to `HotKeyAction` in `Core/AppSettings.swift`. It then shows up in Settings automatically.

## Rules for changes

These keep Kitbag trustworthy. A pull request that breaks one won't be merged.

- **No network access.** Kitbag makes no network requests and has no telemetry, analytics, crash reporting or update checks. The README promises this.
- **No new dependencies** without discussing it in an issue first. Kitbag uses only Apple frameworks right now.
- **Respect secrets on the clipboard.** Never store items that password managers mark as concealed or transient (see `ClipboardStore.ignoredTypes`).
- **Ask for permissions only when a feature needs them**, and explain why in the UI.
- **Don't break existing users.** If you rename a stored setting or move a data file, migrate the old one (see `Core/LegacyMigration.swift`).

## Code style

- Swift 5.9+, SwiftUI for views, AppKit where SwiftUI can't do the job (panels, the status item, event taps).
- UI code is `@MainActor`.
- Keep lines at about 120 characters or less.
- Write comments that explain *why*, especially around macOS quirks and private APIs.
- Don't add new compiler warnings.

## Pull requests

1. Fork the repo and create a branch, e.g. `fix/switcher-fullscreen` or `feat/color-picker`.
2. Keep each pull request to one change. Small pull requests get reviewed faster.
3. Before opening it:
   - `swift build` passes with no new warnings
   - `scripts/build-app.sh --universal` still works
   - you've tried the change in the real app, with the permissions it needs
4. In the description, say what changed and how you tested it. For anything visual, add a screenshot or a short recording.

Write commit messages that start with the area and say what changed, e.g. `Window switcher: restore minimized windows on switch`.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
