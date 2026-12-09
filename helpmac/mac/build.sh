#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

echo "Собираю helpMac (release)…"
swift build -c release

APP_DIR="../build/helpMac.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp Info.plist "$APP_DIR/Contents/Info.plist"
cp .build/release/HelpMac "$APP_DIR/Contents/MacOS/HelpMac"

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Готово: $APP_DIR"
