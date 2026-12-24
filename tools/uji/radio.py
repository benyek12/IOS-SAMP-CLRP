"""Radio tiruan untuk uji otomatis: /radio.aac mengalir terus seperti Icecast, /lagu.m4a berkas biasa (mendukung Range).

    python3 radio.py <port> <radio.aac> <lagu.m4a> <berkas-log>
"""
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port, aac, lagu, log = int(sys.argv[1]), open(sys.argv[2], "rb").read(), open(sys.argv[3], "rb").read(), sys.argv[4]


def catat(s):
    with open(log, "a") as f:
        f.write(f"{time.strftime('%H:%M:%S')} {s}\n")


class Radio(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        catat(f"minta {self.path} agen={self.headers.get('User-Agent')} rentang={self.headers.get('Range')}")
        mulai, n = time.time(), 0
        try:
            if self.path.startswith("/radio"):
                self.send_response(200)
                self.send_header("Content-Type", "audio/aac")
                self.send_header("icy-name", "Radio Uji CLRP")
                self.end_headers()
                laju = len(aac) / 10          # berkasnya 10 detik
                while time.time() - mulai < 120:
                    if n < laju * (time.time() - mulai + 4):
                        i = n % len(aac)
                        n += self.wfile.write(aac[i:i + 4096])
                    else:
                        time.sleep(0.05)
            elif self.path.startswith("/lagu"):
                r = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range") or "")
                a, b = (int(r[1]), int(r[2] or len(lagu) - 1)) if r else (0, len(lagu) - 1)
                b = min(b, len(lagu) - 1)
                self.send_response(206 if r else 200)
                self.send_header("Content-Type", "audio/mp4")
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(b - a + 1))
                if r:
                    self.send_header("Content-Range", f"bytes {a}-{b}/{len(lagu)}")
                self.end_headers()
                n = self.wfile.write(lagu[a:b + 1])
            else:
                self.send_error(404)
        except OSError:
            pass
        catat(f"selesai {self.path} {n} byte dalam {time.time() - mulai:.1f} detik")


ThreadingHTTPServer(("127.0.0.1", port), Radio).serve_forever()
