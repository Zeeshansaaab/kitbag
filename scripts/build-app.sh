#!/bin/bash
# Build Toolbox.app into ./build. Usage: scripts/build-app.sh [--universal] [--install]
#   --universal  build one binary for both Apple Silicon (arm64) and Intel (x86_64)
#   --install    copy to /Applications and relaunch
# Environment:
#   VERSION        version to stamp into Info.plist (e.g. 1.2.0); default is the one in Resources/Info.plist
#   SIGN_IDENTITY  code-signing identity. Default: a self-signed "Toolbox Dev" cert if one exists, else
#                  ad hoc ("-"). Use a stable identity so macOS keeps Accessibility/Screen Recording grants
#                  across rebuilds; ad hoc makes macOS treat every rebuild as a new app.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=0
INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --universal) UNIVERSAL=1 ;;
        --install) INSTALL=1 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

APP=build/Toolbox.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ "$UNIVERSAL" == 1 ]]; then
    # Build each architecture separately and merge with lipo. This works with just the command line tools.
    BINS=()
    for arch in arm64 x86_64; do
        triple="$arch-apple-macosx14.0"
        swift build -c release --triple "$triple"
        BINS+=("$(swift build -c release --triple "$triple" --show-bin-path)/Toolbox")
    done
    lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/Toolbox"
else
    swift build -c release
    cp "$(swift build -c release --show-bin-path)/Toolbox" "$APP/Contents/MacOS/Toolbox"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    security find-certificate -c "Toolbox Dev" >/dev/null 2>&1 && SIGN_IDENTITY="Toolbox Dev" || SIGN_IDENTITY="-"
fi
SIGN_ARGS=(--force --options runtime)
[[ "$SIGN_IDENTITY" == Developer\ ID* ]] && SIGN_ARGS+=(--timestamp) # notarization needs a secure timestamp
if ! codesign "${SIGN_ARGS[@]}" --sign "$SIGN_IDENTITY" "$APP" 2>/dev/null; then
    echo "WARNING: signing with '$SIGN_IDENTITY' failed; using ad-hoc (permissions will reset each rebuild)."
    echo "  Fix once: security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k '<login password>' ~/Library/Keychains/login.keychain-db"
    SIGN_IDENTITY="-"
    codesign --force --options runtime --sign - "$APP"
fi
echo "Signed with: $SIGN_IDENTITY"
echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/Toolbox")"
echo "Built $APP"

if [[ "$INSTALL" == 1 ]]; then
    pkill -x Toolbox 2>/dev/null || true
    rm -rf /Applications/Toolbox.app
    cp -R "$APP" /Applications/
    open /Applications/Toolbox.app
    echo "Installed to /Applications and launched"
fi
