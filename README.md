**Based on [platy's work](https://github.com/platy4/platys-long-range-luas).** This repo is a fork of his long range scripts.

<p align="center"><img src="img/header.gif" alt="Long Range Luas: telemetry screens for long range FPV. preflt, QFlght and recovr running side by side"></p>

This fork has a few changes:

- The take-off point is no longer set in mid-air after a radio restart
- The take-off point is no longer taken from an old position when you change the battery and start somewhere else
- If you start from another spot after a crash, the scripts notice the new battery and set a new take-off point
- After a crash, recovr keeps the last position and its QR code on screen until there is a new one
- After a landing near take-off, recovr clears the old position when you plug in a quad
- recovr remembers the last 3 crash positions. Press `ENTER` to see them, even after flying another quad
- recovr shows how old a position is or when it was saved
- The QR code holds plain coordinates instead of a Google Maps link

They were tested on a PC but not on a real radio. [More about the changes](#changes-in-this-fork)

**Use one, or all three.** Each script works on its own, but they're made to run together, well within the radio's Lua CPU and memory limits.

**All you need:** an ExpressLRS (CRSF) link, telemetry on in Betaflight or INAV (it is by default), and an EdgeTX radio with a 128x64 screen ([compatibility](#compatibility)).

## The idea

- **Only what matters.** Each screen shows what you need at that moment of the flight. No menus, no pages, no bloat.
- **Raw values, no verdicts.** Values are shown as the flight controller sends them. The scripts never guess a cell count or say "ready". You decide.
- **One flag, everywhere.** The top left corner tells you if telemetry is arriving: `LQ 96` in plain text means it is; `LOST 2m05s`, `NO DATA` or `SAVED 14:32` inverted means it isn't. The last packet always stays on screen. In recovr, a time next to the link quality (`LQ 60 14:32` or `LQ 96 5m01s`) means the position is an old one. `CRASH 14:32` means you are looking at a remembered crash.
- **Light enough to forget.** Measured and optimised to run in the background all the time, so recovr's QR code is there the day you need it, even after the radio was switched off. Lua runs below the mixer in EdgeTX, so the scripts can never delay your sticks.

## Preflt: before take-off

Before any long-range flight, check your radio link, batteries and GPS status on one screen.

![preflt](img/annot_preflt.png)

![preflt: no data, GPS locking, lost](img/preflt.gif)

## QFlght and WFlght: in the air

Mostly a rescue screen. If you lose video, you can still watch how RTH is doing, or fly home IFR from it.

![QFlght](img/annot_flight.png)

![QFlght: no data, turning home, lost](img/flight.gif)

**Quad or wing.** The two differ only in where the ground's edge sits: about 30° nose down for a quad's cruise (QFlght), level for a wing (WFlght). Two scripts rather than a setting keeps each as light as possible, and you pick per model.

![QFlght vs WFlght](img/horizon.png)

**How fast the horizon moves.** The screens read telemetry every 0.2 s, so 5 fps is the ceiling; the real limit is the ELRS telemetry ratio.
- On **Std**, a new attitude gets through only every 5 to 8 s.
- For a live horizon: 500 Hz at 1:8, 250 Hz at 1:4 or 150 Hz at 1:2 (4 to 5 fps). The cost is stick updates: at 1:4, one packet in four is telemetry.

![QFlght and WFlght refresh per ELRS packet rate and telemetry ratio](img/fps.png)

<sub>INAV sends baro altitude too (about 15 % slower); without GPS it's about 30 % faster.</sub>

## Recovr: when there's no hope left

Everything you need for the recovery hike: distance and direction from take-off, altitude relative to take-off and a QR code with the coordinates of the last GPS fix. They are plain text, so you can copy them into any map app.

![recovr](img/annot_recovr.png)

![recovr: no data, flying out, saved after a reboot](img/recovr.gif)

![recovr: saved, quad back without a GPS fix, new GPS fix](img/reconnect.gif)

Built to work when everything else has failed:
- **Lives in the background.** Open it after the crash: it has been tracking all flight, as long as it's set as one of the model's telemetry screens.
- **Survives a reboot.** The last fix is saved to the SD card. After the radio is switched off and on, it shows `SAVED` with the time of the save.
- **Clean screen for the next quad.** If you landed within 30 m of take-off, the old position is cleared when you plug in a quad. You see `NO FIX` and the satellites coming in. It works the same if the last quad was never armed.
- **Keeps the position after a crash.** If the quad went down farther away and comes back without a GPS fix, the last position and its QR code stay on screen until there is a new fix. Next to the link quality you see when it was saved or how old it is. The satellite count is live, so you can watch the fix come in. After a radio restart, distance and altitude go blank once the quad is back. They return when you arm again.
- **Remembers the last 3 crashes.** The first GPS fix of the next quad replaces the position on the main screen, but the crash is not lost. A short press on `ENTER` shows where it was, with its QR code, distance from take-off, time and date. Press again for older crashes and then the main screen. They are saved to the SD card, so they survive a radio restart.
- **Scans in sunlight.** High error correction QR code, with the raw coordinates right beside it.

![Left: next quad after a landing. Right: crashed quad reconnecting](img/nextquad.gif)

<p align="center"><img src="img/recovr_reconnect.png" width="600" alt="What recovr does when a quad connects"></p>

![Left: searching with the next quad. Right: ENTER shows the crash position](img/crashes.gif)

## Changes in this fork

- **No home in mid-air.** If the radio restarted during a flight, the original scripts could take the quad's position in the air as home. Now home stays empty until you arm again.
- **No mixed-up home.** If you changed the battery with the radio on and armed at another spot with fewer than 5 satellites, home could be the old spot or a mix of both. Now the scripts ignore the old position once the link is back.
- **New battery, new home.** If the link is lost while armed and you arm again more than 30 m from home, the original scripts keep the old home. That is correct when you flip a crashed quad over in turtle mode but wrong when you start from a new spot. This fork compares the used mAh with the last value before the link loss. If it is less than half, the battery was unplugged or it is another quad, so arming sets a new home.
- **The last position stays after a crash.** platy's recovr clears it on purpose when a quad connects, so you can watch a new quad get its GPS lock. This fork does the same after a landing within 30 m of take-off. Farther away it keeps the position and the QR code because a crashed quad can come back without a fix.
- **Crash positions are remembered.** In the original, the next quad's first GPS fix replaces the crash position for good. Here you can still get the last 3 with `ENTER`.
- **An old position never looks new.** With the radio left on, the original could show the last quad's position as if it came from the quad you just plugged in. This fork clears it or shows how old it is.
- **Plain coordinates in the QR code.** The original opens Google Maps. Here you get the coordinates as text, for example `-82.08027,54.82191`.

**Good to know:** recovr can't tell quads apart. After a crash far away, the position also stays when you plug in a different quad, until that one has a fix. It also stays if the last quad was never armed and you restarted the radio.

**What counts as a crash:** the link was lost more than 30 m from take-off and the next time a quad connects, it is disarmed. A normal landing that far away is remembered too. A crash within 30 m of take-off is not. Short link losses in flight don't count. Two crashes within 30 m of each other are kept as one, with the newer position. To clear the list, delete `recovr_crash.dat` from the SD card and restart the radio.

**When the old home can still be wrong:** the new battery is noticed through the `Capa` sensor. Without a current sensor it always shows 0, so restart the radio before you arm at a new spot. With one, wait for the GPS fix before arming. If a crash restarts the flight controller and you then use turtle mode, the crash spot becomes home.

## Install

![Copy the scripts: plug the radio in by USB, pick USB Storage (SD), copy the .lua files to /SCRIPTS/TELEMETRY/](img/install_1.png)

![Discover the sensors: Model > Telemetry, aircraft powered and GPS locked, Discover new](img/install_2.png)

![Pick the script: Model > Display, set a screen to Script, pick the script; it runs in the background while the model is selected](img/install_3.png)

**Settings** are at the top of each script. The ones you may want to change, all in recovr:

| Setting | Default | What it does |
|---|---|---|
| `OLED` | `true` | `false` on radios with a classic LCD, so the QR's dark modules draw dark |
| `SAVE_FILE` | `/SCRIPTS/TELEMETRY/recovr.dat` | Where the last fix is saved. `nil` turns saving off |
| `CRASH_FILE` | `/SCRIPTS/TELEMETRY/recovr_crash.dat` | Where the last 3 crash positions are saved. `nil` turns this off |

## Compatibility

platy4 confirmed the versions and radios below with the original scripts. This fork has not been tested on a radio yet.

**ExpressLRS** (CRSF telemetry) with **Betaflight** or **INAV**. **EdgeTX** 2.9 to 2.11 tested (Lua 5.2 and 5.3); 2.12 should behave like 2.11, the 3.0 release candidate is untested. A missing sensor leaves its field blank; the rest of the screen keeps working.

Every EdgeTX radio with the 128x64 screen layout should show the scripts pixel for pixel, OLED or LCD (set `OLED = false` in recovr on an LCD).

| Brand | Confirmed working (same chip as the T20 V2) | Should work, untested (older chip, EdgeTX 2.11 max) |
|---|---|---|
| Jumper | T20, T20 V2, T-Pro V2, T-Pro S, T14, T12 MAX, Bumblebee | T12, T-Lite, T-Pro (first version) |
| RadioMaster | Boxer, Zorro, Pocket, TX12 MKII, GX12, MT12 | TX12 (first version), T8 |
| FrSky | QX7 Access (X7 Access) | QX7, X9 Lite, X9 Lite S, X-Lite, X-Lite S |
| iFlight | Commando 8 | |
| HelloRadioSky | V14, V14 LCD | |
| BETAFPV | NexRadio 14 (EdgeTX 3.0, untested) | LiteRadio 3 Pro |

**Not supported:** TBS Tango 2 and Mambo (no EdgeTX build); FrSky X9D, X9D Plus and X9E (212x64 screen).

## Inspirations and optimisations

The scripts grew out of [INAV LuaTelemetry](https://github.com/iNavFlight/LuaTelemetry) (QFlght) and [alufers' EdgeTX GPS QR code](https://github.com/alufers/edgetx-gps-qrcode) (recovr). Both inspired the idea and the code; credit goes to their authors.

Both scripts of each pair ran the same 15-minute flight under real Lua 5.2. CPU is Lua instructions per 50 ms cycle, memory the peak Lua heap; bars to scale. These are platy4's figures for the original scripts.

### QFlght vs INAV LuaTelemetry 1.7.5, Pilot (glass cockpit) view

![QFlght vs INAV Pilot](img/flight_vs_inav.png)

Not a fair fight: the glass cockpit is a small part of INAV LuaTelemetry, which has several views, a menu, settings, alerts, voice callouts and support for many radios. It still shows how much lighter the bare minimum I use in the air can be.

### recovr vs GPS QR 1.0.0

![recovr vs GPS QR](img/recovr_vs_gpsqr.png)

## Licence

This repository is licensed under the [GNU General Public License, version 3 or later](LICENSE). platy agreed to this for his original scripts.
