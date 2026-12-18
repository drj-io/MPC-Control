# Maschine JAM: USB, the helper and its MIDI

How the Native Instruments Maschine JAM is driven from an MPC. The user's guide is
[`controllers/ni-jam/README.md`](../controllers/ni-jam/README.md); the checklist is
[`testing-ni-jam.md`](testing-ni-jam.md).

**Status:** written without a JAM. The USB protocol below is the one two open-source
drivers agree on (see [Sources](#sources)); the probe (`jam-helper probe`) checks it on a
real JAM, and `jam-map.json` corrects button positions without a new build.

## Why a helper

The JAM is a **USB HID device with no MIDI interface** (USB `17cc:1500`). Its "MIDI mode"
is a virtual port that NI's host software makes on a computer (manual p.13 and p.51). On
the MPC:

- The kernel (MPC Live III, 6.18.65-rt; MPC XL the same family) has **no `hidraw`,
  `hiddev` or `uhid`**, but has `USB_HID` and `HID_GENERIC` built in, so `hid-generic`
  binds the JAM's interface 0 and nothing in user space can read it through HID.
- The **MPC software takes any user-space ALSA sequencer port as a MIDI device** (the
  Push 2's helper already relies on this).

So `jam-helper` (Go, `controllers/ni-jam/helper/`) detaches `hid-generic` from the JAM
with usbfs (`USBDEVFS_DISCONNECT_CLAIM`), talks to its interrupt endpoints directly,
and gives the MPC ALSA sequencer ports. When it lets go (stop, unplug) it gives the
interface back to the kernel's driver (`USBDEVFS_CONNECT`).

```
 JAM ══ usbfs, interrupt 0x81 in / 0x01 out ══ jam-helper ── ALSA seq ──► MPC software
                                                   │  "Maschine JAM" : "Control" (readable) → niJam.lua's input
                                                   │                   "Lights"  (writable) ← niJam.lua's output (sysex)
                                                   │  "JAM"          : "Keys"    (readable) → not bound by niJam.ini, so the
                                                   │                                         MPC plays it on the current track
```

The **ports exist only while a JAM is plugged in** (the two clients stay, empty): the
helper looks for a JAM on `/sys/bus/usb/devices` once a second, makes the ports when it
finds one, and deletes them when it goes. So the MPC calls the script's `OnLoad` and `OnUnload` as for any MIDI
controller, and an MPC without a JAM shows no JAM ports. "Keys" is a client of its own so
that no `.ini` match can take it with the others.

**Starting.** The MPC reads every installed script at start-up, plugged in or not (the
journal says `script file loaded` at each boot). `niJam.lua`'s top level loads
`jam-helper.so` (`helper/starter/starter.c`), which runs `sh jam-helper.sh start`, which
starts the helper as a transient systemd service (`jam-helper`, in memory only, restarted
if it fails, its program copied to `/run`). As for the Push 2's helper
([`push-2-display.md`](push-2-display.md#starting-after-a-power-on)).

## USB

| | |
|---|---|
| Device | `17cc:1500`, bus powered, up to 480 mA |
| Interface 0 | HID, vendor usage page `0xFF01`; interrupt IN `0x81`, OUT `0x01`, 64 bytes, 1 ms |
| Interface 1 | DFU (firmware updates; never touched) |
| Handshake | None: reports flow as soon as the interface is claimed |

### In: report `0x01`, buttons and encoder (17 bytes)

| Byte | |
|---|---|
| 0 | `0x01` |
| 1 | Low nibble: the encoder's position, 0–15, wrapping. The helper sends the shortest way round as a step |
| 2–16 | 120 button bits, bit *n* in byte `2 + n/8`, bit `n%8` |

| Bits | Buttons |
|---|---|
| 0 | SONG |
| 1–8 | Scene 1–8 |
| 9, 10, 11, 12 | STEP, PAD MODE, CLEAR, DUPLICATE |
| 13, 14, 15, 16 | Up, Left, Right, Down |
| 17 | NOTE REPEAT |
| 18–81 | Pads, from the top left, row by row |
| 82–89 | Group A–H |
| 90–93 | MST, GRP, IN 1, CUE (headphones) |
| 94–104 | BROWSE, MACRO, LEVEL, AUX, CONTROL, AUTO, PERFORM, NOTES, LOCK, TUNE, SWING |
| 105–114 | SHIFT, PLAY, REC, Page ◀, Page ▶, TEMPO, GRID, SOLO, MUTE, SELECT |
| 115, 116 | Encoder touch, encoder push |
| 117–119 | Unknown (perhaps the footswitch); passed on as CC 114–116 |

### In: report `0x02`, Smart Strips (49 bytes)

Byte 0 is `0x02`, then 8 strips × 6 bytes: a 16-bit time stamp, then **two fingers**, each
16-bit little-endian with 10 bits used (1–1023), 0 for no finger. The strips are
**vertical**: positions count from the bottom (`StripsFromTop` in `jam-map.json` turns
them over if the probe finds otherwise).

### Out

| Report | Size | |
|---|---|---|
| `0x80` | 53 | Single-colour lights, 0–127. 0–36: the buttons; 37–44 the left meter, 45–52 the right, bottom up |
| `0x81` | 80 | Colour lights: scenes 0–7, pads 8–71 (from the top left), groups 72–79 |
| `0x82` | 88 | Strip lights: 8 strips × 11, from the bottom (`StripLedsFromTop` turns them over) |

**Colours** are palette indices: `hue << 2 | level`, hues 1–16 (red, orange, light
orange, warm yellow, yellow, lime, green, mint, cyan, turquoise, blue, plum, violet,
purple, magenta, fuchsia) and 17 white; level 0 dim, 1 darker, 2 full, 3 full and paler.
0 is off. The probe shows every hue at every level and asks.

The single-colour indices, in `jam.go` (`controls`): SONG 0, STEP 1, PAD MODE 2, CLEAR 3,
DUPLICATE 4, Up 5, Left 6, Right 7, Down 8, NOTE REPEAT 9, MST 10, GRP 11, IN 1 12,
CUE 14, BROWSE 16, MACRO 17, LEVEL 18, AUX 19, CONTROL 20, AUTO 21, PERFORM 22, NOTES 23,
LOCK 24, TUNE 25, SWING 26, SHIFT 27, PLAY 28, REC 29, Page ◀ 30, Page ▶ 31, TEMPO 32,
GRID 33, SOLO 34, MUTE 35, SELECT 36.

## MIDI to the MPC: the Control port

NI's own MIDI-mode numbers, so anyone who has mapped a JAM before knows them:

| Control | MIDI |
|---|---|
| Pads 1–64 | Notes 22–85, channel 1. Velocity: what the script chose (the pads only know on and off) |
| Scene 1–8 | Notes 0–7, channel 2 |
| Group A–H | Notes 8–15, channel 2 |
| Encoder | CC 86, relative: 1–63 clockwise, 65–127 anticlockwise (128 − steps) |
| Strip 1–8, first finger | CC 8–15, 0–127 bottom to top; CC 50–57 is 127 as it lands, 0 as it lifts (the landing comes first) |
| Strip 1–8, second finger | CC 16–23; CC 70–77 lands and lifts |
| Buttons | Channel 1, 127 down, 0 up: SONG 30, STEP 31, PAD MODE 32, NOTE REPEAT 33, Up 40, Down 41, Left 42, Right 43, BROWSE 44, PERFORM 45, NOTES 46, LOCK 47, TUNE 48, SWING 49, MST 60, GRP 61, IN 1 62, CUE 63, SELECT 80, SHIFT 81, encoder push 87, encoder touch 88, MACRO 90, LEVEL 91, AUX 92, CLEAR 95, DUPLICATE 96, CONTROL 97, AUTO 98, Page ▶ 104, Page ◀ 107, PLAY 108, REC 109, TEMPO 110, SOLO 111, MUTE 112, GRID 113 |

## From the script: the Lights port

Sysex only: `F0 7D 4A 4D <command> <data> F7` (`7D` is MIDI's non-commercial ID).
`niJam.lua` sends whole frames, at most one of each kind per 20 ms tick and only when
something changed; the helper sends the JAM only reports that differ from the last.

| Command | Data | |
|---|---|---|
| `01` | 80 colours | Scenes, pads, groups (as report `0x81`) |
| `02` | 88 colours | Strip lights |
| `03` | 53 values | Single-colour lights |
| `04` | 80 values | How each colour light shows: 0 solid, 1 pulse (once a beat), 2 blink (eighths), 3 flash (sixteenths), 4 breathe. The helper animates, on the tempo |
| `05` | `<1 colour, 2 strip, 3 mono, 4 anim> <first> <values…>` | Part of a frame |
| `06` | Tempo × 100 in three 7-bit bytes, high first | For the animations |
| `10` | Velocity 1–127 | What the pads play at |
| `11` | `<on> <channel> <64 notes, 127 none>` | **Keys**: the helper plays the pads as notes on "JAM Keys" itself (no round trip through the script), lighting the pads it plays |
| `12` | `<on> <channel> <velocity> <colour> <8 × 6 notes>` | **Strum strips** (NOTES): a finger plays the note under it and every note it crosses; a second finger plays the whole chord; lifting ends them. The helper lights the strips |
| `13` | 8 × `<style> <colour> <level known 0/1> <level 0–127>` | Strips the helper lights from the finger: style 0 none, 1 bar, 2 dot, 3 from the centre (CONTROL's bars, PERFORM's dot) |
| `20` | `<slot> <tracks: 15 bytes each>` | Keep a LOCK snapshot: track index (2 × 7 bits), volume, pan, sends 1–4 (each 14 bits, of 0..1), flags (1 mute, 2 solo). The helper writes `snapshots.txt` beside the script a second later, which the script reads with `loadfile` at `OnLoad` |
| `21` | `<slot>` | Forget a snapshot |
| `30` | Version text | **Hello**: the script has started. The helper clears the lights and stops any keys or strums |
| `31` | `<left 0–8> <right 0–8>` | The meters |

Until a hello comes, the helper shows a colour sweep (0.9 s), then, if no hello comes
within 6 s, four amber breathing pads: "the JAM works, the script hasn't answered".

**Seen on the MPC Live III (MPC OS 3.11.0.12, 2026-12-18), with the browser JAM:** the
running MPC software connected to all three ports within two seconds of their making,
"Maschine JAM Control" and "JAM Keys" as inputs and "Maschine JAM Lights" as an output,
with no restart. Whether it then runs `niJam.lua` for them (it reads scripts only when it
starts) is the next check.

## Files on the MPC

In `/nvme/MPC Documents/Devices/Maschine JAM/`: `niJam.lua`, `niJam.ini`, `jam-helper`,
`jam-helper.sh`, `jam-helper.so`, and, written by the helper: `snapshots.txt` (LOCK) and
`jam-map.json` (only if the probe found differences). `settings.txt` (optional, by hand):
`stripTakeover = relative`, `buttonOn = 127`, `buttonDim = 12`.

## The browser JAM (`jam-helper sim`)

The same helper with the USB end replaced by a web page embedded in the program
(`helper/sim/index.html`), served on `127.0.0.1:8740` of the MPC only (`deploy.sh --sim`
opens an SSH tunnel). The page sends the raw `0x01` / `0x02` reports a JAM sends and draws
the `0x80`–`0x82` reports the helper writes (server-sent events), so everything from the
codec on is the real code.

## Sources

- The *Maschine JAM Manual* (Native Instruments, 2017), for the controls and NI's MIDI mode.
- [cabl](https://github.com/shaduzlabs/cabl) (MIT) and
  [maschine-jam-linux](https://github.com/styyle14/maschine-jam-linux) (GPL), read as
  descriptions of the protocol only. No code was copied from either.
