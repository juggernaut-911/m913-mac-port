"""Windows helper for checking the M913 protocol before trusting the Mac app.

    python m913cli.py status                 handshake with the receiver (works with the mouse asleep)
    python m913cli.py dump [name]            read config memory to ../dumps/<name>.txt (mouse must be awake)
    python m913cli.py diff a b               show bytes that differ between two dumps

Workflow for confirming an unknown setting: dump, change ONE thing in the official
Redragon software or with the mouse's own buttons, dump again, diff.
Nothing here writes to the mouse.
"""
import os, sys, time
from m913 import M913, pkt

DUMPS = os.path.join(os.path.dirname(__file__), "..", "dumps")
REGIONS = [(0x0000, 0x0100), (0x0100, 0x0200), (0x0300, 0x0300)]


def status():
    m = M913()
    for name, p in [("status", pkt(0x03)), ("handshake", pkt(0x01, 0, 4, bytes([0x34, 0x2E, 0x4C, 0x57])))]:
        r = m.xfer(p, 1500)
        print(f"{name:10s} -> {r.hex(' ') if r else 'no reply'}")
    r = m.xfer(pkt(0x08, 0, 10), 1500)
    print("mouse      ->", "awake, memory reads work" if r else "no reply to memory read (asleep or switched off?)")


def dump(name=None):
    m = M913()
    name = name or time.strftime("mem-%Y%m%d-%H%M%S")
    os.makedirs(DUMPS, exist_ok=True)
    path = os.path.join(DUMPS, name + ".txt")
    m.xfer(pkt(0x03), 1500)
    m.xfer(pkt(0x01, 0, 4, bytes([0x34, 0x2E, 0x4C, 0x57])), 1500)
    with open(path, "w") as f:
        for start, ln in REGIONS:
            for a in range(start, start + ln, 10):
                n = min(10, start + ln - a)
                r = m.xfer(pkt(0x08, a, n), 1500)
                f.write("%04x %s\n" % (a, r[6:6 + n].hex() if r else "TIMEOUT"))
        r = m.xfer(pkt(0x04), 1500)
        f.write("cmd04 %s\n" % (r.hex() if r else "TIMEOUT"))
    print("wrote", path)


def load(path):
    mem = {}
    for line in open(path):
        a, data = line.split()
        if a == "cmd04" or data == "TIMEOUT":
            continue
        base = int(a, 16)
        for i in range(0, len(data), 2):
            mem[base + i // 2] = int(data[i:i + 2], 16)
    return mem


def diff(a, b):
    ma, mb = load(a), load(b)
    for addr in sorted(set(ma) | set(mb)):
        if ma.get(addr) != mb.get(addr):
            print("%04x  %s -> %s" % (addr, "%02x" % ma[addr] if addr in ma else "--", "%02x" % mb[addr] if addr in mb else "--"))


def peek(*specs):
    """peek 0060:40 02e0:20 ... -> hex of each region"""
    m = M913()
    for spec in specs:
        a, n = spec.split(":")
        a = int(a, 16); n = int(n, 16)
        out = bytearray()
        for off in range(0, n, 10):
            k = min(10, n - off)
            r = m.xfer(pkt(0x08, a + off, k), 1500)
            out += r[6:6 + k] if r else bytes([0xEE]) * k
        print("%04x %s" % (a, out.hex(" ")))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    {"status": lambda: status(), "dump": lambda: dump(*sys.argv[2:3]), "diff": lambda: diff(*sys.argv[2:4]), "peek": lambda: peek(*sys.argv[2:])}[cmd]()
