"""Offline engine acceptance. Only the disposable build can address loopback."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import shutil
import socketserver
import subprocess
import sys
import tempfile
import threading
import time

from sync import ROOT, check_local


class Edge(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        pass

    def handle(self):
        try:
            super().handle()
        except (ConnectionResetError, BrokenPipeError):
            # Unselected keep-alive connections close on helper exit.
            self.close_connection = True

    def transfer(self, n, upload):
        while n > 0:
            size = min(n, 65536)
            if self.server.rate:
                # Reserve a slot on the shared link, then wait without blocking
                # other streams. Allow up to one sample of scheduler catch-up.
                with self.server.pace:
                    now = time.monotonic()
                    start = max(self.server.deadlines.get(upload, now), now - 0.1)
                    deadline = start + size * 8 / self.server.rate / 1e6
                    self.server.deadlines[upload] = deadline
                delay = deadline - time.monotonic()
                if delay > 0:
                    time.sleep(delay)
            if upload:
                if not self.rfile.read(size):
                    return
            else:
                try:
                    self.wfile.write(bytes(size))
                except ConnectionError:  # expected when the measurement window closes
                    self.close_connection = True
                    return
            n -= size

    def check_headers(self):
        if self.path.startswith('/__'):
            assert self.headers.get('Origin') and self.headers.get('Referer')
        elif self.headers.get('Origin') or self.headers.get('Referer'):
            self.server.unexpected.append('cross-origin headers')

    def do_GET(self):
        self.check_headers()
        case = self.server.case
        cf = re.fullmatch(r'/__down\?bytes=(\d+)', self.path)
        probe = re.fullmatch(r'/(tokyo|ams)/empty.php', self.path)
        libre = re.fullmatch(r'/(tokyo|ams)/garbage.php\?ckSize=([1-9]\d*)&r=\d+', self.path)
        status = 200
        if case in ('outlier', 'late-slowdown', 'all-slow') and (probe or cf and cf[1] == '0'):
            key = 'cf' if cf else probe[1]
            with self.server.lock:
                n = self.server.probes.get(key, 0) + 1
                self.server.probes[key] = n
            if case == 'all-slow':
                time.sleep({'cf': 0.33, 'tokyo': 0.39, 'ams': 0.41}[key])
            elif key == 'cf':
                if (case == 'outlier' and n == 2) or (case == 'late-slowdown' and n > 6):
                    time.sleep(0.36)
            else:
                time.sleep(0.045 if key == 'tokyo' else 0.07)
            count = 0
        elif cf:
            if case == 'slow-primary':
                time.sleep(0.12)
            elif case and case not in ('redirect', 'outlier', 'all-slow'):
                return self.send_error(403)
            count = int(cf[1])
        elif probe:
            if case in ('singapore', 'bad-range'):
                return self.send_error(403)
            if probe[1] == 'ams':
                time.sleep(0.075)
            count = 0
        elif libre:
            count = int(libre[2]) * 1048576
        elif self.path == '/1GB.bin' and re.fullmatch('bytes=0-[0-9]+', self.headers.get('Range', '')):
            count = int(self.headers['Range'].split('-')[1]) + 1
            status = 206
        else:
            self.server.unexpected.append(self.path)
            return self.send_error(404)
        if count > 1:
            with self.server.lock:
                self.server.down += count
        if case == 'ams' and libre and libre[1] == 'tokyo':
            self.server.failed_download = True
            return self.send_error(403)
        self.send_response(302 if case == 'redirect' else status)
        if case == 'redirect':
            self.send_header('Location', '/unexpected')
        if status == 206:
            end = count if case == 'bad-range' else count - 1
            self.send_header('Content-Range', f'bytes 0-{end}/1073741824')
        self.send_header('Content-Type', 'application/octet-stream' if count else 'text/html')
        self.send_header('Content-Length', str(count))
        self.end_headers()
        self.transfer(count, False)

    def do_POST(self):
        self.check_headers()
        if self.path not in ('/__up', '/tokyo/empty.php', '/ams/empty.php'):
            self.server.unexpected.append(self.path)
            return self.send_error(404)
        size = int(self.headers['Content-Length'])
        with self.server.lock:
            self.server.up += size
        self.transfer(size, True)
        self.send_response(200)
        body = b'<html>Denied</html>' if self.server.case == 'upload-blocked' else b''
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Stun(socketserver.BaseRequestHandler):
    def handle(self):
        data, sock = self.request
        self.server.count += 1
        sock.sendto(b'\x01\x01' + data[2:], self.client_address)


def serve(server):
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_address[1]


def smoke(tmp):
    http = ThreadingHTTPServer(('127.0.0.1', 0), Edge)
    http.lock, http.pace = threading.Lock(), threading.Lock()
    http.unexpected, http.case, http.rate = [], None, 0
    udp = socketserver.UDPServer(('127.0.0.1', 0), Stun)
    udp.count = 0
    shutil.copytree(ROOT / 'src', tmp / 'src')
    for name in ['Cargo.toml', 'Cargo.lock']:
        shutil.copy(ROOT / name, tmp)
    engine = tmp / 'src/engine.rs'
    main = tmp / 'src/main.rs'
    local = f'http://127.0.0.1:{serve(http)}'
    routes = tmp / 'src/routing.rs'
    routes.write_text(routes.read_text()
                      .replace('https://librespeed.a573.net/backend', local + '/tokyo')
                      .replace('https://ams.speedtest.clouvider.net/backend', local + '/ams')
                      .replace('https://sin-speed.hetzner.com/1GB.bin', local + '/1GB.bin'))
    assert 'https://' not in routes.read_text()
    engine.write_text(engine.read_text().replace('https://speed.cloudflare.com',
                      local).replace('stun.cloudflare.com:3478',
                      f'127.0.0.1:{serve(udp)}'))
    main.write_text(main.read_text().replace('.https_only(true)', '.https_only(false)'))
    assert 'cloudflare.com' not in engine.read_text()
    subprocess.run(['cargo', 'build', '--offline', '--locked', '--release', '--quiet'], cwd=tmp,
                   check=True, env=dict(os.environ, CARGO_TARGET_DIR=str(tmp / 'target')))
    exe = tmp / 'target/release/torli-blip'
    home = tmp / 'empty'
    home.mkdir()
    env = {'HOME': str(home), 'BLIP_CONFIG': '/invalid', 'HTTPS_PROXY': 'http://127.0.0.1:1'}
    job = 'abcd' * 8

    def run(args, status=0):
        http.down = http.up = 0
        http.deadlines = {}
        p = subprocess.run([exe, *args.split()], cwd=home, env=env, timeout=35, capture_output=True)
        events = [json.loads(line) for line in p.stdout.splitlines()]
        assert p.returncode == status, (p.returncode, events[-1:], p.stderr)
        assert events and all(e['version'] == 1 and e['id'] == 'standalone' for e in events)
        assert all(e['event'] == 'sample' for e in events[:-1])
        assert events[-1]['event'] == ('error' if status else 'result')
        assert not http.unexpected and not list(home.iterdir())
        assert http.down <= 250000000 and http.up <= 50000000
        if status:
            return events[-1]['code']
        r = events[-1]['result']
        assert r['down_mbps'] > 0 and r['ping_ms'] >= 0
        print(args, 'payload', http.down, http.up, 'Mbps', r['down_mbps'], r['up_mbps'],
              'timings', r['timings'])
        return r

    assert run('--invalid', 2) == 'arguments'
    http.case = 'redirect'
    assert run('--quick', 1) == 'network'
    http.case = 'bad-range'
    assert run('--quick', 1) == 'network'
    for case, expected in [('tokyo', 'libre-tokyo'), ('ams', 'libre-amsterdam'),
                           ('slow-primary', 'libre-tokyo'),
                           ('upload-blocked', 'libre-tokyo'), ('singapore', 'hetzner-sin')]:
        http.case = case
        http.failed_download = False
        r = run('--quick')
        print(case, r['node'])
        assert r['node'] == expected and not udp.count
        assert http.failed_download == (case == 'ams')
        partial = case in ('singapore', 'upload-blocked')
        assert r['download_only'] == partial and (r['up_mbps'] is None) == partial
        assert (http.up == 0) == (case == 'singapore')
    for case, expected in [('outlier', 'cloudflare'), ('late-slowdown', 'libre-tokyo'),
                           ('all-slow', 'cloudflare')]:
        http.case = case
        http.probes = {}
        r = run('--quick')
        print(case, r['node'], http.probes, r['ping_ms'])
        assert r['node'] == expected
        other = 6 if case == 'outlier' else 11
        assert http.probes == {'cf': 11, 'tokyo': other, 'ams': other}
        assert (r['ping_ms'] > 300) == (case == 'all-slow')
        assert r['jitter_ms'] >= 0
    http.case = None
    with subprocess.Popen([exe, '--id', job, '--quick'], cwd=home, env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as p:
        assert json.loads(p.stdout.readline())['id'] == job
        out, _ = p.communicate(b'x', timeout=4)
        assert p.returncode == 1 and json.loads(out.splitlines()[-1])['code'] == 'cancelled'
    r = run('--quick')
    assert r['node'] == 'cloudflare'
    assert http.up == 50000000 and http.down == 250000000 and r['up_mbps'] > 0 and udp.count == 0
    assert r['timings']['down_steady_secs'] < 0.5
    http.rate = 80
    r = run('--quick')
    assert 5 <= r['timings']['down_elapsed_s'] < 6.5
    assert 3 <= r['timings']['up_elapsed_s'] <= 5.2
    assert 45 < r['down_mbps'] < 110 and 40 < r['up_mbps'] < 110
    assert min(r['timings']['down_steady_secs'], r['timings']['up_steady_secs']) >= 0.5
    if '--swift' in sys.argv:
        http.case = 'tokyo'
        http.down = http.up = 0
        subprocess.run(['swift', 'test', '--filter', 'SpeedTest'], cwd=ROOT.parents[1], check=True,
                       env=dict(os.environ, TORLI_TEST_LOOPBACK_ENGINE=str(exe)))
        assert 0 < http.down <= 250000000 and 0 < http.up <= 50000000 and not udp.count
    http.case = None
    http.rate = 32
    r = run('--quick')
    assert 25 < r['down_mbps'] < 39 and 5 <= r['timings']['down_elapsed_s'] <= 8.2
    assert r['down_streams'] == 4 and 15 < r['actual_down_mb'] < 35
    http.rate = 480
    r = run('--quick')
    assert 350 < r['down_mbps'] < 600
    assert 245 < r['actual_down_mb'] <= 250 and 3 < r['timings']['down_elapsed_s'] < 5
    assert r['down_mbps'] <= r['down_peak_mbps'] < 625
    assert min(r['timings']['down_steady_secs'], r['timings']['up_steady_secs']) >= 0.5
    http.rate = 1000
    r = run('--quick')
    assert 800 < r['down_mbps'] < 1150 and r['timings']['down_steady_secs'] >= 0.5
    assert r['down_peak_mbps'] >= r['down_mbps'] and http.down == 250000000
    http.rate = 0
    r = run('--full 2 50 2 down')
    assert http.down == 50000000
    assert r['up_mbps'] is None and http.up == 0 and udp.count and r['loss_source'] == 'udp'
    http.shutdown()
    udp.shutdown()


def verify():
    check_local()
    code = '\n'.join((ROOT / 'src' / f).read_text() for f in ['main.rs', 'engine.rs', 'quick.rs', 'routing.rs', 'bufferbloat.rs'])
    assert not re.search(r'\b(?:fs|File|OpenOptions|Command|TcpStream|TcpListener)::|include!|env::(?:var|set_var)', code)
    assert '.https_only(true)' in code and '.redirects(0)' in code
    assert set(re.findall(r'[\w.-]+\.[a-z]+:\d{2,5}', code)) == {'stun.cloudflare.com:3478'}
    assert code.count('ag.get(PING)') == 2 and code.count('ag.post(UPLOAD)') == 1
    assert set(re.findall(r'https?://[^"]+', code)) == {
        'https://speed.cloudflare.com', 'https://speed.cloudflare.com/',
        'https://speed.cloudflare.com/__down?bytes=0', 'https://speed.cloudflare.com/__down',
        'https://speed.cloudflare.com/__up', 'https://librespeed.a573.net/backend',
        'https://ams.speedtest.clouvider.net/backend', 'https://sin-speed.hetzner.com/1GB.bin'}
    for cmd in ['cargo fmt --check', 'cargo test --locked --release', 'cargo build --locked --release']:
        subprocess.run(cmd.split(), cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory() as temp:
        tmp = Path(temp)
        exe = ROOT / 'target/release/torli-blip'
        subprocess.run(['lipo', exe, '-verify_arch', 'arm64'], check=True)
        subprocess.run(['codesign', '--verify', '--strict', exe], check=True)
        bundle = tmp / 'Helpers'
        bundle.mkdir()
        shutil.copy(exe, bundle)
        shutil.copy(ROOT / 'LICENSE', bundle)
        subprocess.run([sys.executable, ROOT / 'scripts/licenses.py', bundle / 'notices.txt'], check=True)
        archive = tmp / 'engine.zip'
        subprocess.run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', bundle, archive], check=True)
        size, zipped = exe.stat().st_size, archive.stat().st_size
        print('Release bytes:', size, 'delta vs prototype:', size - 705888,
              'ZIP with notices:', zipped, 'delta vs prototype:', zipped - 350024)
        if size > 1000000 or zipped > 500000:
            print('::warning::Review engine size before merging')
        smoke(tmp)


if __name__ == '__main__':
    verify()
