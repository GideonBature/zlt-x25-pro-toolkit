#!/usr/bin/env python3
"""Dump every MTD partition from the router to the local dump/ folder via our upload server."""
import re, sys, time, os, socket
from telnet_run import Telnet

HOST = os.environ.get("ZLT_HTTP_HOST", "192.168.1.100")
PORT = 18080
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dump")
os.makedirs(OUT, exist_ok=True)

def main():
    t = Telnet()
    out = t.cmd("cat /proc/mtd", 1).decode("utf-8", "replace")
    parts = []
    for line in out.splitlines():
        m = re.match(r"\s*(mtd\d+):\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s+\"(.+)\"", line)
        if m:
            dev, size, er, name = m.groups()
            parts.append((dev, int(size, 16), name.strip()))
    print("found %d partitions" % len(parts), flush=True)
    total = sum(s for _, s, _ in parts)
    print("total bytes", total, "= %.1f MiB" % (total / 1048576), flush=True)
    for i, (dev, size, name) in enumerate(parts):
        idx = dev[3:]
        fname = "mtd%s_%s.bin" % (idx, name)
        local = os.path.join(OUT, fname)
        if os.path.exists(local) and os.path.getsize(local) == size:
            print("skip existing", fname, flush=True)
            continue
        cmd = ("cat /dev/mtd%sro | curl -s --max-time 400 -T - "
               "http://%s:%d/%s; echo CURLRC=$?") % (idx, HOST, PORT, fname)
        t.s.sendall(cmd.encode() + b"\n")
        buf = b""
        t0 = time.time()
        # NOTE: the terminal echo of our command contains the literal "CURLRC=$?"
        # so wait for CURLRC=<digit> which only the shell verdict prints.
        while time.time() - t0 < 450 and not re.search(rb"CURLRC=[0-9]", buf):
            try:
                d = t.s.recv(65536)
                if not d:
                    break
                buf += d
            except socket.timeout:
                continue
        dt = time.time() - t0
        ok = bool(re.search(rb"CURLRC=0", buf))
        sz = os.path.getsize(local) if os.path.exists(local) else -1
        print("%3d/%3d %-30s size=%d/%d %s %.1fs" % (
            i + 1, len(parts), fname, sz, size, "OK" if ok and sz == size else "FAIL", dt), flush=True)
        if sz != size:
            print("MISMATCH", fname, sz, size, buf[-200:], flush=True)
    t.close()
    print("DONE", flush=True)

if __name__ == "__main__":
    main()
