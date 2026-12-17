#!/usr/bin/env python3
"""Tiny HTTP upload server for receiving MTD partition dumps from the router.

Handles PUT/POST raw bodies with Content-Length or Transfer-Encoding: chunked.
Saves files under ./dump/<name>.
"""
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
import os, re, sys

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dump")
os.makedirs(OUT, exist_ok=True)
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18080


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, fmt, *args):
        print("SERVER", fmt % args, flush=True)

    def do_PUT(self):
        self._receive()

    def do_POST(self):
        self._receive()

    def _receive(self):
        name = os.path.basename(self.path.split("?")[0].strip("/")) or "upload.bin"
        if not re.fullmatch(r"[A-Za-z0-9._-]+", name):
            self.send_error(400, "bad name")
            return
        dest = os.path.join(OUT, name)
        total = 0
        te = (self.headers.get("Transfer-Encoding") or "").lower()
        try:
            with open(dest, "wb") as f:
                if "chunked" in te:
                    while True:
                        line = self.rfile.readline(4096).strip()
                        if not line:
                            continue
                        size = int(line.split(b";")[0], 16)
                        if size == 0:
                            # consume trailers until blank line
                            while self.rfile.readline(4096).strip():
                                pass
                            break
                        rem = size
                        while rem > 0:
                            chunk = self.rfile.read(min(1 << 16, rem))
                            if not chunk:
                                break
                            f.write(chunk)
                            total += len(chunk)
                            rem -= len(chunk)
                        self.rfile.read(2)  # CRLF after chunk
                else:
                    n = int(self.headers.get("Content-Length") or 0)
                    rem = n
                    while rem > 0:
                        chunk = self.rfile.read(min(1 << 16, rem))
                        if not chunk:
                            break
                        f.write(chunk)
                        total += len(chunk)
                        rem -= len(chunk)
                    if n == 0:
                        # read until EOF (curl -T from pipe without length)
                        while True:
                            chunk = self.rfile.read(1 << 16)
                            if not chunk:
                                break
                            f.write(chunk)
                            total += len(chunk)
            print("RECEIVED", name, total, flush=True)
            body = ("OK %s %d\n" % (name, total)).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except Exception as e:
            print("ERR", name, repr(e), flush=True)
            self.send_error(500, str(e))


if __name__ == "__main__":
    print("listening on 0.0.0.0:%d -> %s" % (PORT, OUT), flush=True)
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
