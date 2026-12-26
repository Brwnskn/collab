"""Helps the Android test from outside the pretend phone: keeps the pictures it sends, and presses
Android's own Save button when that window shows, the way a person would."""
import re, subprocess, sys, threading, time, pathlib
from http.server import BaseHTTPRequestHandler, HTTPServer

out = pathlib.Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)


class Pictures(BaseHTTPRequestHandler):
    def do_POST(self):
        name = re.sub(r'[^\w.-]', '', self.path.rsplit('/', 1)[-1])
        (out / name).write_bytes(self.rfile.read(int(self.headers['content-length'])))
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


def adb(*args):
    return subprocess.run(['adb', *args], capture_output=True, timeout=60).stdout


def press_save():
    seen = ''
    tries = 0
    while True:
        time.sleep(3)
        try:
            if b'documentsui' not in adb('shell', 'dumpsys', 'window', 'windows'):
                tries = 0
                continue
            adb('shell', 'uiautomator', 'dump', '/sdcard/window.xml')
            page = adb('exec-out', 'cat', '/sdcard/window.xml').decode(errors='ignore')
            box = r'[^>]*?bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"'
            button = re.search(r'text="save"[^>]*?enabled="true"' + box, page, re.I)
            # Old Android opens on Recent, where nothing can be saved, so choose Downloads as a person would.
            step = button or re.search(r'text="Downloads"' + box, page) or re.search(r'content-desc="(?:Show roots|Open navigation drawer)"' + box, page)
            nodes = '\n'.join(' '.join(m) for m in re.findall(r'text="([^"]+)".*?enabled="(\w+)".*?bounds="(\S+)"', page))
            if nodes != seen:
                seen = nodes
                print('Android shows:\n' + nodes, flush=True)
            if step:
                if button and not (out / '8-save.png').exists():
                    (out / '8-save.png').write_bytes(adb('exec-out', 'screencap', '-p'))
                a, b, c, d = map(int, step.groups())
                adb('shell', 'input', 'tap', str((a + c) // 2), str((b + d) // 2))
                print('Pressed Save' if button else 'Looking for Downloads', flush=True)
                tries += bool(button)
                if tries == 8:
                    # Android's window is stuck. Keep what it says, then leave it, as a person would.
                    (out / '8-stuck.png').write_bytes(adb('exec-out', 'screencap', '-p'))
                    log = adb('logcat', '-d', '-t', '400').decode(errors='ignore').splitlines()
                    print('SAVE STUCK\n' + '\n'.join(x for x in log if re.search('document|provider|storage|media', x, re.I))[-5000:], flush=True)
                    for _ in range(3):
                        if b'documentsui' in adb('shell', 'dumpsys', 'window', 'windows'):
                            adb('shell', 'input', 'keyevent', '4')
                            time.sleep(1)
        except Exception as problem:
            print('Looking for Save:', problem, flush=True)


threading.Thread(target=press_save, daemon=True).start()
HTTPServer(('0.0.0.0', 9999), Pictures).serve_forever()
