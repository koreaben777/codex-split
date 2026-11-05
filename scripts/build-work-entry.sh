#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
test ! -L .build
test ! -L .build/module-cache
mkdir -p .build/module-cache
bundle="$PWD/.build/CodexSplit-entry.app"
test ! -L "$bundle"
if [ -e "$bundle" ]; then
    python3 - "$bundle" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, 'scripts')
from launcher_replacement import manifest
manifest(Path(sys.argv[1]))
PY
fi
mkdir -p "$bundle"
test ! -L "$bundle/Contents"
mkdir -p "$bundle/Contents"
test ! -L "$bundle/Contents/MacOS"
mkdir -p "$bundle/Contents/MacOS"
test ! -L "$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/Resources"
test ! -L "$bundle/Contents/MacOS/entry"
test ! -L "$bundle/Contents/Info.plist"
test ! -L "$bundle/Contents/Resources/CodexSplit-work.icns"
xcrun swiftc -module-cache-path "$PWD/.build/module-cache" Sources/work-entry/WorkEntry.swift Sources/work-entry/main.swift -o "$bundle/Contents/MacOS/entry"
icon_key=""
if [ -f Assets/WorkIcon/CodexSplit-work.icns ]; then
    test ! -L Assets/WorkIcon/CodexSplit-work.icns
    cp Assets/WorkIcon/CodexSplit-work.icns "$bundle/Contents/Resources/CodexSplit-work.icns"
    icon_key="<key>CFBundleIconFile</key><string>CodexSplit-work.icns</string>"
fi
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.codexsplit.work-entry</string>
<key>CFBundleName</key><string>CodexSplit-entry</string>
<key>CFBundleDisplayName</key><string>CodexSplit 업무용</string>
<key>CFBundleExecutable</key><string>entry</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
$icon_key
</dict></plist>
PLIST
/usr/bin/codesign --force --sign - --identifier local.codexsplit.work-entry "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
python3 Tests/work_entry_bundle.py
