# Akai APC Key 25 mk2 on a standalone MPC

The APC's 40 pads become the MPC's drum pads in their own colours, its eight knobs
become Q-Links, and its round buttons work the transport, undo, the metronome and the
MPC's screens. The keybed keeps playing the current track as it always did.

Written by **Easy_Spite_5119** and tested on an **MPC Live (first generation)**;
contributed here with permission. What has and hasn't been tried is in
[`docs/testing-apc-key-25-mk2.md`](../../docs/testing-apc-key-25-mk2.md).

Status: 🟡 tested by its author on an MPC Live 1. Please report how it goes on yours.

## What the controls do

**Pads, bottom four rows.** The left 4×4 is the MPC's pad bank **A**, the right 4×4 is
bank **B**. Each pad lights in its MPC pad's own colour, as near as the APC's fixed
palette gets, and follows it when the program changes. A pad with no colour sits dim
white so it can still be found. The bottom row is the bottom row on both.

**Pads, top row.** Left to right:

| Pad | Does | Light |
|---|---|---|
| 1 | Play / stop | Green, bright while the MPC plays |
| 2 | Record | Red, bright while recording or overdubbing |
| 3, 4 | Nothing yet | Dim white |
| 5 | Holds the MPC's **Menu** | Orange |
| 6 | Holds the MPC's **Main** | Blue |
| 7 | Holds the MPC's **Undo** | Yellow |
| 8 | Holds the MPC's **Copy** | Purple |

The last four hold the MPC's button down for as long as the pad is held, so a press
opens the same screen or dialog the MPC's own button would.

**Knobs.** K1–K8 are Q-Links. The MPC numbers its 16 Q-Links as a 4×4 grid, and each
column of four is one bank of its four knobs, so K1–K4 reach **Q-Links 13, 9, 5 and 1**
and K5–K8 reach **14, 10, 6 and 2**. They are read as the pots they are: a knob sets its
Q-Link to where it is pointing.

**Round buttons.**

| APC | Does on the MPC |
|---|---|
| **Play** | Play / stop. With **Shift**: play from the start |
| **Rec** | Record |
| **Stop All Clips** | Stop |
| **Shift** | Holds the MPC's Shift |
| **Up** / **Down** | Undo / Redo |
| **Left** / **Right** | Tap tempo / metronome on and off |
| **Volume** / **Pan** / **Send** / **Device** | Track Mixer / Pad Mixer / Track View / Track Edit |
| **Clip Stop** / **Solo** / **Mute** | Next Sequence / Pad Mute / Track Mute |
| **Rec Arm** | Overdub |
| **Select** | Main |

A button that opens a screen **blinks** while that screen is the one showing, and the
Right button blinks while the metronome is on. The APC's **Play** and **Rec** keys have
no LEDs at all in the hardware, which is why the two indicators sit on the pads instead.

## Setup

1. Install it: `./install.sh --device apc-key-25-mk2 <your-mpc>` (see the main
   [README](../../README.md#install)), or copy `apcKey25mk2.ini` and `apcKey25mk2.lua`
   by hand into `MPC Documents/Devices/APC Key 25 mk2/`.
2. Plug the APC in and restart the MPC's software (or the MPC).
3. The MPC shows **"APC Key 25 mk2 loaded"**, the pads light up in the colours of banks
   A and B, and the top row lights.

**To play the keybed**, set the APC's **Keys** port to **TRACK** in
Preferences > MIDI/Sync, and the track's **Monitor** to **IN**. The script deliberately
leaves that port alone, so the keys, the touch strips and a sustain pedal reach the
current track the normal way.

## Settings

A file named `settings.txt` beside the script changes the numbers. It needs no
re-signing, and any line may be left out:

```lua
channel  = 1                                  -- MIDI channel the APC's Control port sends on
knobs    = { 48, 49, 50, 51, 52, 53, 54, 55 } -- the CCs of K1-K8, in order
qlinks   = { 12, 8, 4, 0, 13, 9, 5, 1 }       -- the Q-Link index (0-15) each knob drives
knobMode = absolute                           -- "absolute" (the APC's pots) or "relative" (endless)
refreshMs = 500                               -- how often the lights are refreshed, in ms
```

A value that doesn't make sense is ignored and said in the log.

## Troubleshooting

- **Nothing happens.** Check the MPC saw the script:
  `ssh root@<your-mpc> 'journalctl -u acvs | grep apcKey25mk2'`. A line saying
  `script file loaded` means the MPC read and accepted the file; `ready` means an APC
  was found and mapped.
- **Nothing loads at all.** Turn on **Enable Enhancements** in Preferences >
  Enhancements. On an MPC whose firmware doesn't accept this script's signature, also
  turn on **Unverified Controller Scripts** (MPC OS 3.11 and later).
- **The pads do nothing, or the wrong thing.** If you ever made a MIDI Learn map for the
  APC, turn it off: it takes the messages before the script sees them.
- **The script catches the keys too.** The `.ini` must match the full port name
  `APC Key 25 mk2 Control`, not the shorter `APC Key 25 mk2`, which is part of the Keys
  port's name as well. Check the names your MPC reports with
  `python3 tools/mpc_midi.py ports <your-mpc>`.
- **A knob runs the wrong way, or in jumps.** Try `knobMode = relative` in
  `settings.txt`; see the caveat below.

## Caveats

- **One MPC model, one person.** The author ran it on an **MPC Live 1**. It has not been
  tried on any other MPC, and nobody but him has reported on it. The MPC Live 1 is the
  only first-generation MPC any script here has been reported working on.
- **The knobs were changed after that test.** His script mapped them as endless encoders
  (`AddInfiniteCCToQLink`), which the MPC reads as 1–63 for clockwise and 64–127 for
  anticlockwise. The APC's knobs are ordinary pots, so they are now mapped as absolute,
  which is what the MPC's own Q-Link knobs and the MPK mini Plus script use. If your
  knobs behave oddly, `knobMode = relative` brings the original mapping back — and
  please say so in an issue, because then the change was wrong.
- **Shift + Play was changed too.** It now calls `TogglePlayStart`, as the Push 2 and
  Launchpad scripts do, so pressing it while the MPC is already playing stops it. The
  original called `PlayStart`, which restarts from the top.
- **Only banks A and B.** There is no way to reach banks C to H, and no button changes
  the bank. The MPC's own bank buttons still do.
- **The pads are not clip launchers.** Unlike the APC mini mk2, Push 2 and Launchpad Pro
  scripts, this one plays drum pads; it never touches the clip matrix. Nothing here
  needs the MPC's clip workflow.
- **The lights are refreshed on a timer**, every 500 ms, and every pad and button is
  sent again each time whether or not it changed. It is a lot of MIDI for what it does,
  but it also means a missed message fixes itself within half a second.
- **Two spare pads.** Pads 3 and 4 of the top row do nothing yet.
- **Not affiliated with Akai.** Unofficial; use at your own risk.
