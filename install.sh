#!/bin/zsh
set -e
cd "${0:A:h}"
./build.sh
SRC_APP=build/OrcaBootAnimation.app
LABEL=local.orca-boot-animation
DEST="$HOME/Applications/OrcaBootAnimation.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
UID_=$(id -u)
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
pkill -f 'OrcaBootAnimation.app/Contents/MacOS/OrcaBootAnimation' 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$DEST"; ditto "$SRC_APP" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST/Contents/MacOS/OrcaBootAnimation</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PL
launchctl bootstrap "gui/$UID_" "$PLIST"
sleep 1.2
open "$DEST"
echo "✨ Orca 开机动画已安装并启动！"
