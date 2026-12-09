#!/bin/bash
# build.sh — build TaskPanel.app, the floating top-right task panel. No Xcode needed.
#
#   ./build.sh            build ./TaskPanel.app
#   ./build.sh install    build, copy to ~/Applications, (re)launch it, link ~/bin/taskpanel

set -euo pipefail
cd "$(dirname "$0")"

APP=TaskPanel.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos15.0 \
  -o "$APP/Contents/MacOS/TaskPanel" Sources/*.swift

# The icon is drawn in code (AppIcon); render it once into the bundle's AppIcon.icns.
ICONSET="$(mktemp -d)/AppIcon.iconset"
"$APP/Contents/MacOS/TaskPanel" __iconset "$ICONSET"
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" "$ICONSET"
rm -rf "$(dirname "$ICONSET")"

# Translations (L10n.swift reads Resources/Localization/<lang>.json and skill/<lang>.md).
# The empty .lproj folders tell macOS which languages the app speaks, so AppKit's own
# strings (alert buttons, the text fields' menu) come in the same language.
cp -R Localization "$APP/Contents/Resources/Localization"
for lang in ko en ja zh-Hans zh-Hant es fr de; do mkdir -p "$APP/Contents/Resources/$lang.lproj"; done

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>local.taskpanel</string>
  <key>CFBundleName</key>
  <string>TaskPanel</string>
  <key>CFBundleExecutable</key>
  <string>TaskPanel</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.2.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>ko</string><string>en</string><string>ja</string><string>zh-Hans</string>
    <string>zh-Hant</string><string>es</string><string>fr</string><string>de</string>
  </array>
  <key>LSMinimumSystemVersion</key>
  <string>15.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "built $PWD/$APP"

if [ "${1:-}" = "install" ]; then
  pkill -x TaskPanel 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$APP"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/$APP"
  echo "installed and launched $HOME/Applications/$APP"
  # The same binary is the `taskpanel` CLI, which the chat skill at
  # ~/.claude/skills/task-panel drives (that file is edited in place, not installed).
  if [ -d "$HOME/bin" ]; then
    ln -sf "$HOME/Applications/$APP/Contents/MacOS/TaskPanel" "$HOME/bin/taskpanel"
    echo "linked $HOME/bin/taskpanel"
  fi
fi
