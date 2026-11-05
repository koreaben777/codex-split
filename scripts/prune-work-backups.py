#!/usr/bin/env python3
"""Best-effort retention of verified launcher backups after a bound work-app start."""
from pathlib import Path
import argparse, ctypes, fcntl, hashlib, importlib.util, json, math, os, pwd, re, shutil, stat, time

CODE = Path(__file__).resolve().parent.parent
# The launcher runs these scripts from a copy of the checkout's HEAD; the checkout keeps the records.
BASE = Path(os.environ.get('CODEXSPLIT_CHECKOUT') or CODE).resolve()
HOME = Path(pwd.getpwuid(os.getuid()).pw_dir)


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module


installer = load('install_work_update', CODE / 'scripts/install-work-update-approved.py')
replacement = installer.replacement
require = replacement.require


def private_data(path, limit=8_388_608):
    replacement.safe(path, private=True)
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        info = os.fstat(fd)
        require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and info.st_nlink == 1
                and stat.S_IMODE(info.st_mode) == 0o600 and info.st_size <= limit, 'private file changed')
        with os.fdopen(fd, 'rb', closefd=False) as stream: data = stream.read(limit + 1)
        require(len(data) <= limit, 'private file too large')
        return data
    finally: os.close(fd)


def object_data(data):
    value = json.loads(data, object_pairs_hook=replacement.unique_object)
    require(isinstance(value, dict), 'record must be an object')
    return value


def record(workspace, destination):
    replacement.safe(workspace, directory=True, private=True)
    require(not any(os.path.lexists(workspace / name) for name in ('RESTORE.json', 'restored-from.app', 'candidate.app')),
            'restored or incomplete replacement')
    result_data = private_data(workspace / 'RESULT.json', 1_048_576)
    value = object_data(result_data)
    require(set(value) == {'phase', 'backup', 'staging', 'destination', 'oldManifest', 'newManifest',
                           'stateTransitionPerformed', 'fromManifestSHA256', 'toManifestSHA256'}
            and value['phase'] == 'verified' and value['stateTransitionPerformed'] is False
            and value['destination'] == str(destination) and value['backup'] == str(workspace / 'previous.app')
            and value['staging'] == str(workspace / 'candidate.app'), 'replacement record mismatch')
    for manifest, key in [('oldManifest', 'fromManifestSHA256'), ('newManifest', 'toManifestSHA256')]:
        require(isinstance(value[manifest], dict) and isinstance(value[key], str)
                and re.fullmatch(r'[0-9a-f]{64}', value[key]) is not None
                and replacement.manifest_digest(value[manifest]) == value[key], 'manifest digest mismatch')
    launcher = value['newManifest'].get('Contents/MacOS/launcher')
    require(isinstance(launcher, list) and len(launcher) == 2 and isinstance(launcher[0], str)
            and re.fullmatch(r'[0-9a-f]{64}', launcher[0]) is not None, 'launcher missing from manifest')
    binding = object_data(private_data(workspace / 'UPDATE.json', 1_048_576))
    review_data = private_data(workspace / 'REVIEW.json', 1_048_576)
    require(set(binding) == {'schemaVersion', 'reviewID', 'mode', 'launcherSHA256', 'toManifestSHA256', 'reviewSHA256'}
            and type(binding['schemaVersion']) is int and binding['schemaVersion'] == 1
            and binding['launcherSHA256'] == launcher[0] and binding['toManifestSHA256'] == value['toManifestSHA256']
            and binding['reviewSHA256'] == hashlib.sha256(review_data).hexdigest(), 'binding mismatch')
    review_id = binding['reviewID']
    require(review_id is None or (isinstance(review_id, str) and re.fullmatch(r'work-update-[0-9a-f]{32}', review_id)), 'review ID mismatch')
    # The shared reviewer verifies all items and mode; reject a review file changed after reading.
    verified_review, mode = installer.review(workspace / 'REVIEW.json', review_id, value['toManifestSHA256'])
    require(verified_review == review_data and mode == binding['mode'], 'review mismatch')
    return value, hashlib.sha256(result_data).hexdigest()


class BSDInfo(ctypes.Structure):
    _fields_ = [(name, ctypes.c_uint32) for name in ('flags', 'status', 'xstatus', 'pid', 'ppid', 'uid', 'gid', 'ruid', 'rgid', 'svuid', 'svgid', 'reserved')]
    _fields_ += [('comm', ctypes.c_char * 16), ('name', ctypes.c_char * 32)]
    _fields_ += [(name, ctypes.c_uint32) for name in ('nfiles', 'pgid', 'pjobc', 'tdev', 'tpgid', 'nice')]
    _fields_ += [('startSeconds', ctypes.c_uint64), ('startMicroseconds', ctypes.c_uint64)]


