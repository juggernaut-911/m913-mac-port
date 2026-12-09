"""hwtest.py STAGE: waits for the mouse to wake, then
   change  -> full backup to dumps/pre-replay.txt, replay 1-change.json, dump dumps/after-change.txt
   restore -> replay 2-restore.json, dump dumps/after-restore.txt"""
import sys, time, os
from m913 import M913, pkt
import replay
PLANS = os.path.join(os.path.dirname(__file__), "..", "research", "ci", "replay-plans")
DUMPS = os.path.join(os.path.dirname(__file__), "..", "dumps")
REGIONS = [(0, 0xA0), (0xA0, 0x60), (0x100, 0x200), (0x300, 0x180 * 16)]

def dump(m, name):
    with open(os.path.join(DUMPS, name), "w") as f:
        for a, n in REGIONS:
            for off in range(0, n, 10):
                k = min(10, n - off); f.write("%04x %s\n" % (a + off, m.read_mem(a + off, k).hex()))
    print("dumped", name)

m = M913()
t = time.time()
while m.xfer(pkt(0x08, 0, 2), 400) is None:
    if time.time() - t > 600: print("mouse never woke"); sys.exit(2)
    time.sleep(0.5)
print("mouse awake after %.0f s" % (time.time() - t))
stage = sys.argv[1]
if stage == "change":
    dump(m, "pre-replay.txt")
    del m
    rc = replay.main(os.path.join(PLANS, "1-change.json"))
    dump(M913(), "after-change.txt"); sys.exit(rc)
else:
    del m
    rc = replay.main(os.path.join(PLANS, "2-restore.json"))
    dump(M913(), "after-restore.txt"); sys.exit(rc)
