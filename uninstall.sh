#!/bin/zsh
set -e
LABEL=local.orca-boot-animation
UID_=$(id -u)
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
pkill -f 'OrcaBootAnimation.app/Contents/MacOS/OrcaBootAnimation' 2>/dev/null || true
rm -rf "$HOME/Applications/OrcaBootAnimation.app" \
       "$HOME/Library/LaunchAgents/$LABEL.plist" \
       "$HOME/Library/Application Support/OrcaBootAnimation" \
       "$HOME/Library/Logs/OrcaBootAnimation.log" \
       "$HOME/Library/Preferences/$LABEL.plist"
echo "已彻底卸载 Orca 开机动画。"
