#!/usr/bin/env python3
"""A build must not follow existing links outside its output bundle."""
from pathlib import Path
import os, shutil, subprocess, tempfile, unittest

ROOT = Path(__file__).resolve().parents[1]


class WorkEntryBuildTests(unittest.TestCase):
    def setUp(self):
        data = ROOT / '.test-data'; data.mkdir(exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=data); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        for directory in ('scripts', 'Sources/work-entry', 'Tests'):
            (self.root / directory).mkdir(parents=True)
        for name in ('scripts/build-work-entry.sh', 'scripts/launcher_replacement.py', 'Sources/work-entry/WorkEntry.swift',
                     'Sources/work-entry/main.swift', 'Tests/work_entry_bundle.py'):
            shutil.copyfile(ROOT / name, self.root / name)
        self.contents = self.root / '.build/CodexSplit-entry.app/Contents'
        (self.contents / 'MacOS').mkdir(parents=True); (self.contents / 'Resources').mkdir()
        self.sentinel = self.root / 'unrelated'; self.sentinel.write_bytes(b'unchanged')

    def test_output_info_symlink_is_not_followed(self):
        (self.contents / 'Info.plist').symlink_to(self.sentinel)
        result = subprocess.run(['/bin/sh', 'scripts/build-work-entry.sh'], cwd=self.root, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.sentinel.read_bytes(), b'unchanged')

    def test_output_hardlink_is_not_overwritten(self):
        os.link(self.sentinel, self.contents / 'Info.plist')
        result = subprocess.run(['/bin/sh', 'scripts/build-work-entry.sh'], cwd=self.root, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.sentinel.read_bytes(), b'unchanged')

    def test_output_icon_symlink_is_not_followed(self):
        icon = self.root / 'Assets/WorkIcon/CodexSplit-work.icns'; icon.parent.mkdir(parents=True); icon.write_bytes(b'icns0000')
        (self.contents / 'Resources/CodexSplit-work.icns').symlink_to(self.sentinel)
        result = subprocess.run(['/bin/sh', 'scripts/build-work-entry.sh'], cwd=self.root, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.sentinel.read_bytes(), b'unchanged')

    def test_output_contents_symlink_does_not_create_external_directories(self):
        shutil.rmtree(self.contents)
        external = self.root / 'external'; external.mkdir()
        self.contents.symlink_to(external, target_is_directory=True)
        result = subprocess.run(['/bin/sh', 'scripts/build-work-entry.sh'], cwd=self.root, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(external.iterdir()), [])


if __name__ == '__main__': unittest.main()
