"""Keeps the pictures the Apple and Linux tests send. A name that starts with "screen-" means: photograph the whole screen now."""
import pathlib, re, subprocess, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

out, kind = pathlib.Path(sys.argv[1]), sys.argv[2]
out.mkdir(parents=True, exist_ok=True)


class Pictures(BaseHTTPRequestHandler):
    def do_POST(self):
        name = re.sub(r'[^\w.-]', '', self.path.rsplit('/', 1)[-1])
        body = self.rfile.read(int(self.headers.get('content-length') or 0))
        if name.startswith('screen-'):
            tool = {'mac': ['screencapture', '-x'], 'linux': ['import', '-window', 'root'],
                    'phone': ['xcrun', 'simctl', 'io', 'booted', 'screenshot']}[kind]
            subprocess.run([*tool, str(out / name)], timeout=60)
        else:
            (out / name).write_bytes(body)
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


HTTPServer(('127.0.0.1', 9999), Pictures).serve_forever()
