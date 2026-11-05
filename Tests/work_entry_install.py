#!/usr/bin/env python3
"""A synthetic entry installer must never replace an existing item."""
import importlib.util, os, plistlib, tempfile, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'scripts/install-work-entry.py'


class WorkEntryInstallTests(unittest.TestCase):
    def setUp(self):
        self.assertTrue(SOURCE.is_file(), 'work entry installer is missing')
        spec = importlib.util.spec_from_file_location('install_entry', SOURCE)
        self.m = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.m)
        test_root = ROOT / '.test-data'; test_root.mkdir(exist_ok=True)
        self.tmp = tempfile.TemporaryDirectory(dir=test_root); self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve(); self.apps = self.root / 'Applications'; self.apps.mkdir(mode=0o700)
        self.source = self.root / 'entry.app'; (self.source / 'Contents/MacOS').mkdir(parents=True)
        (self.source / 'Contents/MacOS/entry').write_bytes(b'synthetic executable')
        self.info = {'CFBundleIdentifier': 'local.codexsplit.work-entry', 'CFBundleExecutable': 'entry'}
        (self.source / 'Contents/Info.plist').write_bytes(plistlib.dumps(self.info))
        self.destination = self.apps / 'CodexSplit-start.app'

    def install(self, **kwargs):
        return self.m.install(self.source, self.destination, verify_signature=kwargs.pop('verify_signature', lambda _: None), **kwargs)

    def test_installs_one_exact_bundle(self):
        calls = []
        self.install(verify_signature=lambda path: calls.append(path))
        self.assertEqual(self.m.replacement.manifest(self.destination), self.m.replacement.manifest(self.source))
        self.assertEqual(len(calls), 3)
        self.assertEqual(list(self.apps.iterdir()), [self.destination])

    def test_existing_destination_and_symlink_source_are_never_overwritten(self):
        self.destination.mkdir(); (self.destination / 'keep').write_text('untouched')
        with self.assertRaises(RuntimeError): self.install()
        self.assertEqual((self.destination / 'keep').read_text(), 'untouched')
        link = self.root / 'source-link.app'; link.symlink_to(self.source, target_is_directory=True)
        with self.assertRaises(RuntimeError): self.m.install(link, self.apps / 'other.app', verify_signature=lambda _: None)

    def test_identity_signature_or_copy_change_blocks_publication(self):
        (self.source / 'Contents/Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'other', 'CFBundleExecutable': 'entry'}))
        with self.assertRaises(RuntimeError): self.install()
        (self.source / 'Contents/Info.plist').write_bytes(plistlib.dumps(self.info))
        def invalid(_): raise RuntimeError('invalid signature')
        with self.assertRaises(RuntimeError): self.install(verify_signature=invalid)
        def mutate(path):
            if path.name == 'candidate.app': (self.source / 'Contents/MacOS/entry').write_bytes(b'changed')
        with self.assertRaises(RuntimeError): self.install(verify_signature=mutate)
        self.assertFalse(os.path.lexists(self.destination))


if __name__ == '__main__': unittest.main()
