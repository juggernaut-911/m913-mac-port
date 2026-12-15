# M913 Port

A native macOS app for the Redragon M913 Impact Elite: change what every button does, DPI levels, polling rate and lighting, plus a background remapper for the things the mouse cannot store (per-app profiles, app shortcuts, text, media keys, timed macros).

## What is verified and what is not

Be clear-eyed about this before you write anything to the mouse.

| Part | Status |
|---|---|
| Receiver IDs, HID layout, which report carries config | **Verified on Windows** against your receiver |
| Frame format and checksum | **Verified on Windows** (the receiver answered status, handshake and mode commands) |
| Reading settings from the mouse | **Verified on Windows.** Once the mouse woke, its whole memory read back (`dumps/mem-20261209-120703.txt`) |
| Button table, combo keys, DPI levels and colours | **Verified against your mouse's real memory.** Every checksum passes, your side-button combos decode, and a unit test re-encodes them byte for byte |
| Every option in the Windows app | **Checked one by one on 9 December 2026.** Each was changed in the Redragon app, the mouse's memory was read back, and the Mac app was made to write the same bytes (see `PROTOCOL.md` and `WindowsAppCaptureTests.swift`) |
| Button functions | Mouse buttons, Three click, Fire key (speed and times), DPI loop, polling rate switch, RGB on/off, key combinations, all 18 multimedia keys, Disable, and Macro with its three repeat modes |
| Onboard macros | Format decoded from your "ValheimHeal" macro. A button can run one from the mouse itself; Mac macros made of keys and waits can be copied into the mouse |
| Polling rate | Confirmed: 125, 250, 500, 1000 Hz |
| Lighting | Confirmed: Off, Steady, Respiration, Neon; colour; brightness (Steady); speed 1 to 5 |
| DPI | Five levels with colours; levels turn off from the top, as in the Windows app |
| Second onboard profile | Not offered by the Windows app for this mouse. The app does per-app profiles in software instead |
| The macOS app | **Built and launched on GitHub's Mac (macOS 15)** on every push: 16 tests pass, the app starts, and every tab is screenshotted with your real settings loaded |
| The Mac app's writes | **Proven on your mouse.** The exact frames the Mac code builds were replayed from Windows (`tools/replay.py`): an edit (Neon, Calculator on side 12, macro on the fire button, Command+C, 1000 Hz) read back byte for byte and you saw it work; "Restore first backup" then put the memory back exactly as it was |
| Still needs a real Mac with the mouse | macOS finding the receiver over IOKit, the permission prompts, and the remapper (exclusive grab of the side-button keys, per-app profiles, sending keys and macros) |

Safety nets in the app:

* It reads the mouse and saves a one-time backup (`~/Library/Application Support/M913Port/factory-backup.json`) before its first write. Overview has "Restore first backup".
* Every write is read back and compared.
* It warns if you take left click off the left button.

## Install (no build needed)

Every push to main builds an installer and publishes it as the **latest** release
(Releases, on the right of the repo page). Download `M913-Port.dmg`, open it and drag
the app onto Applications. The app is not notarised, so on first launch go to System
Settings > Privacy & Security and click **Open Anyway**.

## Build and install (on the Mac)

Needs macOS 13 or later and Xcode 15+ (or the Xcode command line tools).

```bash
cd "Mouse Port/mac"
swift test                      # protocol unit tests
bash scripts/build_app.sh       # builds "build/M913 Port.app", signed ad hoc
bash scripts/make_dmg.sh        # optional: build/M913-Port.dmg installer
cp -R "build/M913 Port.app" /Applications/
open "/Applications/M913 Port.app"
```

Or open `mac/Package.swift` in Xcode and press Run.

First launch:

1. Plug the receiver into the Mac and switch the mouse on.
2. Grant **Input Monitoring** when asked (System Settings, Privacy and Security). The app needs it to talk to the receiver and to read the side buttons. Quit and reopen the app after granting.
3. Grant **Accessibility** from the Overview tab. The remapper needs it to send keys, clicks and macros.
4. Overview, "Read settings from mouse". If it times out, move the mouse and try again.

Builds from 0.2.1 on keep their permissions across updates. If you came from 0.2.0 or earlier and the app stops seeing the mouse, use "Reset permissions" in Overview (or `tccutil reset ListenEvent local.mouseport.m913` and `tccutil reset Accessibility local.mouseport.m913`) and grant both again.

## How it works

**Onboard settings** (Buttons, DPI and polling, Lighting tabs) are written into the mouse over the receiver's vendor HID report. They stay in the mouse and work on any computer.

**The remapper** (Buttons tab, right-hand column; Macros; App profiles) runs in the app. The M913's side buttons type keys (1 to 9, 0, minus, equals by default) through a keyboard on the receiver. With the remapper on, the app opens that receiver exclusively, so those keys reach only the app, and it does whatever the active profile says. Unbound buttons pass through unchanged. Profiles switch automatically with the app in front.

Your side buttons are set (on Windows) to Space, arrows and Ctrl or Shift + arrow combos, so several of them reach the Mac as the same key. **Buttons, "Make side buttons remappable"** fixes that: it gives each side button its own key (F13 to F24) in the mouse and recreates what it did before in the Default profile, so you can then change any of them per app. The catch: that setting lives in the mouse, so on a Windows PC without this app those buttons would send F13 to F24. **Learn** next to each button identifies a button by pressing it.

"Also remap back, forward and wheel click" uses a system event tap. macOS does not say which mouse an event came from, so those bindings apply to every mouse attached. Left and right click are never changed in software.

## Folder

| Path | What |
|---|---|
| `mac/` | Swift package: `M913Kit` (protocol, memory map, IOKit device) and `M913Port` (SwiftUI app and remapper) |
| `mac/Tests/` | Unit tests built from real captured frames |
| `.github/workflows/build.yml` | GitHub Actions build on a macOS runner; the built app is attached to each run |
| `tools/` | Python (hidapi) tools for Windows: status check, memory dump, dump diff. Read-only |
| `PROTOCOL.md` | Protocol notes with a trust label on every fact |
| `research/mouse_m908/` | Local clone of the reference project, for reading only (not committed) |

## Licence

GPL-3.0, because the DPI table and several protocol facts come from [dokutan/mouse_m908](https://github.com/dokutan/mouse_m908) (GPL-3.0).
