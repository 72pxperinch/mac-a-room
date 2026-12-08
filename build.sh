#!/bin/bash
# Builds mac-a-room.app: a universal (Apple silicon + Intel), ad-hoc signed app
# for macOS 13 Ventura and later. Needs only Xcode or the Command Line Tools.
#
#   ./build.sh             -> dist/mac-a-room.app
#   ./build.sh snapshots   -> build/snap/mac-a-room.app (development build that renders screenshots)
#   ./build.sh test        -> builds and runs the engine tests
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="mac-a-room"
MODULE_NAME="MacARoom"   # Swift needs a name without hyphens
BUNDLE_ID="app.mac-a-room"
VERSION="1.0.0"
BUILD="1"
MIN_MACOS="13.0"

MODE="${1:-release}"
SDK="$(xcrun --show-sdk-path --sdk macosx)"
SOURCES=(Sources/Core/*.swift Sources/App/*.swift)

make_icon() {
    if [[ ! -f Resources/AppIcon.icns ]]; then
        echo "› Drawing the app icon"
        mkdir -p build
        xcrun swiftc -O Tools/make_icon.swift -o build/make_icon
        rm -rf build/AppIcon.iconset
        build/make_icon build/AppIcon.iconset
        iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
    fi
}

# Creates the .app folder structure around an executable.
bundle() {
    local binary="$1" app="$2" extra_plist="${3:-}"
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$binary" "$app/Contents/MacOS/$APP_NAME"
    cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
    sed -e "s/__APP_NAME__/$APP_NAME/g" \
        -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" \
        -e "s/__VERSION__/$VERSION/g" \
        -e "s/__BUILD__/$BUILD/g" \
        -e "s/__MIN_MACOS__/$MIN_MACOS/g" \
        Resources/Info.plist > "$app/Contents/Info.plist"
    if [[ -n "$extra_plist" ]]; then
        /usr/libexec/PlistBuddy -c "$extra_plist" "$app/Contents/Info.plist"
    fi
    printf 'APPL????' > "$app/Contents/PkgInfo"
    plutil -lint -s "$app/Contents/Info.plist"
    xattr -cr "$app"
    # Ad-hoc signature: no Apple account or certificate involved.
    codesign --force --deep --sign - --timestamp=none "$app"
    codesign --verify --strict "$app"
}

case "$MODE" in
release)
    make_icon
    mkdir -p build/release
    for ARCH in arm64 x86_64; do
        echo "› Compiling for $ARCH"
        xcrun swiftc -O -whole-module-optimization -swift-version 5 -parse-as-library \
            -target "$ARCH-apple-macos$MIN_MACOS" -sdk "$SDK" -module-name "$MODULE_NAME" \
            "${SOURCES[@]}" -o "build/release/$APP_NAME-$ARCH"
    done
    lipo -create "build/release/$APP_NAME-arm64" "build/release/$APP_NAME-x86_64" -output "build/release/$APP_NAME"
    mkdir -p dist
    bundle "build/release/$APP_NAME" "dist/$APP_NAME.app"
    echo "› Built dist/$APP_NAME.app"
    lipo -info "dist/$APP_NAME.app/Contents/MacOS/$APP_NAME"
    ;;
snapshots)
    make_icon
    mkdir -p build/snap
    ARCH="${SNAP_ARCH:-$(uname -m)}"
    # Same optimisation settings as the release build, so the self-test checks what ships.
    xcrun swiftc -O -whole-module-optimization -swift-version 5 -parse-as-library -D SNAPSHOTS \
        -target "$ARCH-apple-macos$MIN_MACOS" -sdk "$SDK" -module-name "$MODULE_NAME" \
        "${SOURCES[@]}" -o "build/snap/$APP_NAME-bin"
    bundle "build/snap/$APP_NAME-bin" "build/snap/$APP_NAME.app" "Add :LSUIElement bool true"
    echo "› Built build/snap/$APP_NAME.app"
    ;;
test)
    mkdir -p build
    xcrun swiftc -O -swift-version 5 Sources/Core/*.swift Tests/main.swift -o build/mac-a-room-tests
    FIXTURES="${2:-build/test-fixtures}"
    mkdir -p "$FIXTURES"
    # The scanner reports real absolute paths, so the tests need one too.
    build/mac-a-room-tests "$(cd "$FIXTURES" && pwd -P)"
    ;;
*)
    echo "usage: ./build.sh [release|snapshots|test]" >&2
    exit 1
    ;;
esac
