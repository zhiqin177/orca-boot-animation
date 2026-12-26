#!/bin/zsh
set -e
cd "${0:A:h}"
INTRO="${1:-assets/intro.mov}"
LOOP="${2:-assets/loop.mp4}"
[[ -f "$INTRO" && -f "$LOOP" ]] || { echo "找不到视频：$INTRO / $LOOP"; exit 1; }
command -v swiftc >/dev/null || { echo "需要先装 Xcode 命令行工具：xcode-select --install"; exit 1; }

APP=build/OrcaBootAnimation.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -target arm64-apple-macos13 -o "$APP/Contents/MacOS/OrcaBootAnimation" Sources/main.swift \
  -framework AppKit -framework AVFoundation -framework CoreVideo 2> >(grep -v -E 'deprecated|^\s*(\||`|[0-9]+ \|)' >&2)
cp "$INTRO" "$APP/Contents/Resources/intro.${INTRO:e}"
cp "$LOOP" "$APP/Contents/Resources/loop.mp4"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.orca-boot-animation</string>
  <key>CFBundleName</key><string>Orca 开机动画</string>
  <key>CFBundleExecutable</key><string>OrcaBootAnimation</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" 2>/dev/null
echo "打包完成：$APP"
