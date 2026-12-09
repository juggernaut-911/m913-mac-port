"""snapdiff.py NAME BASE: dump 0x0000-0x00FF to dumps/NAME.txt and print bytes changed vs dumps/BASE.txt"""
import sys, os
from m913 import M913, pkt
from m913cli import load, DUMPS
name, base = sys.argv[1], sys.argv[2]
m = M913()
path = os.path.join(DUMPS, name + ".txt")
with open(path, "w") as f:
    for a in range(0, 0x100, 10):
        n = min(10, 0x100 - a)
        r = m.xfer(pkt(0x08, a, n), 1500)
        f.write("%04x %s\n" % (a, r[6:6 + n].hex() if r else "TIMEOUT"))
ma, mb = load(os.path.join(DUMPS, base + ".txt")), load(path)
print(" ".join("%04x:%02x>%02x" % (a, ma.get(a, 0), mb[a]) for a in sorted(mb) if a < 0x100 and ma.get(a) != mb[a]) or "no change")
