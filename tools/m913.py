"""Minimal M913 config-protocol client for Windows (hidapi). Read-only helpers unless write() is called explicitly."""
import hid, time
VID, PIDS = 0x25a7, (0xfa07, 0xfa08)

def checksum(b):
    return (0x55 - sum(b[:16])) & 0xff

def pkt(cmd, addr=0, length=0, data=b""):
    b = bytearray(17)
    b[0] = 0x08; b[1] = cmd; b[3] = (addr >> 8) & 0xff; b[4] = addr & 0xff; b[5] = length
    b[6:6+len(data)] = data
    b[16] = checksum(b)
    return bytes(b)

class M913:
    def __init__(self):
        out = inp = None
        for d in hid.enumerate(VID, 0):
            if d['product_id'] not in PIDS: continue
            if d['usage_page'] == 0xff02: out = d['path']
            if d['usage_page'] == 0xff01: inp = d['path']
        if not out or not inp: raise RuntimeError("M913 config interfaces not found")
        self.o = hid.device(); self.o.open_path(out)
        self.i = hid.device(); self.i.open_path(inp)
        self.i.set_nonblocking(1)
        while self.i.read(64): pass   # drain

    def xfer(self, p, timeout=500):
        self.o.send_feature_report(p)
        t = time.time()
        while time.time() - t < timeout / 1000:
            r = self.i.read(64)
            # Only accept the reply to THIS request (same command and address):
            # every open handle sees every reply, including ones meant for other tools.
            if r and len(r) >= 6 and r[1] == p[1] and r[3] == p[3] and r[4] == p[4]:
                return bytes(r)
            time.sleep(0.002)
        return None

    def read_mem(self, addr, length):
        """Read `length` bytes starting at addr, in 10-byte chunks."""
        out = bytearray()
        while length > 0:
            n = min(10, length)
            r = None
            for _ in range(4):
                r = self.xfer(pkt(0x08, addr, n))
                if r is not None: break
                self.retries = getattr(self, "retries", 0) + 1
            if r is None: raise IOError("timeout at %04x" % addr)
            out += r[6:6+n]
            addr += n; length -= n
        return bytes(out)

if __name__ == "__main__":
    m = M913()
    for p in [pkt(0x03), pkt(0x08, 0, 10), pkt(0x08, 0x0004, 2)]:
        print(p.hex(), "->", (m.xfer(p) or b"").hex())
