"""Rebuild or propose an update. Never execute upstream build scripts."""
import argparse
import hashlib
import json
import re
import subprocess
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = 'picogeeks/blip'
GENERATED = ('src/engine.rs', 'src/bufferbloat.rs')
SKIP = {'src/tui.rs', 'src/theme.rs', 'src/history.rs', 'src/update.rs'}
REVIEW = {'Cargo.lock', 'Cargo.toml', 'LICENSE', 'src/tls.rs', 'src/servers.rs',
          'src/constants.rs', 'src/cli.rs', 'src/main.rs', 'src/tests.rs'}
TAG = re.compile(r'v(\d+)\.(\d+)\.(\d+)')


def digest(data):
    return hashlib.sha256(data).hexdigest()


def hashes(root, paths):
    return {p: digest((root / p).read_bytes()) for p in paths}


def fingerprint(source):
    return digest(json.dumps({p: digest(data) for p, data in source.items()},
                             sort_keys=True).encode())


def check_local(root=ROOT):
    lock = json.loads((root / 'upstream.json').read_text())
    if lock['repo'] != REPO or lock['generated'] != list(GENERATED):
        raise ValueError('Unexpected Blip origin or generated paths')
    required = set(GENERATED) | {'src/quick.rs', 'src/routing.rs', 'src/main.rs', 'Cargo.toml', 'Cargo.lock', 'LICENSE'}
    required.update(str(p.relative_to(root)) for p in (root / 'patches').glob('*.patch'))
    if set(lock['files']) != required:
        raise ValueError('Incomplete source or patch manifest')
    for key in ['adopted', 'checked']:
        pin = lock[key]
        if not (TAG.fullmatch(pin['tag']) and re.fullmatch('[0-9a-f]{40}', pin['sha'])
                and re.fullmatch('[0-9a-f]{64}', pin['checksum'])):
            raise ValueError('Malformed upstream pin')
    for path, expected in lock['files'].items():
        if digest((root / path).read_bytes()) != expected:
            raise ValueError('Unreviewed change to ' + path)
    return lock


def api(path):
    return subprocess.check_output(['gh', 'api', f'repos/{REPO}/{path}'])


def resolve(tag):
    if not TAG.fullmatch(tag):
        raise ValueError('Not a stable tag')
    sha = json.loads(api('commits/' + tag))['sha']
    if not re.fullmatch('[0-9a-f]{40}', sha):
        raise ValueError('Invalid SHA')
    return sha


def fetch(sha):
    with tempfile.TemporaryFile() as f:
        subprocess.run(['gh', 'api', f'repos/{REPO}/tarball/{sha}'], stdout=f, check=True)
        f.seek(0)
        with tarfile.open(fileobj=f, mode='r:gz') as tar:
            return {m.name.split('/', 1)[1]: tar.extractfile(m).read()
                    for m in tar if m.isfile()}


def generate(source, expected, root=ROOT):
    if fingerprint(source) != expected:
        raise ValueError('Upstream source checksum mismatch')
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / 'src').mkdir()
        for path in GENERATED:
            (work / path).write_bytes(source[path])
        for patch in sorted((root / 'patches').glob('*.patch')):
            subprocess.run(['git', 'apply', '--whitespace=error', str(patch)], cwd=work, check=True)
        subprocess.run(['rustfmt', '--edition', '2021', *GENERATED], cwd=work, check=True)
        return {p: (work / p).read_bytes() for p in GENERATED}


def changes(old, new):
    return {p for p in old.keys() | new.keys() if old.get(p) != new.get(p)}


def propose(lock, old, releases, root=ROOT):
    changed = set()
    previous = old
    for tag, sha, source in releases:
        changed |= changes(previous, source)
        previous = source
    if not releases:
        print('Already current at', lock['adopted']['tag'])
        return
    tag, sha, source = releases[-1]
    latest = dict(tag=tag, sha=sha, checksum=fingerprint(source))
    print('Blip', lock['adopted']['tag'], '→', tag, sha)
    print('Releases checked:', ', '.join(t for t, _, _ in releases))
    print('Ignored UI/history/updater:', sorted(changed & SKIP))
    print('Review dependencies, notices and non-generated code:', sorted(changed & REVIEW))
    print('Other files requiring review:', sorted(changed - SKIP - REVIEW - set(GENERATED)))
    if changed <= SKIP:
        print('Skipped. No engine changes.')
        lock['checked'] = latest
        (root / 'upstream.json').write_text(json.dumps(lock, indent=2) + '\n')
        return
    if source['LICENSE'] != (root / 'LICENSE').read_bytes():
        raise ValueError('License changed, review distribution terms manually')
    output = generate(source, latest['checksum'], root)
    adopted = [p for p in GENERATED if output[p] != (root / p).read_bytes()]
    print('Generated changes:', adopted)
    print('Dependency declarations changed:', bool({'Cargo.toml', 'Cargo.lock'} & changed))
    print('License unchanged. Local Cargo.toml and Cargo.lock retained.')
    print(f"Compare https://github.com/{REPO}/compare/{lock['adopted']['sha']}...{sha}")
    print('Check network targets, algorithm and security fixes before merging.')
    if adopted:
        lock['adopted'] = latest
        for p in GENERATED:
            (root / p).write_bytes(output[p])
            lock['files'][p] = digest(output[p])
    lock['checked'] = latest
    (root / 'upstream.json').write_text(json.dumps(lock, indent=2) + '\n')


def main():
    args = argparse.ArgumentParser()
    args.add_argument('--source', type=Path, help='Local pristine tree for offline replay')
    args.add_argument('--check', action='store_true', help='Check stable releases, write candidate')
    args.add_argument('--local', action='store_true', help='Offline packaging integrity check')
    options = args.parse_args()
    lock = check_local()
    if options.local:
        return
    pin = lock['adopted']
    if options.source:
        old = {p.relative_to(options.source).as_posix(): p.read_bytes()
               for p in options.source.rglob('*') if p.is_file() and '.git' not in p.parts}
    else:
        if resolve(pin['tag']) != pin['sha']:
            raise ValueError('Pinned tag moved')
        old = fetch(pin['sha'])
    for p, data in generate(old, pin['checksum']).items():
        if data != (ROOT / p).read_bytes():
            raise ValueError('Non-reproducible ' + p)
    print('Reproduced', pin['tag'], pin['sha'])
    if not options.check:
        return
    versions = json.loads(subprocess.check_output([
        'gh', 'api', '--paginate', '--slurp', f'repos/{REPO}/releases?per_page=100']))
    def key(t):
        return tuple(map(int, TAG.fullmatch(t).groups()))
    tags = {r['tag_name'] for page in versions for r in page
            if not r['draft'] and not r['prerelease'] and TAG.fullmatch(r['tag_name'])}
    releases = []
    for tag in sorted(tags, key=key):
        if key(tag) > key(pin['tag']):
            sha = resolve(tag)
            source = fetch(sha)
            if tag == lock['checked']['tag'] and (sha != lock['checked']['sha'] or
                                                  fingerprint(source) != lock['checked']['checksum']):
                raise ValueError('Previously checked release changed')
            releases.append((tag, sha, source))
    propose(lock, old, releases)


if __name__ == '__main__':
    main()
