import hid, sys, time
VID, PID = 0x25a7, 0xfa07

def pkt(cmd, addr=0, length=0, data=b""):
    b = bytearray(17)
    b[0] = 0x08; b[1] = cmd; b[3] = (addr >> 8) & 0xff; b[4] = addr & 0xff; b[5] = length
    b[6:6+len(data)] = data
    b[16] = (0x55 - sum(b[:16])) & 0xff
    return bytes(b)

for d in hid.enumerate(VID, PID):
    if d['interface_number'] != 1: continue
    print("== usage_page %#x usage %#x" % (d['usage_page'], d['usage']))
    h = hid.device()
    try:
        h.open_path(d['path'])
    except Exception as e:
        print("  open failed", e); continue
    try:
        rd = h.get_report_descriptor() if hasattr(h, 'get_report_descriptor') else None
        if rd: print("  desc", bytes(rd).hex())
    except Exception as e:
        print("  desc err", e)
    try:
        n = h.send_feature_report(pkt(0x08, 0x0000, 0x0a))
        print("  feature sent", n)
        h.set_nonblocking(0)
        r = h.read(64, 500)
        print("  read", bytes(r).hex() if r else r)
    except Exception as e:
        print("  send err", e)
    h.close()
