#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="XBot"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

cd "$ROOT"
swift build -c release --product "$APP_NAME"

BIN="$(swift build -c release --show-bin-path)/$APP_NAME"

rm -rf "$DIST"

ICON_PNG="$ROOT/Resources/AppIcon.png"
if [[ ! -f "$ICON_PNG" ]]; then
  echo "Missing $ICON_PNG" >&2
  exit 1
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
strip -x "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Sources/Info.plist" "$APP/Contents/Info.plist"

# Keep the indexed source PNG. sips upsample to 1024 inflates 8-bit color into 32-bit RGBA.
ICONSET="$DIST/AppIcon.iconset"
mkdir -p "$ICONSET"
cp "$ICON_PNG" "$ICONSET/icon_512x512@2x.png"
sips -z 512 512 "$ICON_PNG" --out "$ICONSET/icon_512x512.png" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$APP" >/dev/null
fi

echo "Built $APP ($(du -sh "$APP" | awk '{print $1}'))"
echo "Open with: open \"$APP\""
