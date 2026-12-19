#!/bin/bash
# Builds build/Drift.app: a release arm64 binary, bundled and locally code-signed.
#   Scripts/build.sh                 # ad-hoc signature (no developer account needed)
#   DRIFT_SIGN_IDENTITY="Apple Development: …" Scripts/build.sh   # optional real identity
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUNDLE_ID="local.drift.Drift"
SIGN_IDENTITY="${DRIFT_SIGN_IDENTITY:--}"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/Drift.app"

echo "==> Compiling (release, arm64)"
swift build -c release --arch arm64 --product Drift -Xlinker -dead_strip
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

echo "==> Rendering app icon"
mkdir -p "$BUILD_DIR"
ICNS="$BUILD_DIR/AppIcon.icns"
if [[ ! -f "$BUILD_DIR/Aurora.icns" || ! -f "$ICNS" || "Scripts/make-icon.swift" -nt "$ICNS" ]]; then
    swiftc -O Scripts/make-icon.swift -o "$BUILD_DIR/make-icon"
    "$BUILD_DIR/make-icon" "$ICNS"
    "$BUILD_DIR/make-icon" "$BUILD_DIR/Aurora.icns"
fi

echo "==> Assembling bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Drift" "$APP/Contents/MacOS/Drift"
strip -S -x "$APP/Contents/MacOS/Drift"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp "$BUILD_DIR/Aurora.icns" "$APP/Contents/Resources/Aurora.icns"
cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> Signing ($([[ "$SIGN_IDENTITY" == "-" ]] && echo ad-hoc || echo "$SIGN_IDENTITY"))"
codesign --force --options runtime --timestamp=none \
    --identifier "$BUNDLE_ID" --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "==> Built $APP"
