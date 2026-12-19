# Native Instruments Maschine JAM on the MPC

> **New, and being tested.** This was built without a JAM at hand: against the JAM's
> manual, two open-source drivers, and a JAM simulated in a web browser. The first JAM
> owner to try it is testing it now. If something behaves differently from what this
> page says, the [probe](#the-probe-checking-your-jam) report tells us why: please send it.

The JAM runs from the MPC with no computer: the pads launch clips, the Smart Strips mix,
and the JAM's own modes (PERFORM, NOTES, LOCK) have MPC jobs of their own.

## Before you start

- A standalone MPC with MPC OS 3.10.1 or 3.11.0 and the **clip workflow** (the Clip
  Matrix), and **Developer SSH** turned on (see the [main README](../../README.md#install)).
- Plug the JAM **straight into the MPC's USB-A port**, not through an unpowered hub. It
  takes its power from the USB port (up to 480 mA); the MPC's port supplies that.
- Install it like the other controllers: `./install.sh --device ni-jam <mpc-address>`
  (Windows: `install.bat -Device ni-jam`). Then restart the MPC software (the installer
  asks; **save your project first**).

**How it works.** On its own, the JAM is not a MIDI device: on a computer, NI's software
makes its MIDI. On the MPC a small program, `jam-helper`, does that job. It is installed
beside the script, starts by itself (also after a power-on), and gives the MPC two MIDI
ports, "Maschine JAM Control" and "Maschine JAM Lights", plus a keyboard, "JAM Keys". The
ports exist only while a JAM is plugged in.

**When it starts**, the pads sweep through the JAM's colours, then show the clip matrix. If
the pads stay **amber and breathing**, the helper found the JAM but the MPC's script
didn't answer: restart the MPC software, and if that doesn't help, see
[Troubleshooting](#troubleshooting).

## The pads: clip launcher

Each time you plug in the JAM, it starts here, with the strips on LEVEL, whatever mode you left it in. Your
scale, velocity and LOCK snapshots stay as they were.

| | Does |
|---|---|
| Pad | Launch the clip (and select it). Lit in the clip's colour; **pulsing** while it plays, **blinking** while queued, **red** while recording, **orange** while overdubbing |
| SELECT + pad | Select the clip without launching it |
| DUPLICATE + pad, then another pad | Copy the first clip to the second slot |
| CLEAR + pad | Delete the clip |
| MUTE / SOLO + pad | Mute / solo that pad's track |
| Scene 1–8 | Launch the row. Green pulse: playing |
| Shift + scene 8 | Stop all clips. (Shift + scenes 1–7 select the row) |
| Group A–H | Select the track. Lit in the track's colour; brightest is the current track, dim is muted |
| MUTE / SOLO + group | Mute / solo the track (while held, the groups show mute / solo) |
| Shift (or CLEAR) + group | Stop the track's clips |
| Arrows | Move the 8×8 window over a bigger matrix; with Shift, by 8 |
| Page ◀ ▶ | Move the window by 8 tracks |

## The Smart Strips

Each strip controls the track under it. The strip's lights show the value. Touch and
slide. **Put a second finger on the strip for fine changes**: the value then moves an
eighth as far as your finger.

| Button | The strips control |
|---|---|
| **LEVEL** | Volume (with the same curve as the MPC's faders) |
| Shift + **LEVEL** | Pan |
| **AUX** | Send 1; press AUX again for sends 2, 3, 4 (Shift + AUX: send 2) |
| **CONTROL** | The current track's **Q-Links** 1–8; Page ▶ for 9–16, Page ◀ back |
| **MACRO** | The current track: volume, pan, sends 1–4; then the master volume and the swing |
| **PERFORM** | Strip 1 is **the MPC's own touch strip** (touch FX, whatever the MPC has it doing) |
| **NOTES** | Each strip is a **chord to strum** (see below) |

By default a strip **jumps** to where you touch it. To have it move the value only as far
as your finger moves (no jump), put a file `settings.txt` beside the script on the MPC
(`/nvme/MPC Documents/Devices/Maschine JAM/settings.txt`) with the line
`stripTakeover = relative`.

### NOTES: strummed chords

Strip 1 is the chord on the first degree of the scale, strip 2 on the second, and so on:
six notes each, from the bottom of the strip up. **Slide** a finger along a strip and it
strums the chord note by note, up or down. **Put a second finger down** and the whole chord
plays at once. Lift to stop. The scene buttons choose the scale (1 Major, 2 Minor,
3 Dorian, 4 Mixolydian, 5 Harmonic minor, 6 Major pentatonic, 7 Minor pentatonic,
8 Chromatic); the arrows set the octave (up / down) and the root (left / right). The MPC
shows the key on its screen. The notes go to the **current track**, like a keyboard's.

## LOCK: snapshots of the mix

Press **LOCK**: the 64 pads are 64 snapshots. A snapshot holds the volume, pan, sends,
mute and solo of the 8 tracks in the window.

| | Does |
|---|---|
| Shift + pad | Keep the mix in that pad (it lights up) |
| Pad (tap) | Bring the mix back, **at once or as a morph** over the time chosen on the scene buttons |
| Scene 1–6 | Morph time: 1 at once, 2 one beat, 3 one bar, 4 two bars, 5 four bars, 6 eight bars |
| Hold a pad, slide strip 1 | **Morph by hand**: bottom is the mix as it is, top is the snapshot |
| CLEAR + pad | Forget the snapshot |
| LOCK | Back to the clip launcher |

While a morph runs, the meters show how far it has got. Snapshots are kept on the MPC
(`snapshots.txt`, beside the script) and stay through a power-off.

## PAD MODE: drums, and keys in a scale

**PAD MODE** turns the bottom-left 4×4 into the MPC's **16 drum pads** (the current bank).
The JAM's pads have no velocity, so the **top-right 4×4 picks the velocity** (soft at its
bottom left, loudest at its top right). In the top-left 4×4, the bottom row chooses the
**pad bank** A–D and the row above it E–H. PAD MODE again: back to clips.

**Shift + PAD MODE** makes the pads **keys in a scale**: each row is a fourth above the one
below it, the root notes in the track's colour. The scene buttons choose the scale (as in
NOTES), up / down the octave, left / right the root.

## Encoder, transport and the other buttons

| | Does | With Shift |
|---|---|---|
| Encoder | The MPC's data dial; press: the dial's press | |
| TEMPO + encoder | Tempo | In tenths |
| TEMPO alone | Tap tempo | |
| SWING + encoder | Swing | |
| MST / GRP + encoder | Master / current track volume | Fine |
| PLAY | Play / stop | Play from the start |
| REC | Record | Overdub |
| Page ◀ / ▶ | (see above) | Metronome / loop |
| SONG | The MPC's Clip Matrix screen (again: back to Main) | |
| STEP | The MPC's step sequencer screen | |
| BROWSE | The MPC's Browser; the encoder and the arrows work it | |
| GRID | Quantise on / off | |
| AUTO | Automation: read ⇄ write | |
| NOTE REPEAT | Hold for the MPC's note repeat | |
| TUNE | The MPC's TUNE button | |
| Meters | While playing: the beat (left) and the bar (right). Stopped: current track and master volume | |

## The probe: checking your JAM

The JAM's USB messages are documented by people who studied them on computers, not on an
MPC, and no one could try this with a JAM before you. The **probe** checks everything in
about five minutes, with you at the JAM:

```
./install.sh --probe <mpc-address>
```

(Windows: `install.bat -Probe`.) Install first, and plug the JAM straight into the MPC.
The probe asks you to press some buttons, slide strips, and say what colours you see
(answer `y` or `n`). If a button turns out to sit somewhere other than expected, it
writes a correction (`jam-map.json`) that the helper uses from then on, so the fix doesn't
have to wait for a new version. At the end it writes `ni-jam-report-<date>.txt` in the
current folder: **please send that file back** (it has no personal data: the MPC's model,
its software version, the JAM's USB details with the serial number cut short, your
answers, and the logs of the helper and the script).

## Troubleshooting

- **The JAM stays dark.** Is the helper running? `ssh root@<mpc> "sh '/nvme/MPC Documents/Devices/Maschine JAM/jam-helper.sh' status"`.
  If it says `not running`, run the same with `start`, and look at its log:
  `ssh root@<mpc> 'journalctl -u jam-helper -n 30 --no-pager'`.
- **Pads amber and breathing.** The helper has the JAM but the script didn't start:
  restart the MPC software, check the script's log
  (`ssh root@<mpc> 'journalctl -u acvs | grep niJam:'`), and run the probe.
- **A button does something else, or a colour is wrong.** Run the probe and send the
  report.
- **The lights look wrong only in places.** Same: the probe's colour questions find out
  which.

## Working on it without a JAM

`helper/deploy.sh --sim <mpc-address>` builds the helper, puts it on the MPC, and starts
it with **a JAM in your web browser** in place of the real one (through an SSH tunnel; the
page is only reachable from your computer). The browser JAM sends exactly what a JAM
sends, and shows exactly what the helper would light. Right-click latches a button, Alt
(or the right mouse button) on a strip is a second finger, Shift is SHIFT, Space is PLAY.
When you're done, the real helper comes back.

Protocol and design: [`docs/protocol-ni-jam.md`](../../docs/protocol-ni-jam.md).
Test checklist: [`docs/testing-ni-jam.md`](../../docs/testing-ni-jam.md).
