#!/usr/bin/env python3
"""Retention checks use only synthetic launcher bundles and a synthetic work visit."""
import fcntl, hashlib, importlib.util, json, os, shutil, subprocess, sys, tempfile, threading, time, unittest, uuid
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'scripts/prune-work-backups.py'


def private(path, data):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, 'wb') as out:
        out.write(data)


class RetentionTests(unittest.TestCase):
    def setUp(self):
        self.assertTrue(SOURCE.is_file(), 'backup retention worker is missing')
        spec = importlib.util.spec_from_file_location('prune_work_backups', SOURCE)
        self.m = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.m)
        root = ROOT / '.test-data'; root.mkdir(mode=0o700, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=root); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.apps = self.root / 'Applications'; self.apps.mkdir(mode=0o700)
        self.control = self.root / 'control'; self.control.mkdir(mode=0o700)
        self.destination = self.apps / 'CodexSplit-work.app'
        self.lock = self.root / 'update.lock'; private(self.lock, b'')
        self.workspaces = []
        bundles = []
        for index in range(6):
            bundle = self.root / ('bundle-%d.app' % index)
            (bundle / 'Contents/MacOS').mkdir(parents=True)
            (bundle / 'Contents/MacOS/launcher').write_text('synthetic launcher %d' % index)
            bundles.append(bundle)
        manifests = [self.m.replacement.manifest(bundle) for bundle in bundles]
        for index in range(5):
            workspace = self.apps / ('.CodexSplit-work-replacement-' + ('%032x' % (index + 1)))
            workspace.mkdir(mode=0o700); self.workspaces.append(workspace)
            shutil.copytree(bundles[index], workspace / 'previous.app')
            old, new = manifests[index:index + 2]
            from_sha, to_sha = map(self.m.replacement.manifest_digest, (old, new))
            result = {'phase': 'verified', 'backup': str(workspace / 'previous.app'),
                      'staging': str(workspace / 'candidate.app'), 'destination': str(self.destination),
                      'oldManifest': old, 'newManifest': new, 'stateTransitionPerformed': False,
                      'fromManifestSHA256': from_sha, 'toManifestSHA256': to_sha}
            review = {'schemaVersion': 1, 'mode': 'reviewed', 'reviewID': None, 'candidateManifestSHA256': to_sha,
                      'items': {item: {'result': 'accepted', 'evidence': item} for item in self.m.installer.REVIEW_ITEMS}}
            review_bytes = json.dumps(review).encode()
            binding = {'schemaVersion': 1, 'reviewID': None, 'mode': 'reviewed',
                       'launcherSHA256': new['Contents/MacOS/launcher'][0], 'toManifestSHA256': to_sha,
                       'reviewSHA256': hashlib.sha256(review_bytes).hexdigest()}
            for name, data in [('RESULT.json', json.dumps(result).encode()), ('REVIEW.json', review_bytes),
                               ('UPDATE.json', json.dumps(binding).encode())]: private(workspace / name, data)
        shutil.copytree(bundles[-1], self.destination)
        self.attempt = str(uuid.uuid4()).upper(); self.owner = str(uuid.uuid4()).upper(); self.boot = str(uuid.uuid4()).upper()
        self.parent = 99881; self.pid = 99882; self.now = 1800000000.0
        self.executable = '/Applications/Codex.app/Contents/MacOS/Codex'
        current = self.workspaces[-1]; result_bytes = (current / 'RESULT.json').read_bytes(); result = json.loads(result_bytes)
        self.tool = manifests[-1]['Contents/MacOS/launcher'][0]
        self.generation = {'pid': self.pid, 'uid': os.getuid(), 'startSeconds': 17, 'startMicroseconds': 123,
                           'executable': self.executable}
        self.state = {'schemaVersion': 2, 'update': {'toToolFingerprint': self.tool, 'replacement': {
            'receiptPath': str(current / 'RESULT.json'), 'receiptSHA256': hashlib.sha256(result_bytes).hexdigest(),
            'fromManifestSHA256': result['fromManifestSHA256'], 'toManifestSHA256': result['toManifestSHA256']}},
            'attempts': [{'id': self.attempt, 'owner': self.owner, 'bootSession': self.boot, 'phase': 'active',
                          'toolFingerprint': self.tool, 'heartbeatAt': self.now - 978307200,
                          'receipt': {'pid': self.pid, 'source': 'newLaunchCompletion', 'plan': {'executablePath': self.executable}},
                          'generation': self.generation.copy()}]}
        self.save_state()
        self.processes = {self.parent: {'pid': self.parent, 'uid': os.getuid(), 'executable': str(self.destination / 'Contents/MacOS/launcher')},
                          self.pid: self.generation.copy()}
        self.listing = []
        self.evidence = {(w, name): (w / name).read_bytes() for w in self.workspaces for name in ('RESULT.json', 'UPDATE.json', 'REVIEW.json')}

    def save_state(self):
        path = self.control / 'work-daily.json'
        if path.exists(): path.unlink()
        private(path, json.dumps(self.state).encode())

    def run_worker(self, **overrides):
        args = dict(destination=self.destination, control=self.control, lock_path=self.lock,
                    attempt_id=self.attempt, owner=self.owner, boot=self.boot, parent_pid=self.parent,
                    parent=lambda: self.parent, process=lambda pid: self.processes[pid],
                    in_use=lambda path: any(item == str(path) for _, item in self.listing),
                    now=lambda: self.now, verify_signature=lambda _: None,
                    wait_seconds=0)
        args.update(overrides)
        return self.m.prune(**args)

    def present(self):
        return [(w / 'previous.app').exists() for w in self.workspaces]

    def assert_all_present(self):
        self.assertEqual(self.present(), [True] * 5)

    def test_verified_chain_retains_two_and_all_evidence(self):
        unrelated = self.apps / '.CodexSplit-work-replacement-ffffffffffffffffffffffffffffffff'
        unrelated.mkdir(mode=0o700); (unrelated / 'previous.app').mkdir()
        private(unrelated / 'RESTORE.json', b'{}')
        candidate = self.root / 'candidate.app'; candidate.mkdir(); (candidate / 'keep').write_text('keep')
        self.assertEqual(self.run_worker(), 3)
        self.assertEqual(self.present(), [False, False, False, True, True])
        for (workspace, name), data in self.evidence.items(): self.assertEqual((workspace / name).read_bytes(), data)
        self.assertTrue((unrelated / 'previous.app').is_dir()); self.assertTrue((candidate / 'keep').is_file())
        self.assertTrue(self.destination.is_dir())
        self.assertEqual(self.run_worker(), 0)

    def test_only_fresh_bound_success_may_start_cleanup(self):
        for change in ('phase', 'heartbeat', 'receipt', 'generation', 'owner', 'parent'):
            with self.subTest(change=change):
                original = json.loads(json.dumps(self.state))
                attempt = self.state['attempts'][-1]
                if change == 'phase': attempt['phase'] = 'bound'
                if change == 'heartbeat': attempt['heartbeatAt'] -= 30
                if change == 'receipt': attempt['receipt']['pid'] += 1
                if change == 'generation': self.processes[self.pid]['startSeconds'] += 1
                if change == 'owner': attempt['owner'] = str(uuid.uuid4())
                if change == 'parent': self.processes[self.parent]['executable'] = '/other'
                self.save_state()
                with self.assertRaises((RuntimeError, KeyError)): self.run_worker()
                self.assert_all_present()
                self.state = original; self.processes[self.pid] = self.generation.copy()
                self.processes[self.parent]['executable'] = str(self.destination / 'Contents/MacOS/launcher')
                self.save_state()

    def test_tampered_backup_or_current_receipt_never_deleted(self):
        (self.workspaces[0] / 'previous.app/Contents/MacOS/launcher').write_text('tampered')
        with self.assertRaises(RuntimeError): self.run_worker()
        self.assert_all_present()
        shutil.copyfile(self.root / 'bundle-0.app/Contents/MacOS/launcher', self.workspaces[0] / 'previous.app/Contents/MacOS/launcher')
        result = self.workspaces[-1] / 'RESULT.json'; result.write_bytes(result.read_bytes() + b' ')
        with self.assertRaises(RuntimeError): self.run_worker()
        self.assert_all_present()

    def test_symlink_and_running_backup_are_preserved(self):
        target = self.workspaces[0] / 'previous.app/Contents/MacOS/launcher'
        target.unlink(); target.symlink_to(self.root / 'bundle-0.app/Contents/MacOS/launcher')
        with self.assertRaises(RuntimeError): self.run_worker()
        self.assert_all_present()
        target.unlink(); shutil.copyfile(self.root / 'bundle-0.app/Contents/MacOS/launcher', target)
        self.listing = [(99, str(target))]
        self.assertEqual(self.run_worker(), 2)
        self.assertEqual(self.present(), [True, False, False, True, True])

    def test_backup_started_during_manifest_validation_is_preserved(self):
        calls = 0
        def starting_backup(path):
            nonlocal calls
            calls += 1
            return calls == 2 and path == self.workspaces[2] / 'previous.app/Contents/MacOS/launcher'
        self.assertEqual(self.run_worker(in_use=starting_backup), 2)
        self.assertEqual(self.present(), [False, False, True, True, True])

    def test_kernel_file_reference_detects_relative_process_name(self):
        proc = subprocess.Popen(['./launcher', '4'], executable='/bin/sleep', stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            executable = Path(self.m.process(proc.pid)['executable'])
            self.assertTrue(self.m.file_in_use(executable))
        finally:
            if proc.poll() is None: proc.terminate()
            proc.wait()
        probe = self.root / 'unused'; probe.write_text('test')
        self.assertFalse(self.m.file_in_use(probe))
        with probe.open('rb'):
            self.assertTrue(self.m.file_in_use(probe))
        with self.assertRaises(RuntimeError): self.m.file_in_use(self.root / 'missing')

    def test_main_dispatches_to_fixed_paths_after_a_successful_visit(self):
        base = self.root / 'checkout'; (base / '.build').mkdir(parents=True)
        control = self.root / 'Library/Application Support/CodexSplit/profiles/work/control'
        control.parent.mkdir(parents=True); shutil.copytree(self.control, control)
        actual = self.m.prune
        def run_fixed(destination, work_control, lock_path, attempt, owner, boot, parent_pid):
            self.assertEqual((destination, work_control), (self.destination, control))
            self.assertEqual(parent_pid, os.getppid())
            return actual(destination, work_control, lock_path, attempt, owner, boot, self.parent,
                          parent=lambda: self.parent, process=lambda pid: self.processes[pid],
                          in_use=lambda path: False, now=lambda: self.now, verify_signature=lambda _: None, wait_seconds=0)
        arguments = ['prune-work-backups.py', '--attempt', self.attempt, '--owner', self.owner, '--boot', self.boot]
        with patch.object(self.m, 'HOME', self.root), patch.object(self.m, 'BASE', base), \
             patch.object(self.m, 'prune', side_effect=run_fixed), patch.object(sys, 'argv', arguments):
            self.m.main()
        self.assertEqual(self.present(), [False, False, False, True, True])

    def test_replaced_backup_path_does_not_delete_unrelated_content(self):
        backup = self.workspaces[2] / 'previous.app'
        real_rmtree = shutil.rmtree
        swapped = False
        def race(path, *args, **kwargs):
            nonlocal swapped
            if not swapped:
                swapped = True
                backup.rename(backup.with_name('moved-original.app'))
                backup.mkdir(); (backup / 'unrelated').write_text('preserve')
            return real_rmtree(path, *args, **kwargs)
        with patch.object(self.m.shutil, 'rmtree', side_effect=race):
            try: self.run_worker()
            except (RuntimeError, OSError): pass
        self.assertTrue(swapped)
        self.assertEqual((backup / 'unrelated').read_text(), 'preserve')

    def test_ambiguous_or_restored_predecessor_never_crossed(self):
        original = self.workspaces[2]
        duplicate = self.apps / '.CodexSplit-work-replacement-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        shutil.copytree(original, duplicate)
        result_path = duplicate / 'RESULT.json'; result = json.loads(result_path.read_bytes())
        result['backup'] = str(duplicate / 'previous.app'); result['staging'] = str(duplicate / 'candidate.app')
        result_path.write_text(json.dumps(result)); result_path.chmod(0o600)
        with self.assertRaises(RuntimeError): self.run_worker()
        self.assert_all_present()
        shutil.rmtree(duplicate)
        private(original / 'RESTORE.json', b'{}')
        self.assertEqual(self.run_worker(), 0)
        self.assert_all_present()

    def test_busy_update_lock_preserves_every_backup(self):
        fd = os.open(self.lock, os.O_RDWR)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaises(BlockingIOError): self.run_worker()
            self.assert_all_present()
        finally: os.close(fd)

    def test_staged_bundle_protects_incomplete_replacement(self):
        (self.workspaces[2] / 'candidate.app').mkdir()
        self.assertEqual(self.run_worker(), 0)
        self.assert_all_present()

    def test_waits_for_update_lock_after_automatic_open(self):
        fd = os.open(self.lock, os.O_RDWR)
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        def release():
            time.sleep(0.1)
            fcntl.flock(fd, fcntl.LOCK_UN)
        thread = threading.Thread(target=release); thread.start()
        try:
            self.assertEqual(self.run_worker(wait_seconds=2), 3)
            self.assertEqual(self.present(), [False, False, False, True, True])
        finally:
            thread.join(); os.close(fd)

    def test_stops_if_bound_work_visit_changes_during_cleanup(self):
        calls = 0
        def changing_listing(path):
            nonlocal calls
            calls += 1
            if calls == 1:
                self.state['attempts'][-1]['phase'] = 'blocked'; self.save_state()
            return False
        with self.assertRaises(RuntimeError): self.run_worker(in_use=changing_listing)
        self.assert_all_present()


if __name__ == '__main__': unittest.main()
