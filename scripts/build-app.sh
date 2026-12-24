#!/bin/bash
# Build Toolbox.app into ./build. Usage: scripts/build-app.sh [--install]
#   --install  copy to /Applications and relaunch
# Set SIGN_IDENTITY to a stable code-signing identity (e.g. a self-signed "Toolbox Dev" cert)
# so macOS keeps Accessibility/Screen Recording grants across rebuilds. Default is ad-hoc ("-"),
# which makes macOS treat every rebuild as a new app and forget the permissions.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Toolbox"

APP=build/Toolbox.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Toolbox"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    security find-certificate -c "Toolbox Dev" >/dev/null 2>&1 && SIGN_IDENTITY="Toolbox Dev" || SIGN_IDENTITY="-"
fi
if ! codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP" 2>/dev/null; then
    echo "WARNING: signing with '$SIGN_IDENTITY' failed; using ad-hoc (permissions will reset each rebuild)."
    echo "  Fix once: security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k '<login password>' ~/Library/Keychains/login.keychain-db"
    SIGN_IDENTITY="-"
    codesign --force --options runtime --sign - "$APP"
fi
echo "Signed with: $SIGN_IDENTITY"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x Toolbox 2>/dev/null || true
    rm -rf /Applications/Toolbox.app
    cp -R "$APP" /Applications/
    open /Applications/Toolbox.app
    echo "Installed to /Applications and launched"
fi
