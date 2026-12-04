#!/bin/bash
# build.sh — build TaskPanel.app, the floating top-right task panel. No Xcode needed.
#
#   ./build.sh            build ./TaskPanel.app
#   ./build.sh install    build, copy to ~/Applications, (re)launch it, link ~/bin/taskpanel

set -euo pipefail
cd "$(dirname "$0")"

APP=TaskPanel.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos15.0 \
  -o "$APP/Contents/MacOS/TaskPanel" Sources/*.swift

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
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>ko</string>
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
