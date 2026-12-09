"""Replays a plan exported by the Mac app's FrameExportTests against the real mouse.

    python replay.py PLAN.json            send it
    python replay.py PLAN.json --dry      only print what would be sent

Every frame goes out exactly as the Swift code built it. Like M913Device on the Mac,
each frame must get a matching, checksum-valid reply, and every write is read back.
"""
import sys, json, time
from m913 import M913, pkt

def valid(r):
    return r is not None and len(r) >= 17 and r[0] == 0x09 and (0x55 - sum(r[:16])) & 0xff == r[16]

def main(path, dry=False):
    plan = json.load(open(path))
    frames = sum(len(s["send"]) for s in plan)
    print("%s: %d steps, %d frames" % (path, len(plan), frames))
    if dry:
        for s in plan: print("  %-28s %3d frame(s) %s" % (s["what"], len(s["send"]), s["send"][0][:34]))
        return 0
    m = M913()
    t0 = time.time()
    retries = 0
    for s in plan:
        for f in s["send"]:
            r = m.xfer(bytes.fromhex(f), 800)
            tries = 1
            while r is None and tries < 4:
                retries += 1; tries += 1
                r = m.xfer(bytes.fromhex(f), 800)
            if not valid(r):
                print("FAIL %s: no valid reply to %s (got %s)" % (s["what"], f, r.hex() if r else None)); return 1
        if s.get("expect"):
            want = bytes.fromhex(s["expect"])
            got = m.read_mem(s["address"], len(want))
            if got != want:
                bad = next(i for i in range(len(want)) if got[i] != want[i])
                print("FAIL %s: read-back differs at 0x%04x (%02x, wanted %02x)" % (s["what"], s["address"] + bad, got[bad], want[bad])); return 1
        print("  ok  %s" % s["what"])
    print("all %d steps ok in %.1f s; %d frame retries, %d read retries" % (len(plan), time.time() - t0, retries, getattr(m, "retries", 0)))
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1], "--dry" in sys.argv))
