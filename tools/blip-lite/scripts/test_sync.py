import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from sync import ROOT, GENERATED, propose, generate, fingerprint, check_local, hashes


class Replay(unittest.TestCase):
    def test_replay(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'src').mkdir()
            (root / 'patches').mkdir()
            patch = root / 'patches/01.patch'
            patch.write_text('--- a/src/engine.rs\n+++ b/src/engine.rs\n@@ -1,2 +1,2 @@\n-fn original() {}\n+fn lite() {}\n fn shared() {}\n')
            shutil.copy(ROOT / 'LICENSE', root)
            old = {'src/engine.rs': b'fn original() {}\nfn shared() {}\n',
                   'src/bufferbloat.rs': b'fn measure() {}\n', 'LICENSE': (root / 'LICENSE').read_bytes()}
            with self.assertRaises(ValueError):
                generate(old, 'bad', root)
            for p, data in generate(old, fingerprint(old), root).items():
                (root / p).write_bytes(data)
            pin = dict(tag='v1.0.0', sha='a'*40, checksum=fingerprint(old))
            local = ['Cargo.toml', 'Cargo.lock', 'src/main.rs', 'src/routing.rs', 'src/quick.rs']
            for p in local:
                shutil.copy(ROOT / p, root / p)
            files = hashes(root, [*GENERATED, *local, 'LICENSE', 'patches/01.patch'])
            lock = dict(repo='picogeeks/blip', generated=list(GENERATED), files=files, checked=pin, adopted=pin)
            path = root / 'upstream.json'
            path.write_text(json.dumps(lock))
            propose(lock, old, [], root)
            propose(lock, old, [('v1.0.1', 'b'*40, dict(old, **{'src/tui.rs': b'ui'}))], root)
            self.assertEqual(check_local(root)['adopted'], pin)
            self.assertEqual(check_local(root)['checked']['tag'], 'v1.0.1')
            with self.assertRaises(subprocess.CalledProcessError):
                propose(lock, old, [('v1.0.2', 'c'*40, dict(old, **{GENERATED[0]: b'changed'}))], root)
            self.assertEqual(check_local(root)['adopted'], pin)
            new = dict(old, **{GENERATED[1]: b'fn measure_v2() {}\n'})
            for tag, tree in [('v1.0.3', new), ('v1.0.0', old)]:
                propose(lock, old if tree == new else new, [(tag, 'd'*40, tree)], root)
                self.assertEqual(check_local(root)['adopted']['tag'], tag)
                for _ in range(2):
                    for p, data in generate(tree, fingerprint(tree), root).items():
                        self.assertEqual((root / p).read_bytes(), data)


if __name__ == '__main__':
    unittest.main()
