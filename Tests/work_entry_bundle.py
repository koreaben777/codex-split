"""Inspect the built entry bundle without opening the real work app."""
from pathlib import Path
import plistlib, subprocess

bundle = Path('.build/CodexSplit-entry.app')
info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
assert info['CFBundleIdentifier'] == 'local.codexsplit.work-entry'
assert info['CFBundleExecutable'] == 'entry' and info['LSUIElement'] is True
assert info['CFBundleDisplayName'] == 'CodexSplit 업무용'
icon = bundle / 'Contents/Resources/CodexSplit-work.icns'
if Path('Assets/WorkIcon/CodexSplit-work.icns').is_file():
    assert info['CFBundleIconFile'] == icon.name and icon.read_bytes()[:4] == b'icns'
strings = subprocess.run(['/usr/bin/strings', str(bundle / 'Contents/MacOS/entry')], capture_output=True, text=True, check=True).stdout
assert 'Applications/CodexSplit-work.app' in strings and 'local.codexsplit.work' in strings
print('stable work entry bundle structure ok (not opened)')
