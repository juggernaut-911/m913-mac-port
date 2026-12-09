# Redragon M913 configuration protocol

Working notes for the M913 Impact Elite (receiver `25A7:FA07` "Compx 2.4G Wireless Receiver", cable `25A7:FA08`).

Trust labels used below:

| Label | Meaning |
|---|---|
| **W** | Seen on this Windows PC (Synthwave) against the real receiver, 9 December 2026 |
| **R** | From the open-source [dokutan/mouse_m908](https://github.com/dokutan/mouse_m908) project (captured USB packets and its read decoder) |
| **O** | From log strings inside the official Redragon software (`OemDrv.exe`, installed in `C:\Program Files (x86)\Redragon M913`) |
| **?** | Inferred; confirm with the Lab tab or `tools/m913cli.py diff` before relying on it |

## Transport (W)

The receiver has two USB interfaces. Windows splits interface 1 into seven HID collections; macOS shows it as one HID device.

| Interface 1 collection | Report ID | Purpose |
|---|---|---|
| Keyboard (page 0x01, usage 0x06) | 1 | Side buttons type through this |
| Vendor 0xFF03 | 2 | Unknown input |
| Generic Desktop 0x80 (system control) | 3 | Power keys |
| Consumer 0x0C | 5 | Media keys |
| Vendor 0xFF04 | 6 | 7 byte feature report, reads back `06 00 02 64 64 64 b0 89 24` |
| **Vendor 0xFF02** | **8** | **16 byte feature report: config requests go out here** |
| **Vendor 0xFF01** | **9** | **16 byte input report: config replies come back here** |

Raw report descriptors (from Windows):

```
0xFF02  0602ff0902a10185080902150026ff0075089510b102c0
0xFF01  0601ff0900a10185090900150026ff00750895108102c0
0xFF04  0604ff0902a10185060902150026ff0075089507b102c0
KBD     05010906a1018501050719e029e715002501750195088102190029ff150026ff00750895068100c0
```

## Frame (W)

17 bytes including the report ID:

```
[0] 08 (request) / 09 (reply)
[1] command
[2] 00
[3] address high
[4] address low
[5] length (max 10)
[6..15] data
[16] 0x55 - sum(bytes 0..15), mod 256
```

## Commands

| Cmd | Name | What happens | Trust |
|---|---|---|---|
| 0x01 | handshake | Request data `34 2e 4c 57`, reply data `67 a8 3b 90` | W |
| 0x02 | mode | Request data `01`, reply echoes `01 01` | W (meaning ?) |
| 0x03 | status | Reply byte 5 = `01` | W (meaning ?) |
| 0x04 | finish | Ends a session; reply byte 6 = battery in tens of percent. This PC got `09 04 00 00 00 02 08 00 ...`, i.e. 80% | W (reply), R (meaning) |
| 0x07 | write memory | Writes up to 10 bytes | R |
| 0x08 | read memory | Reads up to 10 bytes. Answered once the mouse woke; a full dump is in `dumps/mem-20261209-120703.txt` | W |

## Stored values (R, confirmed by the W dump)

Every stored field carries its own checksum: the last byte is `0x55 - sum(other bytes)`.
A one-byte value is stored as a pair `[v, 0x55 - v]`. Every pair, DPI slot, colour, button entry and combo block in the real dump passes this check.

## Memory map

"W dump" = seen in the memory read from Rameel's mouse on 9 December 2026.

| Address | Size | Content | In the dump | Trust |
|---|---|---|---|---|
| 0x0000 | 2 | Polling rate: 1 = 1000 Hz, 2 = 500, 4 = 250, 8 = 125 | `08 4d` (the Windows app shows 125 Hz) | W |
| 0x0002 | 2 | Number of enabled DPI levels. The Windows app shows 5 levels and only turns them off from the top | 5 | W |
| 0x0004 | 2 | Active DPI level (0 based) | 0 | W dump |
| 0x000C | 4 x 8 | DPI slots `[x code, y code, 00, chk]`; codes in `DPITable.swift` | 1000, 2000, 4000, 8000, 16000, then 16000 x 3 | W dump |
| 0x002C | 4 x 8 | DPI colours `[r, g, b, chk]` | red, blue, green, yellow, (255,85,125), ... | W dump |
| 0x004C | 2 | "DpiRGB" flag per the official software | 0 | W dump, O |
| 0x004E | 2 | Unknown | 0x80 | W dump |
| 0x0050 | 2 | Unknown | 3 | W dump |
| 0x0054 | 4 | Lighting colour `[r, g, b, chk]` | blue | W |
| 0x0058 | 2 | Lighting mode: 0 Off, 1 Steady, 2 Respiration, 3 Neon | 2 | W |
| 0x005A | 2 | Brightness 1 to 255 (Steady only) | 0x80 | W |
| 0x005C | 2 | Effect speed 1 (slow) to 5 (fast), Respiration and Neon | 3 | W |
| 0x0060 | 4 x 16 | Button table | see below | W dump |
| 0x00A0 | 10 | Unknown ("MainRGB" per the official software) | `04 ff 00 00 13 ff 40 00 55 ff` | W dump, O |
| 0x0100 | 0x20 x 16 | Keyboard combo block per button | see below | W dump |
| 0x0300 | 0x180 x 16 | Macro slots, one per button (slot = button table index) | "ValheimHeal" in slot 2 (0x0480) | W |

Button table order: side 1 to 6, right, left, side 7, side 8, middle, fire, side 9 to 12.

Button entry `[type, a, b, chk]`:

| Type | a, b | Action |
|---|---|---|
| 00 | 00 00 | Disabled |
| 01 | mask, 00 | Mouse buttons: 01 left, 02 right, 04 middle, 08 back, 10 forward |
| 02 | 01 / 02 / 03 | DPI cycle / up / down |
| 04 | speed, times | Fire key: speed 3 to 255 (smaller is faster), times 0 to 3. "Three click" is `32 03` |
| 05 | 00 00 | Keyboard key, combo or multimedia key, see the combo block |
| 06 | slot, repeat | Run onboard macro. repeat: N = cycle N times, FE = until the key is released, FF = until any key is pressed |
| 07 | 00 00 | Polling rate cycle |
| 08 | 00 00 | RGB on/off |
| 09 | 00 00 | Profile switch (from mouse_m908; the Windows app for the M913 does not offer it) |

Combo block: `[n, (flags, code, 00) x n, chk]`, flags `0x80` press, `0x40` release, low bit `1` for an ordinary key (code = HID usage) and `0` for a modifier (code = modifier bit mask). Order for a combo: modifiers down, key down, modifiers up, key up (confirmed by the Alt+Tab block in the dump).

Multimedia keys use the same block with flag bit `0x02` and a 16-bit consumer usage, low byte first: Play/Pause is `02 82 cd 00 42 cd 00 f5`, Calculator is `02 82 92 01 42 92 01 69` (W).

Your side buttons, as read from the mouse:

| Side | Sends | Side | Sends |
|---|---|---|---|
| 1 | Space | 7 | Ctrl + Left |
| 2 | Left | 8 | Shift + Left |
| 3 | Up | 9 | P |
| 4 | Alt + Tab | 10 | Ctrl + Right |
| 5 | Right | 11 | Shift + Right |
| 6 | Down | 12 | N |

Left, right, wheel click and the fire button are on their defaults.

## Macro slot (W dump)

```
+0x00        name length in bytes
+0x01..0x1E  name, UTF-16LE (15 characters max)
+0x1F        event count n
+0x20        n events x 5 bytes: [flags, code, d0, d1, d2]
+0x20+5n     checksum = 0x55 - sum(count byte and all event bytes)
```

Flags and codes are as in the combo blocks. Every event in the dump ended `00 00 03`, read as a delay after the event (unit unconfirmed). "ValheimHeal" is F5, H, E, A, L, Enter, F5.

## How these were confirmed (9 December 2026)

Each option was changed once in the official Windows app (driver 3.1) and the mouse's memory was read back and diffed (`tools/snapdiff.py`, snapshots in `dumps/`). Afterwards everything was set back and settings memory 0x00 to 0xFF matched the original dump byte for byte. Two leftovers stay in otherwise unused areas: a Calculator block at 0x0260 (button 16's combo block, ignored while that button is the fire key) and a copy of ValheimHeal in slot 12 (0x1380).

When a macro is assigned, the Windows app copies it into the slot with the button's own index and writes `[06, slot, repeat]`. The Mac app does the same.

## Still unknown

* Second onboard profile (the mode switch underneath). The Windows app has no profile switching for this mouse either.
* 0x004E, 0x0050 and 0x00A0. None of the Windows app's options changed them.
* Macro event delay unit (every recorded event ends `00 00 03`).

The Lab tab in the Mac app and `tools/m913cli.py dump` / `diff` close these gaps: change one thing in the Windows app, dump, diff.
