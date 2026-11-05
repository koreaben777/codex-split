#!/usr/bin/env python3
"""Install the stable work-entry icon once without opening or replacing the work launcher."""
from pathlib import Path
import importlib.util, os, plistlib, pwd, shutil, stat, subprocess, sys, uuid

BASE = Path(__file__).resolve().parent.parent
HOME = Path(pwd.getpwuid(os.getuid()).pw_dir)
DESTINATION = HOME / 'Applications/CodexSplit-start.app'
spec = importlib.util.spec_from_file_location('launcher_replacement', BASE / 'scripts/launcher_replacement.py')
replacement = importlib.util.module_from_spec(spec); spec.loader.exec_module(replacement)
require = replacement.require


def signed(bundle):
    subprocess.run(['/usr/bin/codesign', '--verify', '--strict', '-R=identifier "local.codexsplit.work-entry"', str(bundle)],
                   check=True, capture_output=True)


def install(source, destination, verify_signature=signed):
    source, destination = Path(source), Path(destination)
    replacement.safe(source, directory=True)
    replacement.safe(destination.parent, directory=True)
    require(not (destination.parent.lstat().st_mode & 0o022), '응용 프로그램 폴더 권한 불일치')
    require(not os.path.lexists(destination), '고정 아이콘 경로가 이미 있습니다')
    original = replacement.manifest(source)
    info = plistlib.loads((source / 'Contents/Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == 'local.codexsplit.work-entry' and info.get('CFBundleExecutable') == 'entry'
            and 'Contents/MacOS/entry' in original, '고정 아이콘 식별자 불일치')
    verify_signature(source)
    workspace = destination.parent / ('.CodexSplit-entry-install-' + uuid.uuid4().hex)
    workspace.mkdir(mode=0o700)
    staged = workspace / 'candidate.app'
    shutil.copytree(source, staged, copy_function=shutil.copy2)
    require(replacement.manifest(staged) == original, '고정 아이콘 복사 불일치')
    verify_signature(staged); replacement.sync_bundle(staged)
    require(replacement.manifest(source) == original and replacement.manifest(staged) == original, '설치 중 파일 변경')
    replacement.rename_exclusive(staged, destination); replacement.sync_directory(destination.parent)
    require(replacement.manifest(destination) == original, '설치된 고정 아이콘 불일치')
    verify_signature(destination)
    workspace.rmdir(); replacement.sync_directory(destination.parent)
    return destination


if __name__ == '__main__':
    try:
        require(len(sys.argv) == 1, '인자를 받지 않습니다')
        print('고정 아이콘 설치: ' + str(install(BASE / '.build/CodexSplit-entry.app', DESTINATION)))
    except (RuntimeError, OSError, subprocess.SubprocessError, ValueError) as error:
        print('고정 아이콘 설치 중단: ' + str(error), file=sys.stderr)
        sys.exit(1)
