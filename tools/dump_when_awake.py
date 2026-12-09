"""Poll the mouse with a harmless read; when it answers, dump config memory to dumps/."""
import time, os, sys
from m913 import M913, pkt
os.makedirs("../dumps", exist_ok=True)
m = M913()
deadline = time.time() + float(sys.argv[1] if len(sys.argv) > 1 else 1800)
while time.time() < deadline:
    r = m.xfer(pkt(0x08, 0, 10), 800)
    if r:
        print("awake", r.hex(), flush=True)
        regions = [(0x0000, 0x100), (0x0100, 0x200), (0x0300, 0x200)]
        stamp = time.strftime("%Y%m%d-%H%M%S")
        with open(f"../dumps/mem-{stamp}.txt", "w") as f:
            for start, ln in regions:
                for a in range(start, start + ln, 10):
                    n = min(10, start + ln - a)
                    rr = m.xfer(pkt(0x08, a, n), 800)
                    f.write("%04x %s\n" % (a, rr[6:6+n].hex() if rr else "TIMEOUT"))
            bat = m.xfer(pkt(0x04), 800)
            f.write("cmd04 %s\n" % (bat.hex() if bat else "TIMEOUT"))
        print("dumped", stamp, flush=True)
        break
    time.sleep(2)
else:
    print("never answered", flush=True)
