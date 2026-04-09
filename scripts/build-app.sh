#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/dist/Codex Notify.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

cd "$ROOT_DIR"
swift build -c release --product CodexNotify

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"

cp "$ROOT_DIR/.build/release/CodexNotify" "$MACOS_DIR/CodexNotify"
cp "$ROOT_DIR/Resources/App/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "Built $APP_DIR"
