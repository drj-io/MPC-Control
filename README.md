# MPC-Control

Use other makers' controllers as hands-on control surfaces for a standalone **Akai MPC**
— no computer needed once they're installed. Each controller is a separate script, and
you install the ones you own.

| Controller | What it does on the MPC | Guide | Status |
|---|---|---|---|
| **Akai APC mini mk2** | Clip launcher, drum and note pads, faders for volume / pan / sends / Q-Links | [guide](controllers/apc-mini-mk2/README.md) | ✅ tested on the MPC XL |
| **Ableton Push 2** | Clip launcher, transport, encoders for volume / pan / sends / Q-Links, drum pads and keys in scales, the MPC's screens, plugins, presets and browser from the Push, its display in 21 themes | [guide](controllers/push-2/README.md) | 🟡 first hardware pass on the MPC XL; [details](docs/testing-push-2.md) |
| **Native Instruments Maschine JAM** | Clip launcher, Smart Strips for volume / pan / sends / Q-Links, the MPC's touch strip, strummed chords, mixer snapshots that morph, drum pads and keys in scales | [guide](controllers/ni-jam/README.md) | 🧪 new: built without a JAM, being tested by a JAM owner; [details](docs/testing-ni-jam.md) |
| **Novation Launchpad Pro MK3** | Clip launcher in the clips' exact colours, gliding faders for volume / pan / sends / Q-Links, a drum rack of the MPC's 64 pads, a two-bar step view of the MPC's step sequencer, its own keys, chords and step sequencer playing MPC tracks, mix snapshots with morphs | [guide](controllers/launchpad-pro-mk3/README.md) | 🟡 works on the MPC Live III; [caveats](controllers/launchpad-pro-mk3/README.md#caveats) |
| **Akai MPK mini Plus** | Transport buttons (<< >> Stop Play Rec) drive the sequencer; knobs K1–K8 are Q-Links Q1–Q8 | [guide](controllers/mpk-mini-plus/README.md) | 🟡 tested by its author on the MPC One+ (3.11); [caveats](controllers/mpk-mini-plus/README.md#caveats) |

## The controllers in short

### APC mini mk2

- The 8×8 pads launch and stop clips; their LEDs show each clip's **colour** and
  whether it's **playing, queued or recording**. Changes made on the MPC show up on
  the APC, and the other way round.
- Scene buttons launch rows; track buttons stop, solo, mute, arm or select tracks;
  Shift + arrows move the 8×8 window around a bigger matrix.
- The pads can switch to a **drum** layer (plays the MPC's current pad bank, including
  Pad Perform scales and chords) or the APC's own **note** layer (scales on the APC).
- The faders (off by default, so you can't bump anything by accident) control track
  **volume, pan, sends** or the plugin's **Q-Links**. You choose how a fader takes
  over a value it isn't sitting on: **pickup**, **scaled** or **jump**.

### Push 2

- The 8×8 pads launch and stop clips, in each clip's **colour**, and show whether it's
  **playing, queued or recording**. Scene buttons launch rows; the arrows, Page and
  Octave keys move the window around a bigger matrix.
- **Note** turns the pads into the MPC's 16 **drum pads**, or into **keys** in a root,
  scale and layout chosen on the Push (in key, chromatic or piano). The keys play the
  same whatever the MPC's Pad Perform is set to.
- The eight encoders control track **volume, pan, sends** or the **Q-Links**, and never
  jump. The buttons under the display select, mute, solo, stop or arm tracks. Play,
  record, metronome, tap tempo, tempo, swing, quantise, loop, automation and undo have
  their own keys.
- Other keys open the MPC's **screens** (Mix, Clip, Device, Master), add a track of a
  chosen type, choose a **plugin and its preset**, **browse the MPC's files** and load
  samples, kits and presets from a list on the Push, and make, copy or delete clips.
- The **display** shows the tracks and their values in one of 21 **themes**. A small
  helper program on the MPC draws it and plays the keys; it is installed with the
  script and starts by itself.

### Maschine JAM

- The 8×8 pads launch clips in each clip's **colour**, with pulses for playing, queued and
  recording. Scene buttons launch rows, group buttons select tracks (with MUTE or SOLO
  held: mute or solo them), and the arrows move the window.
- The eight **Smart Strips** control track **volume, pan, sends**, the **Q-Links**, or the
  current track's mix. A second finger on a strip makes fine changes.
- **PERFORM** makes strip 1 the MPC's own **touch strip**. **NOTES** makes each strip a
  **chord to strum** in the chosen scale.
- **LOCK** keeps up to 64 **snapshots of the mix**: tap a pad to bring one back, at once
  or morphing over up to 8 bars, or hold the pad and slide a strip to morph by hand.
- **PAD MODE** gives the MPC's 16 drum pads with a velocity picker; Shift + PAD MODE
  gives keys in a scale.

The JAM has no MIDI of its own, so a small helper program on the MPC talks to it over USB.


### Launchpad Pro MK3

- The 8×8 launches clips in their **exact colours**. Playing clips pulse and queued clips
  flash, in time with the MPC. Scene buttons launch rows, the arrows move the window, and
  the track buttons select, arm, mute, solo or stop tracks.
- **Volume, Pan, Sends** and **Device** open the Launchpad's own drawn **faders**. A soft
  hit glides and a hard one jumps, and the faders follow the MPC.
- **Note** follows the track:
  - on a drum track, a **drum rack of the MPC's 64 pads** in their colours;
  - on other tracks, the Launchpad's own scale keys.
- **Sequencer** shows the **MPC's own step sequencer**: two bars of the selected clip for
  the pad last hit, with a bank's pads below. Session goes back to the clips;
  Shift + Sequencer gives the Launchpad's own.
- Its **Chord** mode and **4-track step sequencer** play MPC tracks, in the MPC's tempo.
- **Fixed Length** turns the pads into **64 mix snapshots**, recalled at once or morphed
  over 1 to 32 beats.

### MPK mini Plus

- The transport buttons drive the MPC's sequencer: **<<** and **>>** move the playhead a
  beat (or a bar), **Stop**, **Play**, and **Rec**, which is the MPC's **Overdub** (or its
  Rec, if you prefer).
- The eight knobs are the MPC's Q-Links **Q1–Q8**: K1–K4 are the MPC's four knobs, K5–K8
  the next bank.
- The keys and pads are left alone and play the current track as before. The CCs, MIDI
  channel and Q-Links can all be changed in `settings.txt`.

The Push 2, the JAM, the Launchpad and the MPK mini Plus are the newer ones: what has
and hasn't been tried on an MPC is in [`docs/testing-push-2.md`](docs/testing-push-2.md),
[`docs/testing-ni-jam.md`](docs/testing-ni-jam.md),
[`docs/testing-launchpad-pro-mk3.md`](docs/testing-launchpad-pro-mk3.md) and
[`docs/testing-mpk-mini-plus.md`](docs/testing-mpk-mini-plus.md).

Each controller runs as a **device script**, a small Lua program the MPC itself loads
when the controller is plugged in. Nothing on the MPC is patched or replaced. (The
Push 2 and the JAM add a helper program beside their scripts: see [How it works](#how-it-works).)

## Compatibility

| | APC mini mk2 | Push 2 | Launchpad Pro MK3 | MPK mini Plus | Maschine JAM |
|---|---|---|---|---|---|
| **MPC XL**, MPC OS 3.10.1.12 | ✅ Tested end-to-end | 🟡 First hardware pass; [what has been checked](docs/testing-push-2.md) | ❔ Untested; please report | ❔ Untested; please report | 🧪 Being tested; [checklist](docs/testing-ni-jam.md) |
| **MPC Live III**, MPC OS 3.10.1.12 | 🟡 Should work, but untested | ❔ Untested | ❔ Untested | ❔ Untested | ❔ Untested |
| **MPC Live III**, MPC OS 3.11.0.12 | ✅ Works; [what has been checked](docs/testing.md#mpc-os-311012--mpc-live-iii-2026-12-18) | ✅ Works; [what has been checked](docs/testing.md#mpc-os-311012--mpc-live-iii-2026-12-18) | ✅ Works; [what has been checked](docs/testing-launchpad-pro-mk3.md) and [caveats](controllers/launchpad-pro-mk3/README.md#caveats) | ❔ Untested; please report | 🧪 Tried with a JAM in the browser only |
| **MPC One+**, MPC OS 3.11.0.12 | ❔ Untested; the signature is valid on 3.11 | ❔ The same | ❔ The same | 🟡 Tested by its author: transport and Q-Links; [what has been checked](docs/testing-mpk-mini-plus.md) | ❔ The same |
| Other Gen2 MPCs (Key 37/61, …) | ❔ Untested — probably works on 3.10.1.12 and 3.11.0.12; please report | ❔ Untested; please report | ❔ Untested; please report | ❔ Untested; please report | ❔ Untested; please report |
| Other MPC OS versions | ❔ Untested — the MPC may refuse to load the script (see [Signing](#editing-the-script-and-signing)) | ❔ The same | ❔ The same | ❔ The same | ❔ The same |

Every script's signature is valid on both **MPC OS 3.10.1.12 and 3.11.0.12**: 3.11
checks scripts with the same secret value as 3.10.1 (checked on 2026-12-15 against the
3.11.0.12 program from an MPC One+). A later MPC OS could change it; then re-sign
([Signing](#editing-the-script-and-signing)), or turn on **Unverified Controller
Scripts** in the MPC's preferences (MPC OS 3.11), which loads scripts that aren't signed.

The installer is ✅ tested on **macOS**, and ❔ untested on **Linux** and **Windows**.

The APC mini mk2 and Push 2 need the MPC's **clip workflow** (the Clip Matrix). If the
controller lights every pad red, your MPC doesn't have it enabled.

## Install

### 1. Turn on SSH access on the MPC

On the MPC: **Menu → Preferences → Enhancements**, enable Enhancements and
Developer, then hold **SHIFT + MENU** and turn on **Developer**. This lets your
computer copy files to the MPC (user `root`, no password).

> ⚠️ While it's on, anyone on your network can get full access to the MPC. Only use
> it on a network you trust, and turn it off again when you're done.

You'll need the MPC's network address: usually **`mpc-xl.local`** or
**`mpc-live-iii.local`**, otherwise its IP address (shown in the MPC's network /
Wi-Fi settings). The computer and MPC must be on the same network.

### 2. Get this project

Download it (**Code → Download ZIP** on GitHub, then unzip) or `git clone` it.

### 3. Run the installer

| Computer | Run | |
|---|---|---|
| **macOS** | In Terminal, in the project folder: `./install.sh` | tested |
| **Linux** | In a terminal, in the project folder: `./install.sh` | untested |
| **Windows 10/11** | Double-click **`install.bat`** | untested |

The installer asks for the MPC's address (or pass it: `./install.sh mpc-xl.local`),
checks the MPC's model and OS version, and asks **which controllers** to install: a
list you tick, with the ones already on the MPC ticked for you. For each it copies two
files to its own folder under `MPC Documents/Devices/` on the MPC (`/nvme` on the MPC
XL and Live III, `/storage` on the MPC One+) and verifies the copy. The **Push 2** also gets the program that draws on its display, in the same
folder, started at once (this doesn't touch the MPC software).

To skip the list, name them: `./install.sh --device push-2 mpc-xl.local`, several as
`--device apc-mini-mk2,push-2`, or `--all`. `./install.sh --list` shows the names.
(Windows: `install.bat -Device push-2`, `-All`, `-List`.)

Each controller has a choice or two of its own:

- **APC mini mk2: fader takeover**, which is what a fader does while it isn't where the
  MPC's value is, for example just after you switch fader mode. **pickup** (the
  default) does nothing until the fader passes the MPC's value, **scaled** moves the
  value at once from where it is and catches up gradually, **jump** snaps the value to
  the fader. The installer asks; to skip the question, pass the answer:
  `./install.sh --takeover scaled mpc-xl.local` (Windows: `install.bat -Takeover scaled`).
  Run the installer again to change it; the change applies when you unplug and replug
  the APC. More in its [guide](controllers/apc-mini-mk2/README.md#fader-takeover).
- **Push 2: theme and play colour.** One of 21 themes (the look of its lights and
  display) and the colour a playing clip pulses to:
  `./install.sh --theme neon --play-colour FF8800 mpc-xl.local` (Windows:
  `install.bat -Theme neon -PlayColour FF8800`). Without these options the installer
  leaves the Push 2's settings as they are; the Setup page on the Push changes the
  theme too. Pictures and the choices are in its
  [guide](controllers/push-2/README.md#themes-and-the-play-colour).

The first time you connect, SSH asks whether to trust the MPC (`Are you sure you want
to continue connecting?`): type `yes`.

### 4. Restart the MPC software and plug in the controller

The MPC loads device scripts when its software starts. **Save your project first**,
then either let the installer restart the MPC software (it asks), or power-cycle the
MPC. Plug the controller into the MPC's USB-A port: all pads flash white, then show the
clip matrix. (The Push 2 also needs its power supply, or its lights are very dim.)

The scripts stay installed through reboots and only need reinstalling if you change
them. The Push 2's display program starts by itself, also after a power-on: there is
nothing to run by hand. (The MPC keeps no start-up setting through a power-off, so the
Push 2 script starts the program each time it finds the Push, through a small library
of its own, `push2-helper.so`. Seen on the MPC XL;
[details](docs/push-2-display.md#starting-after-a-power-on).) If the display stays dark
all the same, run the installer again with `--no-restart` (Windows: `-NoRestart`): it
starts the display without touching the MPC software.

### Uninstall

`./install.sh --uninstall` (Windows: `install.bat -Uninstall`), then restart the MPC.
The Push 2's display program is stopped and removed with it.
With more than one controller installed it asks which to remove; or name it:
`./install.sh --uninstall --device push-2`.

### Installing by hand

Any SFTP client (Cyberduck, FileZilla, WinSCP…) works too. Connect to the MPC as
`root` with no password, create the controller's folder under the MPC's
`MPC Documents/Devices/` and copy its files into it. Use **binary** transfer mode, since
a client that converts line endings breaks the script.

Where `MPC Documents` is depends on the model: **`/nvme/MPC Documents`** on the MPC XL
and Live III, **`/storage/MPC Documents`** on the MPC One+ (which has no `/nvme`). The
installers find whichever the MPC has.

| Controller | Folder | Files, from `controllers/` |
|---|---|---|
| APC mini mk2 | `APC mini mk2` | `apc-mini-mk2/apcMiniMk2.ini`, `apcMiniMk2.lua` |
| Push 2 | `Push 2` | `push-2/push2.ini`, `push2.lua`, and for the display and the keys `push2-helper`, `push2-helper.sh`, `push2-helper.so` |
| Maschine JAM | `Maschine JAM` | `ni-jam/niJam.ini`, `niJam.lua`, `jam-helper`, `jam-helper.sh`, `jam-helper.so` (then run `sh jam-helper.sh start` in that folder over SSH, or power-cycle the MPC) |
| Launchpad Pro MK3 | `Launchpad Pro MK3` | `launchpad-pro-mk3/launchpadProMk3.ini`, `launchpadProMk3.lua` |
| MPK mini Plus | `MPK mini Plus Transport` | `mpk-mini-plus/mpkMiniPlusTransport.ini`, `mpkMiniPlusTransport.lua` |

A text file named `settings.txt` in the same folder holds the choices, and is optional.
APC mini mk2: the one line `faderTakeover = scaled` (or `jump`; without it, pickup).
Push 2: its theme and play colour (see its
[guide](controllers/push-2/README.md#themes-and-the-play-colour)). MPK mini Plus: its
CCs, channel, Q-Links and what Rec does (see its
[guide](controllers/mpk-mini-plus/README.md#settings)).

## Using it

Each controller has a full guide (every button, the modes, what the lights mean, and
troubleshooting): [APC mini mk2](controllers/apc-mini-mk2/README.md),
[Push 2](controllers/push-2/README.md),
[Maschine JAM](controllers/ni-jam/README.md),
[Launchpad Pro MK3](controllers/launchpad-pro-mk3/README.md),
[MPK mini Plus](controllers/mpk-mini-plus/README.md).

**APC mini mk2** quick reference:

| Control | Does | With Shift |
|---|---|---|
| Pads | Launch a clip (empty slot: stop that track) | Select a clip without launching |
| Scene buttons | Launch a row | Choose the track-button mode; **Drum** / **Note** pad layers; stop all |
| Track buttons | Stop that track's clips (default mode) | Fader mode (Volume / Pan / Send / Device); arrows move the window |
| Faders | Off until you pick a fader mode | |

**Push 2** quick reference:

| Control | Does | With Shift |
|---|---|---|
| Pads | **Session:** launch a clip (empty slot: stop that track); Select + pad selects without launching. **Note:** drum pads or keys | |
| Scene buttons | Launch a row | |
| Buttons under the display | Select a track; after Mute, Solo or Stop Clip: mute, solo or stop it | Record arm |
| Buttons above the display | What the encoders control: Volume / Pan / Sends 1–4 / Q-Links | |
| Encoders | The chosen value for the eight tracks in the window; master volume; tempo | Fine adjustment |
| Play, Record | Play / stop; record | Play from the start; overdub |
| Scale | The page for the keys' root, scale and layout | |
| Setup | A page of settings on the display (so far the theme) | |

**Launchpad Pro MK3** quick reference:

| Control | Does | With Shift |
|---|---|---|
| Pads (Session) | Launch a clip | Select a clip without launching |
| Scene buttons | Launch a row | Select the row |
| Volume / Pan / Sends / Device | The Launchpad's drawn faders for the eight tracks, or the Q-Links | |
| Note | Drum rack of the MPC's 64 pads, or the Launchpad's keys | |
| Sequencer | Step view of the MPC's step sequencer; Session goes back | The Launchpad's own sequencer |
| Fixed Length | 64 mix snapshots, with morphs | Shift + pad keeps a snapshot |
| Play, Record | Play / stop; record | Play from the start; overdub |

**MPK mini Plus** quick reference:

| Control | Does |
|---|---|
| << / >> | Playhead back / forward a beat (`stepBy = bar`: a bar) |
| Stop, Play | Stop; play (nothing while already playing, like the MPC's Play) |
| Rec | Overdub (`recButton = record`: the MPC's Rec) |
| Knobs K1–K8 | Q-Links Q1–Q8 |
| Keys, pads | Play the current track, as without the script |

## How it works

MPC OS 3.10.1 and later have a built-in **Lua controller-script layer**: it scans
`MPC Documents/Devices/<folder>/` for `.ini` + `.lua` pairs and runs them inside the
MPC app. A script listens to the MPC's properties (clip colour and state, scene state,
track mute and solo, transport…) to light its controller, and calls the MPC's own
actions (launch clip/row, stop track, volume…) when you press things. The MPC only
loads a script whose `.ini` carries a matching checksum, unless **Unverified Controller
Scripts** is on (a preference added in MPC OS 3.11). The `.ini` files in this repo are
already signed, and the same signature is valid on MPC OS 3.10.1.12 and 3.11.0.12, so
installing needs no signing. What you can choose (the APC's fader takeover, the Push 2's
theme and play colour, the MPK's CCs and Q-Links) is kept in a
`settings.txt` beside the script, which the script reads when it loads and each time the
controller is plugged in.

Two things on the Push 2 are beyond a script: its display is a USB connection of its
own, and a script can't play a note of its choosing. So a small **helper program** runs
on the MPC beside the Push 2 script. It draws the display from what the script reports,
and plays the keys as a MIDI keyboard of its own, "Push 2 Keys". The script starts it
through a small library that the MPC software loads
([details](docs/push-2-display.md)).

The Maschine JAM goes further: it isn't a MIDI device at all on its own (NI's software
on a computer makes its MIDI). Its helper program, `jam-helper`, takes the JAM over USB
and gives the MPC MIDI ports for it, which the JAM's script uses like any controller's.
The helper also plays the JAM's keys and strummed chords, and keeps its snapshots
([details](docs/protocol-ni-jam.md)).

More detail: [`docs/`](docs/).

## Editing the script and signing

The MPC loads a script (`apcMiniMk2.lua`, `push2.lua`, `launchpadProMk3.lua`,
`mpkMiniPlusTransport.lua`) only if the `checksum=` in the
`.ini` beside it matches, so **any** edit to a `.lua` (even a comment) needs re-signing. A future MPC OS update
could also change what the checksum is computed with (3.11 kept it, so the same `.ini`
files work on 3.10.1 and 3.11). Either way,
[`tools/sign_scripts.py`](tools/README.md) re-signs it using an MPC firmware image
**you** supply, or the MPC program copied off your own MPC (`--binary`). Neither is ever
included in or committed to this repo.
MPC OS 3.11 also adds a setting, Preferences → Enhancements → **Unverified Controller
Scripts**, that its own text says loads scripts that fail this check. These scripts don't
need it: they load on 3.11 with it switched off.
Editing `.ini` fields such as port names needs no re-signing, and neither does
changing the fader takeover or the Push 2's theme: those live in `settings.txt` on the
MPC, not in the `.lua`.

Before installing an edited script, run [`tests/run.sh`](tests/README.md): it checks
each controller on its own, on your computer, including (given the firmware image)
that the signature still matches. The Push 2's helper is built with
`controllers/push-2/helper/build.sh` (needs Go and Zig); the built files are kept in
the repo, so this is only for changing the helper.

## Repository layout

```
install.sh / install.bat / install.ps1   installers (macOS+Linux / Windows)
CONTRIBUTING.md                          how to propose a change; what a pull request needs
controllers/<controller>/                one folder per controller: apc-mini-mk2, push-2,
                                         launchpad-pro-mk3, mpk-mini-plus
  <script>.lua     the controller script (apcMiniMk2.lua, push2.lua, launchpadProMk3.lua,
                   mpkMiniPlusTransport.lua)
  <script>.ini     its signed descriptor (ports + script + checksum)
  device.ini       unsigned template, used only when re-signing
  device.conf      what the installer needs: name, folder on the MPC, script, settings
  push-2 only:
  push2-helper     the program that draws on the Push's display, built for the MPC
  push2-helper.sh  runs it on the MPC as a service
  push2-helper.so  the library the script loads to start it after a power-on, built for the MPC
  helper/          their source (Go, and one C file); build.sh builds both, deploy.sh is for
                   working on them. The built files are kept here, so installing needs no compiler
  README.md        user guide: controls, modes, lights, troubleshooting
tests/
  run.sh           check one controller, or all, on a computer (no MPC needed)
  lib/mpc_stub.lua a stand-in for the MPC's script environment
  <controller>/    that controller's tests
tools/
  sign_scripts.py  re-sign after editing a .lua (needs your own firmware image or MPC program)
  mpc_midi.py      send MIDI to / record MIDI from a controller plugged into the MPC
docs/
  mpc-controller-scripts.md  the MPC's Lua controller API, as far as it's known
  reviewing.md               how pull requests are reviewed
  protocol-apc-mini-mk2.md   APC mini mk2 MIDI reference
  protocol-push-2.md         Push 2 MIDI reference
  protocol-launchpad-pro-mk3.md  Launchpad Pro MK3 MIDI reference
  testing.md                 APC mini mk2: test checklist and on-device results
  testing-push-2.md          Push 2: the same
  testing-launchpad-pro-mk3.md   Launchpad Pro MK3: the same
  testing-mpk-mini-plus.md   MPK mini Plus: the same
  push-2-display.md          Push 2: how the display is driven, and what is left to do
  images/push-2-themes/      Push 2: pictures of the 21 themes
```

## Ideas and known gaps

**APC mini mk2**

- Drum mode covers the MPC's current 16-pad bank; it could span all 64 pads (four
  banks) via `AddNoteToMpcPadQuadrant`.
- Clip colours use the APC's nearest palette colour; the lookup could be tuned.
- The APC's own Note mode has its own scale settings (hold Shift + Note); it can't
  follow the MPC's Pad Perform scale, because the MPC doesn't expose that to scripts.

**Push 2** (the full list is in its [guide](controllers/push-2/README.md#known-gaps))

- The newer keys (Browse, choosing a plugin and preset, New, Duplicate, Delete, Repeat,
  User) are only partly confirmed on an MPC.
- The keys cover C1 to D♯7. A held key lights and the display names it. Drum mode covers
  the current 16-pad bank, and a drum pad lights while a sequence plays it (most hits, at
  the cost of a slightly slower MPC screen while it plays; it can be switched off). Notes
  a sequence plays on a keys track are not shown.
- Fixed Length, Convert and Accent do nothing, and nothing puts an insert effect on a
  track.

**Launchpad Pro MK3** (the full list is in its [guide](controllers/launchpad-pro-mk3/README.md#caveats))

- Session stays lit in the step view: in DAW mode the Launchpad lights its mode buttons
  itself.
- The step view reads and presses the MPC's step buttons (a script can't read a clip's
  notes or length), so a clip counts as two bars until it has played round once, and
  steps are 16ths in 4/4.
- Snapshots are lost when the MPC software restarts.
- Snapshots, Chord, and Clear / Duplicate haven't been tried by hand yet.

**MPK mini Plus** (more in its [guide](controllers/mpk-mini-plus/README.md#caveats))

- No lights on the MPK's Play and Rec buttons.
- The knobs always drive Q1–Q8, whichever Q-Link bank the MPC shows: a script can't read
  which bank that is.
- Tried only on an MPC One+; which Q-Link index each MPC knob is may differ on other models.

## Contributing

Tried it on another MPC model, OS version, or on Linux/Windows? Please open an issue
with what happened, so the compatibility table can be updated.

Contributions come in through **pull requests**: see [`CONTRIBUTING.md`](CONTRIBUTING.md) for
what one needs (the tests, re-signing an edited script, what was tried on an MPC) and
for how to add a controller. How pull requests are reviewed is in
[`docs/reviewing.md`](docs/reviewing.md).

## Disclaimer

This is an independent community project, **not affiliated with or endorsed by Akai
Professional, inMusic, Ableton or Novation**. "Akai", "MPC" and "APC" are trademarks of
the first two, "Ableton" and "Push" of Ableton, "Novation" and "Launchpad" of Focusrite
Audio Engineering. It uses the controller-script feature built
into MPC OS and changes nothing on the MPC beyond adding one folder of files per
controller. The Push 2's folder includes a helper program that runs on the MPC, and a
small library that the MPC software loads to start it. Turning on Developer SSH and
installing third-party scripts is **at your own risk**; the software comes with no
warranty (see [`LICENSE`](LICENSE)).

## Credits & licence

MIT — see [`LICENSE`](LICENSE).

- The **APC mini mk2** script and the signing tool started from **Dara Gallagher's**
  [`mpc_tools`](https://github.com/daragallagher/mpc_tools) (MIT) and were then
  extended here. The signer's seed method is from **Eurikon**'s open-mpc plugin manager
  (MIT). See [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
- The **Push 2** script and its helper were written here. The built helper contains
  Go's `golang.org/x/image` and `golang.org/x/text` libraries (BSD licence, in
  [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md)) and fonts under the SIL Open
  Font License ([list](controllers/push-2/helper/fonts/README.md)).
- The **Launchpad Pro MK3** script was written here, with patterns from the APC mini mk2
  script. Its MIDI is from Novation's *Launchpad Pro [MK3] Programmer's Reference Manual*.
