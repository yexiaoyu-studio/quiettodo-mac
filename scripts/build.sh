#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

SDK="$(xcrun --sdk macosx --show-sdk-version)"
if [ "${SDK%%.*}" -lt 26 ]; then
  echo "需要 macOS 26 或更新的 SDK。当前 SDK: $SDK" >&2
  exit 1
fi

DIST="$ROOT/dist"
BUILD="$(mktemp -d "${TMPDIR:-/tmp}/quiettodo-build.XXXXXX")"
APP="$DIST/QuietTodo.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/macos/Info.plist" "$APP/Contents/Info.plist"

(
  cd "$BUILD"
  xcrun swift "$ROOT/art/MakeQuietMark.swift"
  iconutil --convert icns --output "$APP/Contents/Resources/AppIcon.icns" AppIcon.iconset
  cp QuietMarkTemplate.png QuietMarkTemplate@2x.png "$APP/Contents/Resources/"
)
for arch in arm64 x86_64; do
  xcrun swiftc -target "${arch}-apple-macos13.0" -o "$BUILD/QuietTodo-$arch" "$ROOT/macos/main.swift"
done
xcrun lipo -create "$BUILD/QuietTodo-arm64" "$BUILD/QuietTodo-x86_64" -output "$APP/Contents/MacOS/QuietTodo"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "$APP"
