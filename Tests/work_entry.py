#!/usr/bin/env python3
"""Exercise a fixed entry point with ad-hoc signed fake apps only."""
import hashlib, importlib.util, json, os, plistlib, shutil, signal, subprocess, tempfile, time, unittest, uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ENTRY = ROOT / 'Sources/work-entry/WorkEntry.swift'


class WorkEntryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        test_root = ROOT / '.test-data'; test_root.mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=test_root)
        cls.root = Path(cls.temp.name).resolve()
        cls.driver = cls.root / 'entry-driver'
        cls.fake = cls.root / 'fake'
        if not ENTRY.is_file(): return
        subprocess.run(['xcrun', 'swiftc', '-module-cache-path', str(cls.root / 'module-cache'),
                        str(ENTRY), str(ROOT / 'Tests/work-entry/main.swift'), '-o', str(cls.driver)], check=True)
        source = cls.root / 'fake.m'
        source.write_text(r'''#import <AppKit/AppKit.h>
@interface Fake : NSObject <NSApplicationDelegate> @end
@implementation Fake
- (void)applicationDidFinishLaunching:(NSNotification *)note {
  (void)note; NSBundle *b = [NSBundle mainBundle];
  NSData *d = [NSJSONSerialization dataWithJSONObject:@{@"version": [b objectForInfoDictionaryKey:@"CFBundleVersion"], @"bundle": [b bundlePath], @"pid": @([[NSProcessInfo processInfo] processIdentifier])} options:0 error:nil];
  [d writeToFile:[b objectForInfoDictionaryKey:@"TestLogPath"] options:NSDataWritingAtomic error:nil];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500000000), dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}
@end
int main(void) { @autoreleasepool { NSApplication *a = [NSApplication sharedApplication]; Fake *d = [Fake new]; [a setDelegate:d]; [a setActivationPolicy:NSApplicationActivationPolicyAccessory]; [a run]; } return 0; }
''')
        subprocess.run(['xcrun', 'clang', '-x', 'objective-c', '-fobjc-arc', '-framework', 'AppKit', str(source), '-o', str(cls.fake)], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls): cls.temp.cleanup()

    def setUp(self):
        self.assertTrue(ENTRY.is_file(), 'work entry policy is missing')
        self.temp_case = tempfile.TemporaryDirectory(dir=self.root); self.addCleanup(self.temp_case.cleanup)
        self.case = Path(self.temp_case.name).resolve(); self.apps = self.case / 'Applications'; self.apps.mkdir(mode=0o700)
        self.destination = self.apps / 'CodexSplit-work.app'; self.candidate = self.case / 'candidate.app'
        self.marker = self.case / 'opened.json'; self.identifier = 'local.codexsplit.fixture.' + uuid.uuid4().hex
        self.bundle(self.destination, '1'); self.bundle(self.candidate, '2')

    def bundle(self, path, version):
        (path / 'Contents/MacOS').mkdir(parents=True)
        shutil.copyfile(self.fake, path / 'Contents/MacOS/launcher'); (path / 'Contents/MacOS/launcher').chmod(0o755)
        info = {'CFBundleIdentifier': self.identifier, 'CFBundleExecutable': 'launcher', 'CFBundleName': 'Fake Work',
                'CFBundlePackageType': 'APPL', 'CFBundleVersion': version, 'LSUIElement': True, 'TestLogPath': str(self.marker)}
        (path / 'Contents/Info.plist').write_bytes(plistlib.dumps(info))
        subprocess.run(['/usr/bin/codesign', '--force', '--sign', '-', '--identifier', self.identifier, str(path)], check=True, capture_output=True)

    def open(self, bundle=None, identifier=None):
        return subprocess.run([str(self.driver), str(bundle or self.destination), identifier or self.identifier], capture_output=True, timeout=15)

    def version(self):
        deadline = time.monotonic() + 3
        while not self.marker.exists() and time.monotonic() < deadline: time.sleep(0.05)
        self.assertTrue(self.marker.exists(), 'synthetic application did not open')
        return json.loads(self.marker.read_text())

    def stop(self, pid):
        # The synthetic app quits itself after 1.5 s; end it now instead of sleeping past that.
        try: os.kill(pid, signal.SIGTERM)
        except ProcessLookupError: return
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            try: os.kill(pid, 0)
            except ProcessLookupError: return
            time.sleep(0.05)
        self.fail('synthetic application did not exit')

    def test_latest_target_after_backed_up_replacement(self):
        self.assertEqual(self.open().returncode, 0)
        first = self.version(); self.assertEqual((first['version'], first['bundle']), ('1', str(self.destination)))
        self.marker.unlink(); self.stop(first['pid'])
        spec = importlib.util.spec_from_file_location('replacement', ROOT / 'scripts/launcher_replacement.py')
        m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
        old, new = m.manifest(self.destination), m.manifest(self.candidate)
        verify = lambda path: subprocess.run(['/usr/bin/codesign', '--verify', '--strict', str(path)], check=True, capture_output=True)
        m.replace(self.candidate, self.destination, old, new, m.manifest_digest(old), m.manifest_digest(new), verify, lambda: None, lambda: None)
        self.assertEqual(self.open().returncode, 0)
        second = self.version(); self.assertEqual((second['version'], second['bundle']), ('2', str(self.destination)))
        self.stop(second['pid'])

    def test_repeat_open_reuses_the_same_running_fake_launcher(self):
        self.assertEqual(self.open().returncode, 0)
        first = self.version()
        self.assertEqual(self.open().returncode, 0)
        time.sleep(0.2)
        self.assertEqual(self.version()['pid'], first['pid'])
        self.stop(first['pid'])

    def test_entry_application_dispatches_to_synthetic_launcher(self):
        source = (ROOT / 'Sources/work-entry/main.swift').read_text()
        original_path = 'let target = home.appendingPathComponent("Applications/CodexSplit-work.app")'
        original_id = 'identifier: "local.codexsplit.work"'
        self.assertEqual(source.count(original_path), 1); self.assertEqual(source.count(original_id), 1)
        source = source.replace(original_path, 'let target = URL(fileURLWithPath: ' + json.dumps(str(self.destination)) + ')')
        source = source.replace(original_id, 'identifier: ' + json.dumps(self.identifier))
        main = self.case / 'main.swift'; main.write_text(source)
        entry = self.case / 'entry'
        subprocess.run(['xcrun', 'swiftc', '-module-cache-path', str(self.root / 'module-cache'), str(ENTRY), str(main), '-o', str(entry)], check=True, capture_output=True)
        original_entry = hashlib.sha256(entry.read_bytes()).hexdigest()
        result = subprocess.run([str(entry)], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr.decode(errors='replace'))
        first = self.version(); self.assertEqual((first['version'], first['bundle']), ('1', str(self.destination)))
        self.stop(first['pid'])
        self.marker.unlink()
        spec = importlib.util.spec_from_file_location('replacement', ROOT / 'scripts/launcher_replacement.py')
        m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
        old, new = m.manifest(self.destination), m.manifest(self.candidate)
        verify = lambda path: subprocess.run(['/usr/bin/codesign', '--verify', '--strict', str(path)], check=True, capture_output=True)
        m.replace(self.candidate, self.destination, old, new, m.manifest_digest(old), m.manifest_digest(new), verify, lambda: None, lambda: None)
        result = subprocess.run([str(entry)], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr.decode(errors='replace'))
        second = self.version(); self.assertEqual((second['version'], second['bundle']), ('2', str(self.destination)))
        self.assertEqual(hashlib.sha256(entry.read_bytes()).hexdigest(), original_entry)
        self.stop(second['pid'])

    def test_wrong_identifier_symlink_and_tampering_fail_closed(self):
        self.assertNotEqual(self.open(identifier='local.codexsplit.other').returncode, 0)
        link = self.case / 'link.app'; link.symlink_to(self.destination, target_is_directory=True)
        self.assertNotEqual(self.open(bundle=link).returncode, 0)
        self.assertNotEqual(self.open(bundle=self.case / 'missing.app').returncode, 0)
        (self.destination / 'Contents/Info.plist').write_bytes(b'tampered')
        self.assertNotEqual(self.open().returncode, 0)
        self.assertFalse(self.marker.exists())

    def test_signed_executable_modification_blocks_open(self):
        with (self.destination / 'Contents/MacOS/launcher').open('ab') as out: out.write(b'tampered')
        self.assertNotEqual(self.open().returncode, 0)
        self.assertFalse(self.marker.exists())

    def test_never_forces_a_new_instance_or_substitutes_another_path(self):
        result = subprocess.run([str(self.driver), 'configuration'], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__': unittest.main()