def process(pid):
    lib = ctypes.CDLL('/usr/lib/libproc.dylib', use_errno=True)
    info = BSDInfo(); path = ctypes.create_string_buffer(4096)
    require(lib.proc_pidinfo(pid, 3, 0, ctypes.byref(info), ctypes.sizeof(info)) == ctypes.sizeof(info)
            and info.pid == pid and lib.proc_pidpath(pid, path, len(path)) > 0, 'process identity unavailable')
    return {'pid': info.pid, 'uid': info.uid, 'startSeconds': info.startSeconds,
            'startMicroseconds': info.startMicroseconds, 'executable': os.fsdecode(path.value)}


def file_in_use(path):
    # Query kernel file references across processes, independent of their argv[0].
    lib = ctypes.CDLL('/usr/lib/libproc.dylib', use_errno=True)
    lib.proc_listpidspath.argtypes = [ctypes.c_uint, ctypes.c_uint, ctypes.c_char_p, ctypes.c_uint, ctypes.c_void_p, ctypes.c_int]
    pids = (ctypes.c_int * 1)()
    size = lib.proc_listpidspath(1, 0, os.fsencode(path), 2, pids, ctypes.sizeof(pids))
    require(size in (0, ctypes.sizeof(pids)) and (size == 0 or pids[0] > 0), 'file usage unavailable')
    return size > 0


