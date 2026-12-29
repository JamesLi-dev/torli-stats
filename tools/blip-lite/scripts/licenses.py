"""Bundle selected MIT and Unicode notices for the locked Darwin dependency graph."""
import json
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
metadata = subprocess.check_output([
    'cargo', 'metadata', '--locked', '--format-version', '1',
    '--filter-platform', 'aarch64-apple-darwin',
], cwd=root)
notices = {}
for p in sorted(json.loads(metadata)['packages'], key=lambda p: p['name']):
    if not p['source']:
        continue
    folder = Path(p['manifest_path']).parent
    license = p['license']
    files = []
    if 'MIT' in license:
        files.append('LICENSE-MIT' if (folder / 'LICENSE-MIT').exists() else 'LICENSE')
    if 'Unicode-3.0' in license:
        files.append('LICENSE-UNICODE' if (folder / 'LICENSE-UNICODE').exists() else 'LICENSE')
    if not files or (' AND ' in license and p['name'] != 'unicode-ident'):
        raise SystemExit('Review license of ' + p['name'])
    for file in files:
        text = (folder / file).read_text().strip()
        notices.setdefault(text, []).append(p['name'] + ' ' + p['version'])
Path(sys.argv[1]).write_text(''.join(', '.join(packages) + '\n\n' + text + '\n\n'
                                  for text, packages in notices.items()))
