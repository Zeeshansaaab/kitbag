#!/bin/bash
# Build Kitbag.app into ./build. Usage: scripts/build-app.sh [--universal] [--install]
#   --universal  build one binary for both Apple Silicon (arm64) and Intel (x86_64)
#   --install    copy to /Applications and relaunch
# Environment:
#   VERSION        version to stamp into Info.plist (e.g. 1.2.0); default is the one in Resources/Info.plist
#   SIGN_IDENTITY  code-signing identity. Default: a self-signed "Kitbag Dev" cert if one exists, else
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

APP=build/Kitbag.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ "$UNIVERSAL" == 1 ]]; then
    # Build each architecture separately and merge with lipo. This works with just the command line tools.
    BINS=()
    for arch in arm64 x86_64; do
        triple="$arch-apple-macosx14.0"
        swift build -c release --triple "$triple"
        BINS+=("$(swift build -c release --triple "$triple" --show-bin-path)/Kitbag")
    done
    lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/Kitbag"
else
    swift build -c release
    cp "$(swift build -c release --show-bin-path)/Kitbag" "$APP/Contents/MacOS/Kitbag"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" # regenerate with: swift scripts/make-icon.swift
if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="-"
    for cert in "Kitbag Dev" "Toolbox Dev"; do # "Toolbox Dev" is the cert name from before the rename
        if security find-certificate -c "$cert" >/dev/null 2>&1; then SIGN_IDENTITY="$cert"; break; fi
    done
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
echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/Kitbag")"
echo "Built $APP"

if [[ "$INSTALL" == 1 ]]; then
    pkill -x Kitbag 2>/dev/null || true
    rm -rf /Applications/Kitbag.app
    cp -R "$APP" /Applications/
    open /Applications/Kitbag.app
    echo "Installed to /Applications and launched"
fi