def prune(destination, control, lock_path, attempt_id, owner, boot, parent_pid,
          parent=os.getppid, process=process, in_use=file_in_use, now=time.time,
          verify_signature=replacement.signed, wait_seconds=30):
    """Only production's fixed paths reach this worker; injected paths are for isolated tests."""
    replacement.safe(destination.parent, directory=True)
    replacement.safe(control, directory=True, private=True)
    replacement.safe(lock_path.parent, directory=True)
    require(shutil.rmtree.avoids_symlink_attacks, 'safe recursive removal unavailable')
    lock = os.open(lock_path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
    try:
        info = os.fstat(lock)
        require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and info.st_nlink == 1
                and stat.S_IMODE(info.st_mode) == 0o600, 'update lock mismatch')
        deadline = time.monotonic() + wait_seconds
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); break
            except BlockingIOError:
                if time.monotonic() >= deadline or parent() != parent_pid: raise
                time.sleep(0.2)

        def live():
            require(parent() == parent_pid, 'launcher no longer parent')
            launcher = process(parent_pid)
            require(launcher['pid'] == parent_pid and launcher['uid'] == os.getuid()
                    and launcher['executable'] == str(destination / 'Contents/MacOS/launcher'), 'launcher identity mismatch')
            state = object_data(private_data(control / 'work-daily.json'))
            require(state.get('schemaVersion') == 2 and isinstance(state.get('update'), dict)
                    and isinstance(state.get('attempts'), list) and state['attempts'], 'no updated work visit')
            update, attempt = state['update'], state['attempts'][-1]
            require(isinstance(attempt, dict) and attempt.get('id') == attempt_id and attempt.get('owner') == owner
                    and attempt.get('bootSession') == boot and attempt.get('phase') == 'active', 'work visit is not active')
            heartbeat = attempt.get('heartbeatAt')
            require(type(heartbeat) in (int, float) and math.isfinite(heartbeat)
                    and 0 <= now() - (heartbeat + 978307200) <= 15, 'work heartbeat is stale')
            generation, receipt = attempt.get('generation'), attempt.get('receipt')
            require(isinstance(generation, dict) and set(generation) == {'pid', 'uid', 'startSeconds', 'startMicroseconds', 'executable'}
                    and type(generation['pid']) is int and generation['pid'] > 0 and generation['uid'] == os.getuid()
                    and isinstance(receipt, dict) and receipt.get('source') == 'newLaunchCompletion'
                    and receipt.get('pid') == generation['pid'] and isinstance(receipt.get('plan'), dict)
                    and receipt['plan'].get('executablePath') == generation['executable']
                    and process(generation['pid']) == generation, 'work process binding changed')
            evidence = update.get('replacement')
            require(isinstance(evidence, dict) and attempt.get('toolFingerprint') == update.get('toToolFingerprint')
                    and isinstance(attempt.get('toolFingerprint'), str), 'updated launcher binding missing')
            return evidence, attempt['toolFingerprint']

        evidence, tool = live()
        current_path = Path(evidence.get('receiptPath', ''))
        prefix = '.CodexSplit-work-replacement-'
        require(current_path.name == 'RESULT.json' and current_path.parent.parent == destination.parent
                and re.fullmatch(re.escape(prefix) + r'[0-9a-f]{32}', current_path.parent.name), 'current receipt path mismatch')
        current, digest = record(current_path.parent, destination)
        require(digest == evidence.get('receiptSHA256') and current['fromManifestSHA256'] == evidence.get('fromManifestSHA256')
                and current['toManifestSHA256'] == evidence.get('toManifestSHA256')
                and current['newManifest']['Contents/MacOS/launcher'][0] == tool, 'current receipt mismatch')

        records = {}
        for workspace in destination.parent.iterdir():
            if not re.fullmatch(re.escape(prefix) + r'[0-9a-f]{32}', workspace.name) or workspace == current_path.parent: continue
            try: value, _ = record(workspace, destination)
            except (OSError, RuntimeError, ValueError, KeyError, TypeError): continue
            records.setdefault(value['toManifestSHA256'], []).append((workspace, value))
        chain = [(current_path.parent, current)]
        visited = {current_path.parent}
        while True:
            matches = records.get(chain[-1][1]['fromManifestSHA256'], [])
            require(len(matches) <= 1, 'ambiguous replacement ancestry')
            if not matches: break
            workspace, value = matches[0]
            require(workspace not in visited, 'replacement ancestry cycle')
            visited.add(workspace); chain.append((workspace, value))

        present = [(workspace, value) for workspace, value in chain if os.path.lexists(workspace / 'previous.app')]
        require(present and present[0][0] == current_path.parent, 'current backup missing')
        targets = present[2:]
        if not targets: return 0
        require(replacement.manifest(destination) == current['newManifest'], 'installed launcher changed')
        for workspace, value in present:
            require(replacement.manifest(workspace / 'previous.app') == value['oldManifest'], 'backup changed')
        verify_signature(destination); verify_signature(current_path.parent / 'previous.app')

        removed = 0
        for workspace, value in targets:
            require(live() == (evidence, tool), 'work visit changed')
            require(record(workspace, destination)[0] == value and record(current_path.parent, destination)[1] == digest,
                    'replacement evidence changed')
            backup = workspace / 'previous.app'
            if any(in_use(backup / path) for path in value['oldManifest']): continue
            before = backup.lstat()
            require(replacement.manifest(backup) == value['oldManifest'], 'backup changed before removal')
            names = set(os.listdir(backup))
            require(live() == (evidence, tool), 'work visit changed before removal')
            if any(in_use(backup / path) for path in value['oldManifest']): continue
            workspace_info = replacement.safe(workspace, directory=True, private=True)
            fd = os.open(workspace, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
            old_cwd = os.open('.', os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
            backup_fd = -1
            try:
                opened = os.fstat(fd)
                require((opened.st_dev, opened.st_ino) == (workspace_info['device'], workspace_info['inode']), 'workspace changed')
                os.fchdir(fd)
                backup_fd = os.open('previous.app', os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
                after = os.fstat(backup_fd)
                require(os.path.samestat(before, after) and os.path.samestat(before, os.lstat('previous.app')),
                        'backup path changed')
                os.fchdir(backup_fd)
                require(set(os.listdir('.')) == names, 'backup contents changed')
                for name in names:
                    item = os.lstat(name)
                    require(item.st_uid == os.getuid() and not stat.S_ISLNK(item.st_mode), 'backup item changed')
                    if stat.S_ISDIR(item.st_mode): shutil.rmtree(name)
                    else:
                        require(stat.S_ISREG(item.st_mode) and item.st_nlink == 1, 'backup item changed')
                        os.unlink(name)
                os.fchdir(fd)
                require(os.path.samestat(before, os.lstat('previous.app')), 'backup path changed')
                os.rmdir('previous.app')
                os.fsync(fd)
            finally:
                os.fchdir(old_cwd)
                if backup_fd >= 0: os.close(backup_fd)
                os.close(old_cwd); os.close(fd)
            removed += 1
        return removed
    finally: os.close(lock)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--attempt', required=True); parser.add_argument('--owner', required=True); parser.add_argument('--boot', required=True)
    args = parser.parse_args()
    root = BASE / '.build'; replacement.safe(root, directory=True)
    runs = root / 'work-updates'; runs.mkdir(mode=0o700, exist_ok=True)
    replacement.safe(runs, directory=True, private=True)
    prune(HOME / 'Applications/CodexSplit-work.app', HOME / 'Library/Application Support/CodexSplit/profiles/work/control',
          runs / 'update.lock', args.attempt, args.owner, args.boot, os.getppid())


if __name__ == '__main__':
    try: main()
    except Exception: pass  # Retention is best effort and must not affect the work app.
