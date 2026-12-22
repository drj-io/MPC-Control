# MPC controller scripts (MPC OS 3.10.1)

(MPC OS 3.11.0 is the same for everything here, as far as checked on 2026-12-18:
[testing.md](testing.md#mpc-os-311012--mpc-live-iii-2026-12-18).)

MPC OS 3.10.1 has a built-in **Lua controller-script layer** for control surfaces.
A script is an `.ini` + `.lua` pair in a `Devices/<folder>/`. The MPC app loads it at
start and, when a matching MIDI device is connected, runs it inside the app — so a
control surface can both drive the MPC and show its state on LEDs, with no computer
in the signal path. This is the mechanism the APC mini mk2 script uses.

## Where scripts live

The app scans two locations:

- **Factory:** `/usr/share/Akai/SME0/Devices/Akai/` (e.g. `mpkMiniMkIV.lua`, a good
  second reference for the API — a full working clip-launch script).
- **User:** `<MPC Documents>/Devices/<folder>/`. On **Gen2** hardware (MPC XL, Live
  III, One+ …) MPC Documents is on **`/nvme`**, so the path is
  **`/nvme/MPC Documents/Devices/<folder>/`**. (`/storage/...`, seen in some community
  docs, is a different model's layout and is an empty, unused directory on the XL.)

Files on `/nvme` **persist across reboots**, so the controller survives power cycles —
unlike the `remote` add-in, whose preload lives on `/run` (tmpfs) and is lost on
reboot. You only need to restart the MPC app after you *change* a script file.

## The `.ini` descriptor

```ini
[info]
device=APC mini mk2
manufacturer=Akai
input=<name the script uses>,<match substring>
output=<name the script uses>,<match substring>
script=apcMiniMk2.lua
scriptVersion=1.0
checksum=<sha256(lua bytes + firmware seed)>
```

- `input=`/`output=` bind the script's logical port names to real MIDI ports whose
  name *starts with* the match. Multiple lines = multiple ports. The name is the one the
  MPC shows, the ALSA client's name and the port's (`Launchpad Pro MK3 LPProMK3 DAW` for
  client "Launchpad Pro MK3", port "LPProMK3 DAW"). On the MPC Live III (3.11.0.12,
  2026-12-18) the match `LPProMK3 DAW`, the end of that name, bound nothing (no OnLoad);
  `Launchpad Pro MK3 LPProMK3 DAW` bound the port. Earlier notes here said "contains":
  every match that had worked began at the start of the name.
- `checksum=` is an integrity field: the MPC loads the script only if it equals
  `sha256(<lua bytes> + <36-byte seed>)`, where the seed is a constant baked
  (obfuscated) into the MPC firmware. **It covers only the `.lua`** — editing `.ini`
  fields (port names etc.) needs no re-sign; editing the `.lua` does. See
  [`../tools/README.md`](../tools/README.md).

## The Lua environment

Probed on the MPC XL, MPC OS 3.10.1.12, on 2026-12-09 by logging from a signed test
copy of the script:

- **Lua 5.4.**
- **No `io` and no `os`**: both are `nil`, so a script can't open or write files with
  them. Also absent: `coroutine`, `utf8`. The MPC program does contain both libraries
  (their function names, `popen`, `execute`, `tmpname`, are in `/usr/bin/MPC`, Lua 5.4.7),
  but they are never opened: `package.loaded` holds only `OrderedTable`, `base`, `debug`,
  `json`, `json-ordered`, `math`, `package`, `string` and `table` (MPC XL, 2026-12-10,
  logged by the Push 2 script, which looks there for a way to start its display helper).
  **So by itself a script cannot run a program or start a process.** What is left is
  `package.loadlib`, which loads a native library into the MPC software itself. No Lua
  library is installed on the MPC to link against, so such a library can't use Lua's API;
  a function that ignores the Lua state and returns 0 needs none. The Push 2 script
  starts its display helper that way (seen on the MPC XL, 2026-12-10): see
  [push-2-display.md](push-2-display.md#starting-after-a-power-on).
  The MPC's own way to run a program is outside the script layer: with developer mode on,
  the MPC software offers to run an `autorun.sh` found in the root of a drive (as root,
  through a transient `autorun-sh.service`). It did not offer it after a power-on for
  drives that were already in.
- **Present:** `string`, `table`, `math`, `debug`, `package`, `require`, `load`,
  **`loadfile`**, `dofile`, `pcall`/`xpcall`, `print` (goes to the journal), plus the
  MPC's own `JSON`, `GetScript`, `console` and the `property_*` / `signal_*`
  constructors.
- `debug.getinfo(1, "S").source` is the path the MPC loaded the script from, e.g.
  `@/nvme/MPC Documents/Devices/APC mini mk2/apcMiniMk2.lua`, so a script can find its
  own folder.
- The device table (`apcMiniMk2`) holds the script's own entry points plus
  `clipMatrixAperture`, `mappings`, `midiOut`, `timer`, `Help` and `ResetControls`.
- Other files in the device folder are ignored by the MPC's scan; they don't stop the
  script loading.
- **`OnLoad` runs every time the device is plugged in**, not only at MPC start:
  unplugging and replugging the APC logged `ready` again each time. The `.lua` itself
  is only read when the MPC software starts.

### Settings without re-signing

Because the checksum covers every byte of the `.lua`, an install-time choice can't be
written into the script. The only way a script can read a file is `loadfile`, so the
APC script keeps its settings in a **`settings.txt` beside the script, read as Lua**:

```
faderTakeover = pickup
```

`loadSettings` in the script loads it with `loadfile(path, "t", env)`: text only, and
in an environment table of its own, so the file can't reach `mpc`, the device table or
the script's state. The environment's `__index` returns the name it is asked for, which
makes a bare word stand for itself, so values need no quotes (`"pickup"` works too).
A missing file, a file that isn't valid Lua, or an unknown value leaves the default,
and the reason is logged. The script reads it when the file is loaded and again in
`OnLoad`, so an edited `settings.txt` applies on the next replug of the APC.

## The clip-matrix API (what the script talks to)

The MPC app exposes a `clipMatrixAperture` object — an 8×8-ish movable window onto the
clip matrix (the matrix itself can be up to 16×16). Key members observed in the MPC
binary and the factory script:

**Window / setup**
- `SetColumns(n)`, `SetRows(n)` — window size (≤ 16×16).
- `SetFollowsTUI(bool)` — whether the window tracks the on-screen view (the APC script
  drives its own window, so it sets this false and moves the window itself).
- `MoveToColumn(...)`, `Bank*` / move helpers — scroll the window (Shift + arrows).

**Actions**
- `TriggerClip(col, row)` — launch/stop a clip (respecting launch quantize/mode).
- `TriggerRow(row)` — launch a scene (whole row).
- `StopClipsOnTrack(col)` — stop a track's clips.
- `SelectClip(col, row)` / `SelectTrack(col)` — move selection.

**Listenable properties (free to read; drive the LEDs)**
- `clipProperties[col][row].Colour` — the clip's colour.
- `clipProperties[col][row].State` — the state enum (see
  [`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)).
- `clipProperties[col][row].Selected` — selection flag.
- `sceneProperties[row].State` — scene state (for the scene-button LEDs).

Property reads are free; the script repaints a pad from a property listener rather
than polling.

**MIDI in/out.** The script's `mappings.script` routes input to handlers:
`AddNoteToScript(ch, note)` / `AddCCToScript(ch, cc)` send matching notes/CCs to
`HandleMIDINoteOn` / `HandleMIDINoteOff` / `HandleMIDICC`. For SysEx there is no
per-message mapping: `SetHandleSysex(true)` makes incoming SysEx go to
`HandleMIDISysex(sysexChars)` (and be consumed; `false` lets it pass through).
`sysexChars` is the inner bytes **without** the `F0`/`F7` framing. Output is
`midiOut.SendMIDINoteOn(channel, note, velocity, portIndex)` and
`midiOut.SendMIDISysex(bytes, portIndex)` — `bytes` likewise without `F0`/`F7`. The
APC mini mk2 pad-mode handling uses exactly this (see
[`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)).

A note maps to **one** target — the script, an MPC pad, or a Q-Link — never several,
so switching a control's job means removing the old mapping and adding the new one.
And a note the script does **not** map falls through to the MPC's normal input routing
(e.g. to the current track), which is how note mode plays the instrument.

**Playing the MPC's pads (drum mode).** `mappings.pads.AddNoteToMpcPad(ch, note,
padIndex)` routes an incoming note to MPC pad `padIndex` (0–15 = the current pad bank),
so hitting it is like hitting that pad on the MPC — it plays the current program (a kit,
or a melodic program in Pad Perform). `RemoveNoteToMpcPad(ch, note)` undoes it. The pad
colours are read from `mpc.controlSurface.pads[i].Colour` (listenable). There is **no**
`IsPressed` property on those pad objects in 3.10.1.12 (indexing it returns nil), so a
script can't flash a pad on hit. (There is also
`AddNoteToMpcPadQuadrant` for an 8×8 of all four banks, not yet used here.)

**Faders → Q-Links (device mode).**
`mappings.controlSurface.qlinks.AddAbsoluteCCToQLink(ch, cc, qlinkIndex)` maps a CC
directly to a Q-Link, setting it to the normalised CC value (smooth);
`RemoveAbsoluteCCToQLink(ch, cc)` undoes it. (`AddInfiniteCCToQLink` is the relative /
endless-encoder variant the factory MPK uses for its knobs.)

**Track volume** is a **linear gain** written to `track.Volume.value` (0..1); the
read-only `track.VolumeDB` documents the MPC's "square with boost" fader law, so the
script squares the fader position for a natural feel (see
[`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)).

## Finding out what the API offers

The MPC program carries its own description of the script API: each function and
property name sits next to its parameter names and a sentence of help text. On the MPC:

```
strings -n 3 /usr/bin/MPC > /tmp/s.txt
grep -n -B2 -A4 '^SendMIDICC$' /tmp/s.txt      # then read around that line number
```

Not all of it is reachable from a device script (parts belong to Akai's own test
automation), so a call found this way still needs trying on the MPC.

What follows comes from that help text. On 2026-12-09 a probe in the Push 2 script
confirmed, on the MPC XL (3.10.1.12), that the functions named here exist and read back
the property values quoted. How the functions *behave* is the help text's word until the
Push 2 hardware checklist ([`testing-push-2.md`](testing-push-2.md)) has exercised them.

**MIDI out.** `midiOut.SendMIDINoteOn`, `SendMIDINoteOff` and `SendMIDICC` all take
`(channel, number, value, outputIndex)`; `outputIndex` counts the `output=` lines of the
`.ini` from 0. The stock scripts never send a CC, but it is there (the Push 2 needs it
for its button lights).

**Handlers.** Only notes, CCs and sysex can reach a script. There is no handler for pitch
bend, channel pressure or polyphonic aftertouch: those always carry on to the MPC's
normal input routing (the current track).

**The timer** repeats: after `timer.Start(ms)`, `HandleTimer` is called every `ms` until
`timer.Stop()`. `timer.Now()` is the low 32 bits of the milliseconds since 1970 (MPC XL,
2026-12-10: it read 1647326409 when the clock's milliseconds were 1796943656137), so it
goes round every 49 days: take differences with `& 0xFFFFFFFF`.

**Q-Links.** `AddInfiniteCCToQLink(ch, cc, qlinkIndex)` expects a relative encoder that
sends 1-63 for clockwise and 64-127 for anticlockwise. `SetInfiniteCCMagnitude(n)` scales
how far each step moves, `SetQLinkFineAdjust(bool)` switches fine adjustment.
`mpc.controlSurface.qlinks.GetNumQLinks()` is 16 on the XL.

**Controls.** `mappings.controlSurface.AddCCToControl(ch, cc, "Tap Tempo")` (and
`AddNoteToControl`) map straight to one of the MPC's own controls by name.
`IsControlMapped(name)` tells a real name from a made-up one, once a CC is mapped to it:
it is `false` for every name before, `true` afterwards for a name the MPC knows, and
still `false` for one it doesn't (MPC XL, 2026-12-10, with a spare CC that was unmapped
again).
- **Names the MPC knows:** `Tap Tempo`, `Sixteen Level`, `Erase`, `Sounds`, `Browser`,
  `Track Mixer`, `Pad Mixer`, `Matrix`, `Track Edit`, `Step Seq`, `Next Seq`,
  `Track Mute`, `Pad Mute`, `Track +`, `Track -`, `Copy`, `Undo`, `Loop On`, `Metronome`,
  `Arp Latch`, `Chord`, `Global Automation`, `Sampler`, `Q-Links`, `Zoom`, `Tune`,
  `Stem`, `Chop`, `Save`, `Enter`, `-/+`.
- **Not names:** `Note Repeat`, `Full Level`, `16 Level`, `16 Levels`, `Main`, `Menu`,
  `Browse`, `Shift`, `Play`, `Stop`, `Rec`, `Overdub`, `Play Start`, `Locate`.

Only Tap Tempo has been seen to *work* so far; the Push 2 script maps User and (in Note
mode) Delete this way.

**The MPC's buttons as objects.** `mpc.controlSurface.<id>` is a table for each of the
MPC's own buttons, with `Hold()` ("Keeps the button held down until release is called.
Make sure to call release!"), `Release()`, `Press()` and `DoublePress()` (listed for
`noteRepeat` and `main` on the MPC XL, 2026-12-10). `dataDial` also has `Twist`;
`touchStrip` has `Hold`, `Move`, `Release`; `pads` has `Press`, `Release`, `Tap` and
`…Virtual` forms of each. `mpc.tui` has `MouseDown`, `MouseDrag` and `MouseUp`. On the MPC XL the ids are, among others: `main`, `menu`, `browser`,
`trackMixer`, `padMixer`, `matrix`, `grid`, `programEdit`, `sampler`, `sampleEdit`,
`stepSeq`, `nextSeq`, `trackMute`, `padMute`, `noteRepeat`, `fullLevel`, `sixteenLevel`,
`erase`, `copy`, `undo`, `shift`, `play`, `playStart`, `stop`, `record`, `overdub`,
`locate`, `barBack`, `barForward`, `bank1`…`bank4`, `cursorUp/Down/Left/Right`,
`dataDial`, `inc`, `dec`, `enter`, `plusMinus`, `fKey1`…`fKey6`, `keypad1`…, `sounds`,
`loopOn`, `metronome`, `arp`, `arpLatch`, `chord`, `trackInc`, `trackDec`, `tapTempo`,
`save`, `window`, `zoom`, `tune`. The Push 2 script holds `noteRepeat` while Repeat is
down, because it has no control name (not yet tried by hand; `fullLevel` could be held
the same way, and was for the Accent key until that was taken out). `Press()` and `dataDial.Twist()` do work from a device script: see
[Working the MPC's own screen](#working-the-mpcs-own-screen-mpc-xl-2026-12-10).

**Pads.** `mpc.controlSurface.pads.CurrentBank` is the pad bank, 0 for bank A. Writing
it changes the bank on the MPC (confirmed on the MPC XL, 2026-12-09); the highest value
it took there was 3, and a write past that left it at 3 with no error. On an MPC Live
III with a drum track current (2026-12-13) it took 0 to 7, banks A to H, and a write of
8 or 9 left it at 7; `pads.SetCurrentBank(7)` and `GetCurrentBank()` do the same. (What
the current track was on the XL that day was not noted.) There, in bank H,
`pads.Press(1, 0.01)` made `LastHitPad()` read 113 (H01; the velocity read back as
0.01), a `project.Load` of a sample then went to that pad and `Undo` took it back, and
the same soft press in bank A made it read 1 again. A press and a release add nothing
to the undo history. `pads.NumBanks` reads
`nil`. `pads.LightRGBColor(n)` (n from 1 to 64) returns text like `{ff0000}`, and
`pads.IsPadVisible(n)` a boolean: pad 17 was not visible with bank 3 current, so these
"virtual pads" look like the pads of banks A to D counted straight through.
`mappings.pads.AddNoteToVirtualPad(ch, note, index)` takes indices 0 to 63. On a plugin
track, with every Push pad mapped to the virtual pad of the same position, the pads
sounded the same notes as unmapped (36 to 99), so virtual pad *n* plays note 36 + *n*
there, whatever the current bank. This is the only way found for a script to decide
which note a pad plays: there is no function to change a note or to send one to a track.
Several controller pads may be mapped to one virtual pad (confirmed). The Push 2 script
builds its scales and layouts on this. The other way round doesn't work: calling
`AddNoteToVirtualPad` three times for one controller pad, with three indices, raises no
error, but the pad does not then play the three together (MPC XL, 2026-12-09; reported as
"chords don't work", what a pad did sound was not noted). So a script can't make a chord
pad.
`mappings.pads.AddNoteToMpcPadQuadrant(ch, note, padIndex, quadrantIndex)` maps a note to
one zone of a pad: see [A pad's layers and zones](#a-pads-layers-and-zones-mpc-live-iii-2026-12-13).

**Virtual pad *n* is note 36 + *n* only in one setting of the MPC's Pad Perform.** Pad
Perform (the NOTES button) decides what the MPC's pads play on a plugin or keygroup
track, and the virtual pads follow it. It has no "off": its types are Chromatic, Notes,
Chords, Chromatic Chords, Progressions and Custom, each with a root, an octave and a
"Banks" choice (Continuous, or each bank starting again on the root, the 2nd, 3rd, 4th or
5th). On 2026-12-10 it was set to Notes, C Major, "Start on root note" in a new project
(bank C's pads read C4, D4, E4… in its window), and the Push 2's keys, built on 36 + *n*,
played wrong and repeated notes. Even on Chromatic, "Start on root note" repeats notes
from bank to bank (bank C then read C2, C#2, D2…). Nothing in the script API reads or sets
any of it: there is no `mpc.padPerform`, `mpc.controlSurface.padPerform` is only the
button, and a pad object has nothing but its colour. The one trace is
`pads.LightRGBColor(n)`: with Notes, C Major it read `{ff0000}` for pads 1, 8, 15 and 17
(the roots; the second bank starts on one again) and `{ffff00}` for the rest. `pads.virtual`
has 128 entries (0 to 127), `CurrentPopup` reads `Pad Perform` while its window is open.

**So a script that wants its own notes needs a keyboard, and a program on the MPC can be
one.** The MPC software finds its MIDI devices in the kernel's sequencer (ALSA,
`/dev/snd/seq`; `/proc/asound/seq/clients` lists them), and takes every readable port
there as a MIDI input, whoever made it: a client "Push 2" with a port "Keys" was
connected to within a second and a half and named "Push 2 Keys", with no window on the
MPC's screen (MPC XL, 2026-12-10). A port may also have several listeners, so a program
can hear a controller's port beside the MPC software. The Push 2's display helper does
both to play the Push's keys: see
[`push-2-display.md`](push-2-display.md#the-helper-as-a-midi-keyboard).

**A script can read a file anywhere with `loadfile`**, not only beside itself:
`loadfile("/tmp/push2-keys.lua", "t", {})` read a file in the MPC's memory-only `/tmp`,
and a missing file gives `nil` (MPC XL, 2026-12-10). The Push 2 script learns that way
whether the helper's keyboard is running.

**Files.** The MPC program contains help text for an `mpc.filesystem` with `Write`,
`Read`, `Remove` and `FileSizeMB`, but a controller script doesn't get them: there,
`mpc.filesystem` is a table whose only member is `Help` (logged on the MPC XL,
2026-12-09). `loadfile` remains the only way to read a file and there is no way to write
one, so a script's only outputs are MIDI and `print`.

**Tracks.** A track object (`mpc.tracks.normalTracks[i]`, `masterTracks[0]`) has
`Type` (a word: `Drum`, `Plugin`, `Keygroup`, `Clip`, `MIDI`, `CV`, `Audio`), `Name`,
`Colour`, `Volume`, `Pan`, `Send1`…`Send4` (numbers), `Mute`, `Solo`, `RecArm`
(booleans) and the functions `SetMute`, `SetSolo`, `SetRecArm`. Straight after the MPC
software starts, `normalTracks.Count` read **0** although track 0 could already be read:
the project isn't loaded yet when `OnLoad` runs at start-up, so a script must not assume
the track list is complete then.

**The window.** Besides the members above, the aperture has `CanMoveLeft/Right/Up/Down`
and `OriginX/OriginY` (properties), `BankLeft/Right/Up/Down()` and `trackProperties[col]`
(`Colour`, `Name`, `Selected`, `State`, and a `Type` that reads like `1:1:0`, not a word).
By the help text the `Bank` calls move by a whole window. On the MPC XL, Push 2 buttons
calling them were reported to do nothing, and no error was logged; how big the matrix was
at the time wasn't recorded, so this may be "not enough room for a whole window" and not
"never works". The Push 2 script now takes single steps with `MoveLeft(1)` and the like,
which stop at the edge.

**Transport and project.** `mpc.sequencer`: `Playing`, `Loop`, `MetronomeEnabled`,
`quantiser.Enabled` (booleans), `RecordState` and `OverdubState` (0 off, 1 primed,
2 running), and `TogglePlay()`, `TogglePlayStart()`, `Stop()`, `Record()`, `Overdub()`.
`mpc.project.BPM` can be written. `mpc.project.GlobalAutomationFilterType` is `Off`,
`Read` or `Write`; `AdvanceGlobalAutomationFilterType()` steps it.
`mpc.commandManager.Undo()` / `Redo()`. `mpc.ui.ShowTUIFeedback(text)` shows a short
message on the MPC's screen.

### There, not yet tried

Read from the help text on the MPC XL (3.10.1.12), 2026-12-10, for the Push 2's keys, and
then looked for from the Push 2 script (a probe that listed each table's members). What
is said to exist below was listed there; what a function *does* is still the help text's
word until the Push 2 checklist rows 38 to 45 have been run. Akai's scripts use none of it.
The help text also names things a script does **not** get: those are marked.

- **Screens.** `mpc.engineMode` has `RequestModeChange(modeName)` ("may fail if the
  specified mode does not exist, or it is not permitted to enter said mode given the
  current state of the application"), `CurrentMode` and `CurrentPopup` (properties) and
  `GetCurrentMode()`, `GetCurrentPopup()`. On the Main screen `CurrentMode` read
  `Main Mode` and `CurrentPopup` read `No Popup`, so the names are the ones shown to the
  user, with spaces. **Not there:** `GetAvailableModes` and `SetCurrentMode`, so a script
  can't ask for the list. Names in the program next to `Main Mode`: `Track View`,
  `Next Sequence`, `Q-Link Edit`, `Step Sequencer`, `List Edit`, `MIDI Control`,
  `Looper`, `Clip Matrix`, `Clip Editor`, `Grid View`; elsewhere `Browser`,
  `Channel Mixer`, `Pad Mixer`, `Track Edit`, `Sample Edit`. The Push 2 script tries a
  screen's likely names in turn and keeps the one after which `CurrentMode` reads it.
- **Clips.** `mpc.clipMatrix`: `CreateClip` ("Create a clip in an empty slot"), `HasClip`,
  `DeleteClip`, `EditClip`, `CopyClip(fromColumn, fromRow, toColumn, toRow)`,
  `GetSelectedClipColumn()`, `GetSelectedClipRow()`. Coordinates are the whole matrix's,
  not the window's: the aperture's `ToGlobalColumn(localIndex)` and `ToGlobalRow` convert,
  and `GetGlobalRows()` is the matrix's height.
- **Rows and tracks.** `InsertRows(numRows)`, `InsertRowAndCapture` ("Inserts a row
  capturing the contents of the previous row"; no parameter names given), `ClearRow`,
  `DeleteRow`, `CopyRow`, `SelectRow(rowIndex)`; `CreateDrumTrack`, `CreateAudioTrack`,
  `CreatePluginTrack`, `CreateKeygroupTrack`, `CreateMidiTrack`, `DeleteTrack`,
  `CopyTrack(fromIndex, toIndex)`.
- **Recording.** `mpc.sequencer.quantiser` has `GetSwing()` / `SetSwing()`,
  `GetTimeDivision()` / `SetTimeDivision(text)`, `GetStrength`, `GetWindow`, `GetShift`
  and their setters beside `Enabled`. `mpc.sequencer` has `JumpToBeginning`, `JumpToEnd`,
  `JumpByBar(deltaBars)`, `JumpByBeat`, `BarBack`, `BarForward`, `Locate`,
  `GetCountInEnable()` / `SetCountInEnable()`, `PlayheadPosition`. `GetCountInEnable()`
  returns a boolean (`true` on an MPC Live III, 2026-12-12, in under a millisecond);
  `SetCountInEnable(on)` is "Sets the recording count-in on/off" by its help text and
  has not been called yet (the Push 2 script does on Shift + Metronome). There is no
  property for the count-in to listen to: `CountInEnabled` is among the recorder
  properties the help text lists, but neither `mpc.sequencer` nor `recorderProperties`
  has it.
  `mpc.sequencer.recorderProperties` has only `EnablePunchIn`, `SetPunchInStartBBP` and
  `SetPunchInEndBBP`. **Not there:** `FixedLengthRecording` and the rest of the "sequence
  recorder properties" the help text lists (`RecordTo`, `RecordAtLoopStart`…), and the
  quantiser's `SwingLevel` property.
- **Popups.** `mpc.ui.popups.GetButtons()` ("the names of the available buttons to
  press"), `PushButton(buttonName)`, `ShowInfoPopup(title, content)`,
  `CloseCurrentPopup()`.
- **Files and sounds.** `mpc.project` has `Load(filepath)` ("Loads a file at the given
  path"), `LoadTrack(filepath, loadClips, loadArrange)` for an `.xtk` track file,
  `LoadSequence`, `New`, `Save`, `SaveTrack`. `mpc.samples` is the sample pool
  (`AddSample(filePath)`, `GetSampleNames`…). `mpc.tracks.currentTrack` has
  `PluginPresetName`, `PluginPresetIndex` (and `SetPluginPresetIndex`),
  `NextPluginPreset()`, `PrevPluginPreset()`, `GetPluginPresetNamePreview(index)`, and
  `Next()` / `Previous()` for the current track itself; `mpc.tracks` has `CreateTrack`,
  `Remove` and getters and setters by track name. (`mpc.engine` has `Quit`: not for a
  controller script.) Nothing was found that lists the MPC's files,
  plugins or sounds: `mpc.tracks` and the track objects were listed in full. But
  `mpc.project.Load` does put a plugin on a track, given one of the plugin's preset
  files: see the next section.

### Working the MPC's own screen (MPC XL, 2026-12-10)

Tried one call at a time from a console in the Push 2 script (a file of Lua beside the
script, read by the script's timer about once a second and run inside the MPC software,
what it returned going to the journal), with screenshots between the calls. The console
was in the script's test builds from 2026-12-10 to 2026-12-12 only: the script as it is
now reads no such file.

- **Touches.** `mpc.tui.MouseDown(x, y)` then `MouseUp(x, y)` is a tap on the
  touchscreen, in pixels of the upright 1280 × 800 screen. A tap at (340, 484) on the
  Main screen puts the focus on the PLUGIN field of a plugin track. The Main screen was
  seen laid out two ways that day (the track's fields in a column on the left, with PRESET
  at about (340, 584); and across the lower half, with PLUGIN from about (302, 420) to
  (886, 510)): that point is inside the PLUGIN field in both.
- **Buttons.** `mpc.controlSurface.<id>.Press()` presses that button, and
  `dataDial.Twist(n)` turns the dial `n` clicks. Both take effect a moment *after* the
  call returns, so what they changed can't be read back in the same call.
- **A button is whatever the screen makes it.** `fKey5` is SELECT in the plugin list and
  MUTE on the Main screen (found by muting a track by mistake). A script that presses
  buttons must check what the MPC shows first, every time.
- **What is open.** `mpc.engineMode.CurrentPopup` reads `No Popup`, `New Plugin` (the
  list of plugins) or, for instance, `Insert Effect Parameter Edit`. `CurrentMode`
  changes at once on `RequestModeChange`.
- **The list of plugins** (how the Push 2 script chose a plugin until 2026-12-11; it no
  longer does). With the PLUGIN field in focus, `dataDial.Press()` opens the
  MPC's list (`CurrentPopup` = `New Plugin`), `dataDial.Twist` moves through it,
  `fKey5.Press()` is SELECT and `fKey4.Press()` is CLOSE. The whole opening (make the
  track, `RequestModeChange("Main Mode")`, the tap, the dial press) can be sent in one
  call. `mpc.ui.popups.GetButtons()` is empty for this window, so `PushButton` is no use
  there.
- **The Browser.** `RequestModeChange("Browser")` shows it. There `dataDial.Twist` moves
  through the files and folders (the first click chooses the first row; a folder just
  opened has no row chosen), `fKey6.Press()` is OPEN on a folder (LOAD on a file: by its
  label, not tried), `cursorLeft.Press()` goes up a folder and `cursorRight.Press()`
  opens one. `fKey3` (AUDITION) opens a small panel of audition settings, which
  `CurrentPopup` does not report (it still reads `No Popup`) and which a second F3 does
  not close; a tap elsewhere does. F1 is SAMPLE ASSIGN and F2 plays the chosen file (by
  their labels, not tried).
- **Making tracks.** `mpc.clipMatrix.CreatePluginTrack()` made "Plugin 001" with the
  plugin Fabric and made it the current track, in the same call.
- **Presets.** Only `mpc.tracks.currentTrack` has them (`normalTracks[i]` does not).
  `PluginPresetIndex` counts from 0, `PluginPresetName` is its name, and
  `GetPluginPresetNamePreview(i)` names any preset without loading it: `0: Awakening`,
  `1: Melancholy Octaves`… A number past either end gives the nearest name, so the last
  name repeats; there is no count. On a track that isn't a plugin track the index is 0
  and the name empty. `NextPluginPreset()` loads the next preset (seen from the
  Push 2 script: nine steps, the index and the names following each); `PrevPluginPreset()`
  has not been called yet.
- **Nothing answers for itself.** Every `Help()` returned nil and printed nothing.
- **`mpc.project.Load(path)` with a plugin's preset file puts that plugin on the current
  track** (MPC Live III, 2026-12-11, from the same console). With a plugin track current
  whose plugin was Fabric XL, `Load("/synths/Synths/AIR Music Technology - MPC - Hype/Presets/0000-Almighty.xpl")`
  returned `true`; a moment later the MPC's Main screen named the plugin Hype, and the
  track's preset list was Hype's. The same with a plugin from a plugged-in drive
  (`/media/<drive>/Synths/Native Instruments - Qubiq - Nacht/Presets/000-King Kobra.xpl`):
  the track's plugin was Nacht and its preset "King Kobra", preset number 0. No window
  opened on the MPC either time. After the Hype file the track's preset read
  `14 Dyno Supersaw`, not the file's own name: the MPC names the preset its state
  matches. `mpc.project` in full, as listed that day: `Load`, `LoadSequence`,
  `LoadTrack`, `New`, `Save`, `SaveTrack`, `SaveTrackFXRack`,
  `ImportMpc2ProjectToClips`, `ImportMpc2ProjectToSequences`, `BPM` (`GetBPM`,
  `SetBPM`) and the global automation filter. **`Load` takes any file**, a project
  among them by its help text ("Loads a file at the given path"), so a script must
  check what it hands over: the Push 2 script only ever passes a path that ends in one
  of the kinds it knows, never a project. For samples and track files see
  [Loading a file](#loading-a-file-mpc-live-iii-2026-12-11). Not tried: `Load` with a
  project, with a window open on the MPC, a preset on a track that isn't a plugin track,
  or a plugin that isn't activated.
- **The names in the list** are nowhere in the API, but they are on the MPC's disk: each
  plugin is a folder of preset files (`.xpl`, XML that names the plugin, its maker and
  whether it is an instrument). A program beside the MPC software can list them:
  [push-2-display.md](push-2-display.md#the-list-of-instruments). They can also be read
  off the screen through the display driver, which is how the Push 2 did it at first
  ([push-2-display.md](push-2-display.md#no-picture-of-the-mpcs-screen)); it no longer
  does.
- **Track files** (`Factory Tracks/*.xtd`, `.xty`; also `.xtp`, `.xtk`, `.xtm`, `.xta`
  by the program's own lists of file types) are gzipped text: a few header lines
  (`ACVS`, a version, `SerialisableTrackData`, `json`) and then JSON. Not used here.
- **Third-party plugins** (not Akai's own) are also named in
  `/data/Settings/MPC/MPC.settings`, under `pluginList-arm-64bit`, with their maker and
  whether each is an instrument. The built-in ones are not in that file, and a script
  can't read it anyway.

### Loading a file (MPC Live III, 2026-12-11)

From the same console, on a project with no clips, with a plugin track current:

- **A sample.** `mpc.project.Load("<…>/Trap-Kick-Kick.wav")` returned `true`, the sample
  was in the project's samples (`mpc.samples.GetSampleNames()`), and the MPC's screen
  said "Loaded Trap-Kick-Kick". With a plugin track current it is not put on a pad.
  **With a drum track current it is**: see
  [A sample onto a pad, and hearing it](#a-sample-onto-a-pad-and-hearing-it-mpc-live-iii-2026-12-12).
  `mpc.samples.AddSample(path)` ("Add a sample to the pool") only adds it to the
  project's samples, on either kind of track, and returns nothing.
- **No function names a pad's sample** (looked for on an MPC Live III, 2026-12-12).
  `mpc.samples` has `AddSample`, `GetSampleMetadata`, `GetSampleNames`, `RemoveAll` and
  `RemoveSample` and nothing else; a pad (`mpc.controlSurface.pads[i]`) has only its
  `Colour`; and no function in the program's help text names a pad's or a layer's
  sample. (The sample of a layer is a parameter of the track's instrument, which the
  program calls `kLayer1Sample`; no script function sets a parameter by such a name.)
  What does put a sample on a pad is `project.Load` on a drum track (below).
- **A file that isn't there.** `mpc.samples.AddSample("<…>/no-such-file.wav")` raised
  nothing and returned nothing, and **the MPC opened a window**, "Command failed: Load
  Sample failed", with an OK button (`CurrentPopup` read `MPC Question`). So a load can
  leave a window on the MPC's screen that only a press there, or
  `mpc.ui.popups.PushButton("OK")`, takes away.
- **A track file.** `mpc.project.Load("/usr/share/Akai/SME0/Factory Tracks/Trap-Kit-Default.xtd")`
  returned `true` and **replaced the current track's instrument**: the track "Plugin
  001", a plugin track, became "Trap-Kit-Default", a drum track, in the same place (the
  number of tracks stayed 2), with the kit's eleven samples added to the project. A
  progress window showed while the samples loaded and went away by itself. Nothing asked
  first. Whether Undo takes it back was not tried.
- **By their help text, not tried:** `mpc.project.LoadTrack(filepath, loadClips,
  loadArrange)` ("Load xtk file at filepath, with clips and/or arrange data"),
  `LoadSequence(filepath, loadProgram, replaceProject)` ("Load a sxq file. Flags
  determine if this will load an associated program and whether the load will replace
  the existing project"), `mpc.samples.RemoveSample`, `GetSampleMetadata(name)`.
- `mpc.samples.GetSampleNames()` returns a list that is read by number, from 1, with
  `#`; `pairs` gives nothing.
- `mpc.ui.popups` has `CloseCurrentPopup`, `GetButtons`, `PushButton`, `ShowInfoPopup`.
  `GetButtons()` for that window was the one name `OK`, and `PushButton("OK")` closed it.
- `mpc.commandManager` has `Undo`, `Redo`, `CanUndo`, `CanRedo`, `NumCommands`,
  `UndoToIndex` and `Reset`. Only `CanUndo()` and `CanRedo()` were called.
- Nothing plays a file: no audition or preview was found in the API or in the program's
  help text (looked for again on 2026-12-12: the only audition there is the MPC
  Browser's own, with its settings `SampleFileAuditionAutoPlay` and so on). A program
  beside the MPC software can't play one either: the MPC Live III has one sound device
  with one playback stream (`/proc/asound/pcm`: `00-00: USB Audio : playback 1`), and
  the MPC software holds it. There is no sound server and no second device to play
  through. A sample can be heard all the same, by putting it on a drum pad and pressing
  the pad: see the next section.

### A sample onto a pad, and hearing it (MPC Live III, 2026-12-12)

Tried one call at a time from the test console, on a new project with a drum track
current and factory samples, with pictures of the MPC's screen between the calls (read
from its display driver). This is what the Push 2's Preview is built on.

- **`mpc.project.Load(<a sample>)` on a drum track puts the sample on the pad that was
  hit last**, in place of what was there. The MPC's screen says "Loaded Trap-Snares-Snare
  onto Pad A01". What was on the pad leaves the project's samples if no other pad plays
  it. The call took about 350 ms, for a 13 000-sample kick as for a 3.4 s loop, and the
  MPC's screen waits meanwhile.
- **`pads.LastHitPad()` is that pad**, counted from 1 through all four banks (after a
  press of pad 3 in bank B it read 19, and the load went to B03). It is an integer.
- **`pads.Press(pad, velocity)` sounds a pad of the current bank** (pad 1 to 16,
  velocity 0 to 1): `IsPressed` then reads true, `Velocity` 0.8, `LightBrightness` 0.90,
  the MPC's meters move and the playhead runs through the pad's waveform on the Main
  screen. `Press(pad)` without a velocity does nothing that could be seen, and neither
  did `Tap(pad)`. `Release(pad)` lets go; a drum pad's sample plays on to its end.
- **`mpc.commandManager.Undo()` takes the load back** (5 ms; the MPC's screen says
  "Undo: Load Sample"): the pad has its earlier sample, or none, and the project's
  samples are as before. `NumCommands()` is the length of the whole history, undone
  commands included, so it does not go down after an undo; a new command takes the
  place of what could be redone. After a load, `NumCommands()` is one more than the
  commands still done and `CanRedo()` is false.
- **Undoing the load of a sample the project already had takes it out of the project.**
  With a sample on pad A06, the same file was loaded onto B03 and that load undone:
  the sample was gone from `GetSampleNames()`, though A06 was still lit as a pad with a
  sound. So a load that is to be undone must never be of a sample that is already
  there.
- **A sounding sample is not cut by the undo**, nor by `mpc.tracks.TrackAllNotesOff(<the
  track's name>)` (the playhead and the meters went on). `mpc.controlSurface.stop.DoublePress()`
  with the MPC stopped does cut it: the playhead and the track's meter were gone in the
  next picture. (Stop pressed twice silences everything on an MPC.)
- **`AddSample` is a command too** (`NumCommands()` went from 4 to 5), so adding a
  sample and removing it again leaves two entries in the history. `RemoveSample(name)`
  returned `true`.
- **The Sample Edit screen** (`RequestModeChange("Sample Edit")`) shows the sample that
  was loaded last with `Load`, not one added with `AddSample`. There, in its Trim view,
  `pads.Press(10, 0.8)` plays the sample from its start (the playhead crossed the
  waveform), and it played on after the release. Not used: it takes over the MPC's
  screen, and on a drum track the load has put the sample on a pad anyway.
- Not tried: `Load` with a keygroup, audio or MIDI track current; a pad whose sample
  plays only while it is held; `Press` while the MPC records (it would be expected to
  record the hit).

### The MPC's own Browser, driven by a script (MPC Live III, 2026-12-13)

Looked at for a preview that doesn't borrow a pad. From the test console, with pictures of
the MPC's screen and the files' access times (the internal drive is exFAT, mounted
`relatime`: the first read after a write moves a file's access time on).

- **Its ▶ (F2) is a switch, not a play button**: "play when chosen". While it is on, the
  Browser plays the chosen file when the choice changes, and **each time ▶ goes on it
  plays the chosen file, read afresh from disk**: three times in a row with the file
  rewritten in between, each was read within about 30 ms. Off and on in one call work.
  With ▶ off, choosing a file reads nothing. On, it shows pale blue `(199, 205, 225)`;
  off, the screen's dark `(23, 23, 23)`.
- **AUDITION (F3)** opens a small panel with a level and AUTO, SYNC and WARP switches,
  which `CurrentPopup` does not report; a tap on the empty list closes it.
- **The list is sorted as the user chose** (out of the box: Modified, newest first), so
  a rewritten file moves to the top, and a row number is no name.
- **Places tab** at (89, 147), its first place **User** (the drive `/nvme`) at
  (130, 224). A tap on a place that is already the current one does nothing.
  `cursorLeft` goes up a folder and stops at the top of the place (eight in one call
  work); `dataDial.Twist(-99)` chooses the first row; `cursorRight` opens a folder;
  choosing a row in a folder just opened needs a call of its own.
- The five location buttons at the top (1 to 5) are the user's; 5 was
  `[User] MPC Documents/Tracks`. Not used.
- Nothing about the Browser can be read by a script: not its folder, its choice or its
  switches. The screen and the access times were the only ways to tell.

### A pad's layers and zones (MPC Live III, 2026-12-13)

Looked at for "Load to zone": putting a sample in one layer of a drum pad, and making
each layer answer to one of the pad's four zones. Tried from the test console on a
scratch drum track, with pictures of the MPC's screen read from its display driver.

- **`Load` always fills layer 1** of the pad hit last (a second load replaced the
  first). No script function names a layer.
- **Track Edit** (`RequestModeChange("Track Edit")`) shows the pad hit last. Its second
  tab, pressed with `mpc.controlSurface.fKey2.Press()`, has four pages, and each more
  press shows the next: the sample's waveform, **Tune/Mix**, **Velocity**, **Random**.
  From another tab the press lands on the waveform page. (The tab row has a second set
  behind its last button, where F2 is something else.)
- **The Q-Links say which page it is.** `mpc.controlSurface.qlinks[i]` (16 of them, 0 to
  15) has `TargetName`, `ValueString`, `GetPosition()`, `GetValue()`, `SetValue(x)`,
  `SetPosition(n)`, `Twist(delta)`, `Touch`. On Tune/Mix they are `Layer 1 Semi Tune`,
  `Fine Tune`, `Level`, `Sample Pan` (12 to 15), then layer 2 (8 to 11), 3 (4 to 7) and
  4 (0 to 3). On Velocity: `Layer N Sample`, `Offset`, `Vel Start`, `Vel End`, layer 1
  at 12 again. On the Global tab: `Global Semi Tune` at 12. On the waveform page they
  are empty while the layer shown has no sample.
- **`Layer N Sample` reads a layer's sample by name** (`ValueString`: `Trap-Kick-Kick`,
  or `None`). It does not set it: `SetValue(1)` or more gives the first sample of the
  project's list, anything less gives `None`, and `Twist` and `SetPosition` never got
  past `None`. Each attempt left two entries in the undo history.
- **The data dial sets it.** A tap (`mpc.tui.MouseDown` / `MouseUp`) on a layer's SAMPLE
  field puts the focus there, with no window. `dataDial.Twist(n)` then moves the layer's
  sample `n` places through the list **None, then the project's samples in the order
  `GetSampleNames()` gives them**, stopping at either end. Seen: +1 `Dirt Hat 06`, +1
  `Dirt Kick 01`, +3 `Trap-Melodic-…`, +5 `Trap-Snares-Snare` (the last), -2
  `Trap-Kick-Kick`. The change shows in `Layer N Sample` at the next look, not at once.
  The SAMPLE fields are at x 170 and y 243, 388, 533, 678 (layer 1 to 4) of the upright
  1280 × 800 screen, on the Tune/Mix page and the Velocity page alike.
- **A pad's zones are per layer, on Tune/Mix:** the "MPCe" column has an icon of four
  corners for each layer, one corner for each zone of the pad that plays the layer. All
  four are lit at first. **A tap on a corner switches that zone off or on** for the
  layer (one undo entry a tap; several taps can go in one call). A tap in the middle of
  the icon does nothing. The icons' middles are at x 416 and y 228, 373, 518, 663; a
  corner is tapped 26 across and 24 up or down from there.
- **Nothing tells a script whether a corner is on.** No Q-Link has it. On the screen a
  lit corner is white (255, 255, 255) and an unlit one grey (69, 69, 76), 40 pixels
  across and up or down from the icon's middle: a program beside the MPC software can
  read that from the display driver.
- **A message on the MPC's screen blocks taps under it.** A tap on a corner in the
  lower rows while `ShowTUIFeedback` was showing a message there did nothing.
- **The pad shown changes when a pad is hit.** Two pads hit by hand during the probes
  moved Track Edit to those pads, between one step and the next.
- **Layer Play** (Global tab) is Velocity, Random or Crossfade, and something before
  Velocity that was not looked at. It is not a Q-Link. A tap on the field and the dial
  change it. The factory kits made for these pads use Crossfade (`zonePlayTime` 3 in
  their track files) and leave every layer on all four zones.
- **`mappings.pads.AddNoteToMpcPadQuadrant(channel, note, padIndex, quadrantIndex)`**
  takes a pad 0 to 15 and a quadrant; `IsMpcPadQuadrantMapped(padIndex, quadrantIndex)`
  then reads true, and `RemoveNoteToMpcPadQuadrant(channel, note)` takes it away.
  Quadrants 0 to 4 were all accepted. The MPC numbers a pad's zones 1 bottom left, 2
  bottom right, 3 top left, 4 top right (reported by the user on the MPC Live III,
  2026-12-13); the Push 2 script passes the zone less one as `quadrantIndex`. Whether
  that is the MPC's own counting for this function has not been seen separately.

### The MPC's pads, and what they tell a script (MPC Live III, 2026-12-11)

Looked at to find out whether a script can show the notes a sequence is playing. For
sixteen drum pads it can, mostly, at a price to the MPC's own screen; for 64 keys it
can't.

- `mpc.controlSurface.pads` has, beside the sixteen pads' `Colour` and `CurrentBank`:
  `Tap`, `Press`, `Release`, `IsPressed`, `Velocity` (a pad 1–16 of the current bank) and
  `TapVirtual`, `PressVirtual`, `ReleaseVirtual`, `IsPressedVirtual`, `VelocityVirtual`,
  `LightRGBColor`, `LightBrightness` (a pad 1–64), `IsPadVisible`, `EnsurePadVisible`,
  `LastHitPad`, `ReleaseAll`, and `pads.virtual[i].Colour`. The help text: "Return RGB
  color hex string of pad 1 - 64", "Return float brightness (between 0 and 1) of pad
  1 - 64", "Return true if pad 1 - 64 is pressed".
- `LightRGBColor(i)` counts from 1 and returns text such as `{ff0000}`; pad 1 was the
  colour that `pads[0].Colour` gave. `LightBrightness` read 1.00 for every pad of a
  plugin track, 0.50 and 0.03 for pads of a drum track (0.03 where a pad had no sample).
- **Each of these calls takes about 3 ms**: 64 calls took 186 ms, for every one of
  `LightRGBColor`, `LightBrightness`, `VelocityVirtual`, `IsPressedVirtual` and
  `LastHitPad`. That is the length of one audio buffer, so each call seems to wait for
  the audio engine. Reading a property (`pads[i].Colour.value`, sixteen of them) took
  under a millisecond. A watch that asked for all 64 pads' lights each time took three
  quarters of a second a look, and was stopped.
- **`LightBrightness` follows what a sequence plays on a drum track.** Watched while a
  drum sequence played (bank A): a pad rose from its resting 0.50 to between 0.57 and
  0.91 for as long as it sounded, then went back. The level differs from hit to hit of
  the same pad (0.57, 0.65), so it seems to follow the velocity. A hit lasted **35 to
  100 ms**. `LastHitPad()` did not change during playback; it changed while the Push's
  keys were played (it read 97, then 48). `Colour` has listeners but does not change on
  a hit (seen earlier on the MPC XL). A plugin track's playback was not watched (its
  pads rest at 1.00).
- **A script runs on the MPC program's main thread**, the one its screen is drawn from.
  While a watch asked for sixteen pads' lights over and over (about 80% of the time
  spent in the calls), the program's "JUCE Timer" thread woke about a third as often;
  the audio threads were not affected. So every call is time the MPC's screen waits.
- **What asking costs, and what it catches** (a pattern of six pads, twelve hits to a
  loop of 7.6 s; the calls took 1.9 to 2.9 ms each):

  | Asked | Time in the calls | Hits seen |
  |---|---|---|
  | all 16 pads, over and over | 80% | 10 and 11 of 11 |
  | 4 pads every 18 ms, 3 of them pads lit lately | 58% | 12 of 12 from the fourth loop |
  | 4 pads every 28 ms, 3 of them pads lit lately, pads without a sound seldom | 30% | 9 to 11 of 12 |
  | 3 pads every 23 ms, 2 of them pads lit lately | 33% | about 6 of 12, two pads never |

  With the third (what the Push 2 script does) the "JUCE Timer" thread woke 428 times a
  second in place of 629. The hits that were missed were the shortest.
- Nothing else was found that tells of a played note: `mpc.sequencer.PlayheadPosition`
  gives where the sequence is, not what is there.

### A track's MIDI output (MPC Live III, 2026-12-11)

Tried as a way to hear the notes a sequence plays on a keys track: have the track send
them to a MIDI port of the helper's. It doesn't work for an instrument track.

- **The MPC takes a port of another program as a MIDI output at once.** A test program
  made a port other programs can send to (write and subscribe-write, the same types as
  the helper's "Keys" port); the MPC software connected to it within a second and named
  it "Push 2 Hear In". In `MPC.settings` (`MidiDevices.Table`) every MIDI device has a
  `track` switch, and `MidiDevices.AutoEnableForTracks` was 1.
- `mpc.tracks.GetTrackOutputPort(trackName)` / `SetTrackOutputPort(trackName, number)`,
  and the same for `OutputChannel`, `InputPort`, `InputChannel`, `MonitorState`, exist
  (the track objects have no such properties). On a keygroup track they read 2147483637
  (the output port), 16 (channel), 2147483645 (input port), 0, 2. The setter takes any
  number and reads it back.
- **But on a keygroup track the number does nothing.** With a sequence playing, the
  output port was set to 0 to 14 for two seconds each: no note reached the test port.
  The MPC's Track View showed `<none>` for every number.
- **An instrument track's MIDI goes only to another track.** That `<none>` field of Track
  View (under the audio output, on drum and keygroup tracks) opens a list headed "MIDI
  DESTINATION", and the list held `<none>` and the project's other tracks, no ports.
- Not tried: a MIDI track with the helper's port as its output, and the keys track's
  MIDI destination set to it. That would put a track of the Push's into every project
  and take up each track's one MIDI destination.
- `mpc.currentSequence.events` makes and changes events (`CreateNoteEvent`, `SetNote`,
  `DeleteEvent`, `GetSize`…) but has nothing that reads a note back.

### Can a script read a clip's notes? (MPC Live III, 3.11.0.12, 2026-12-18)

Probed from the Launchpad Pro MK3 script, for a step sequencer of the selected clip. **No.**

- The help text lists `mpc.selectedClip` ("The currentlty selected clip, used to control
  the events in it") and an event type with `MidiNote`, `MidiVelocity`, `NoteEnd`,
  `IsNoteEvent`, `ClipIndex`, `Uid`. **A device script gets `mpc.selectedClip == nil`.**
- `mpc.currentSequence` has `GetBPM`, `SetBPM`, `SetCurrentSequence`, `Help` and `events`.
  `events` is a plain table of functions (`CreateNoteEvent`, `DeleteEvent`, `MoveEvent`,
  `SetEventStart`/`End`, `SetNote`, `SetNoteVelocity`, `SetNoteRatchet`,
  `SetNoteOnModifier`, `GetAudioEventAtTime`, `GetSize`, the audio and automation setters,
  `Help`). `events[0]`, `events[1]` are nil; `pairs` gives only the functions.
- With the Clip workflow, a drum clip with notes selected, **`GetSize()` is 0**, and stays 0
  after a note is added to that clip. A clip's notes aren't in this list.
- The help text says the `Create…Event` calls encode an event "into a string for later
  use", and `DeleteEvent`/`MoveEvent` take that string: a script can only change events it
  made itself, and in the Clip workflow probably not a clip's.
- `clipMatrixAperture.clipProperties[c][r]` has `State`, `Colour`, `Name`, nothing else
  (no `LoopLengthPulses`, `PlayheadPosition`, which the help text names for clips).
  `mpc.sequencer.PlayheadPosition` is a function. `clipMatrix.GetSelectedClipColumn()` and
  `GetSelectedClipRow()` work (global indices).
- `mpc.stepSequencerControl` has only `Help`.
- `mpc.controlSurface.stepSequencer` (the MPC's 16 step buttons) has `GetCurrentMode`
  ("Drum Seq" on a drum track), `Tap`, `Press`, `Release`, `IsPressed`, `LightRGBColour(i)`
  (`{ffffff}`) and `LightBrightness(i)`. A `LightRGBColour` call takes 1–3 ms, like the
  pads' calls above.
- **`stepSequencer.Tap(i)` (1–16) edits the selected clip**, as pressing that MPC step
  button does: on a drum track, with the Clip workflow, `Tap(1)` put a note of the last hit
  pad on step 1 of the selected (empty) clip, and the MPC's step 1 lit. It returns nil.
- The lights follow **within 0.1 s, not at once**: read straight after `Tap` they were
  unchanged; 0.1 s and 0.5 s later step 1 read `ff0000`, brightness 1.00.
- What the 16 lights read on a drum track ("Drum Seq"): an empty step `ffffff`, brightness
  **0.25 on the beats** (steps 1, 5, 9, 13) and **0.10** between; a step with a note
  `ff0000` 1.00 while stopped, **`00ff00` 1.00 while playing**. Read four times while
  playing (playhead 4819, 49, 1912, 3629), no light seemed to chase the playhead: wrong,
  see "The clip's playhead" below (those reads were of a bar the clip wasn't in).
- All 16 `LightRGBColour` calls took 43–47 ms, all 16 `LightBrightness` 46–47 ms.
- `mpc.sequencer.PlayheadPosition()` returns pulses (4275, 4819, 49, 1912, 3629: it wraps
  with the loop). `pads.LastHitPad()` gave 1, `pads.CurrentBank` 0.
- **The step buttons' Prev/Next** (`mpc.controlSurface.stepSeqPrev/stepSeqNext.Press()`,
  2026-12-20, a 2-bar and a 4-bar drum clip, stopped) **only change which bar the 16 step
  buttons show**:
  - Next shows the next bar's steps within 53 ms (read at once: still the old bar).
  - Next stops at the clip's last bar (no wrap), Prev at bar 1. A press that can't move
    leaves odd lights for a moment (all empty, or step 1 alone lit, read 0.3 s later).
  - They don't move the play position: `PlayheadPosition()` stayed 5777 through 11 presses.
    (A plain Play carries on from where the MPC stopped; Shift + Play starts at the top.)
  - A `Tap(i)` in the same call as `Next.Press()`, or 1, 5 or 15 ticks later, always landed
    on the *new* bar.
  - A page turn while the MPC plays doesn't move the play position either, nor make the
    music jump (2026-12-20, by ear).
  - While playing, the step page does not follow the playhead (with the preference
    `stepSequencer.PlayheadScrollMode` as it was).
  - No script call says which bar the step buttons show, nor how long a clip is (`NumBars`
    in the help text belongs to songs).
- **The clip's playhead** (MPC Live III, 3.11.0.12, 2026-12-21, probes in an empty project,
  checked against the clip matrix screen's progress bar on the playing clip):
  - **`mpc.sequencer.PlayheadPosition()` is the sequence's position, not a clip's.** It
    loops from `GetLoopStart()` (0) to `GetEndOrLoop()` (15360, four bars, in a new
    project), **whatever clip is selected**: `GetEndOrLoop()` stayed 15360 with a 1-, 2- and
    3-bar clip selected. `GetLoop()` true, `GetTCPeriod()` 240.
  - A clip launched while the MPC plays goes to state 3 (queued), then to 4 (playing) on
    the next bar line (e.g. 3→4 at 11608, the line 11520), and plays from its start there,
    looping its own length. A clip of the same track that was playing goes to 5, then 2.
  - **Stop** leaves a playing clip at state 4. **Play** (going on from where it stopped)
    puts it to 3, and to 4 on the next bar line, **from its start** again. **Play from
    start** (Shift + Play) flips it 4→3→4 within 3 ms, while `Playing` still reads false,
    and it plays from its start with the song.
  - So a clip is at (the song's pulses since it started, counting through the loop's wraps)
    modulo its length. A `clip.State` listener in the window hears the 3→4 (the device
    log showed `2->3` at 3397, `3->4` at 3856).
  - **While the MPC plays, the step under the selected clip's playhead lights `00ff00` on
    the MPC's step buttons, note or not** (a note's `ff0000` turns green there too), if the
    page they show is the clip's bar at that moment. It moves with each 16th, with no lag
    to speak of (step 1 green at 3865, the 16th that starts at 3840). Stopped or queued,
    step 1 of bar 1 shows green (now and then: it blinks). Nothing else gives a clip's
    place or length.
  - **No script call gives a clip's length or place.** `clipMatrix.selectedClip` holds only
    `events` and `Help`, also by name (`LoopLengthPulses`, `LaunchStartPulses`,
    `PlayheadPosition`, `EditBar` and the others the program's text names give nil: they
    are project-file fields). `mpc.stepSequencerControl` holds only `Help`.
    `mpc.masterClipMatrix` is another window onto the matrix.
  - The clip matrix's row 0 is the arrangement: `HasClip(0, 0)` is true in an empty
    project, clips start at row 1, and a window moved to row 0 (`MoveToRow(0)`) has
    `OriginY` 1 (`ToGlobalRow(0)` is 1). `clipMatrix.CreateClip(col, row)`,
    `SetClipEnd(col, row, pulses)`, `SetClipLoopEnd(col, row, pulses)`,
    `SelectClip(col, row)` and `TriggerClip(col, row)` take the matrix's own indices and
    work. `TriggerClip` while stopped starts the MPC playing. `ClipIsPlaying` is false
    while a clip is queued (3) and while it plays out its bar before stopping (5).
- **What `mpc.clipMatrix` and `mpc.sequencer` hold** (listed with `pairs`, MPC Live III,
  3.11.0.12, 2026-12-20):
  - `clipMatrix`: AllClipsStopped, ClearRow, ClipIsPlaying, ClipIsRecording, ClipIsStopped,
    CopyClip, CopyRow, CopyTrack, Create{Audio,CV,Drum,Keygroup,Midi,Plugin}Track,
    CreateClip, DeleteClip, DeleteRow, DeleteTrack, EditClip, EditTrack, FlattenClip,
    FlattenClipElastique, GetClipColour, GetClipName, GetColumns, GetRows,
    GetSelectedClipColumn, GetSelectedClipRow, GetTrackColour, GetTrackName, HasClip, Help,
    InsertRowAndCapture, InsertRows, SelectClip, SelectRow, SelectTrack, SetClipEnd,
    SetClipLoopEnd, SetClipLoopStart, SetClipName, SetClipStart, SetRowColour,
    SetRowTempoTrigger, SetTrackName, StopAllClips, StopTrackClips, TrackIsPlaying,
    TrackIsRecording, TrackIsStopped, TriggerArrangeTrack, TriggerClip, TriggerRow, and
    **`selectedClip`, a table** (`mpc.selectedClip` is nil, but this one is there).
  - `sequencer`: BarBack, BarForward, EventBack, EventForward, GetBPM, GetCountInEnable,
    GetEndOrLoop, GetLoop, GetLoopStart, GetMetronomeEnabled, GetOverdubState, GetPlaying,
    GetRecordState, GetTCPeriod, Help, IsPlaying, IsRecording, JumpByBar, JumpByBeat,
    JumpByEvent, JumpByPulse, JumpToBeginning, JumpToEnd, JumpToPulse, JumpToSample, Locate,
    Loop, MetronomeEnabled, Overdub, OverdubState, Play, PlayStart, PlayheadPosition, Playing,
    Record, RecordOff, RecordState, SequenceEnd, SequenceStart, SetBPM, SetCountInEnable,
    SetLoop, SetMetronomeEnabled, StepBack, StepForward, Stop, TogglePlay, TogglePlayStart,
    arpeggiator, quantiser, recorderProperties.
  - A clip's State listener fires at load for each clip (state 1, playhead 0).
- **Pad releases reach the script.** For a pad mapped to the script the MPC calls
  `HandleMIDINoteOff` when the Push's pad is let go (56 presses, 56 releases counted;
  none came as a note-on with velocity 0).

### A helper's ports as the script's device, and the touch strip (MPC Live III, 2026-12-18)

Checked for the Maschine JAM (MPC OS 3.11.0.12), with `jam-helper sim` standing in for the
JAM: see [`protocol-ni-jam.md`](protocol-ni-jam.md).

- **An `.ini` `input=`/`output=` binds a userspace sequencer port**, as it binds a USB
  one. The helper's "Maschine JAM Control" and "Maschine JAM Lights" became the script's
  ports, and its "JAM Keys" port (not in the `.ini`) became an ordinary MIDI input.
- **`OnLoad` and `OnUnload` follow the ports.** Ports made while the MPC software runs: it
  connects them and calls `OnLoad` within about 12 s. The ports taken away: `OnUnload` (the
  script's clip-matrix aperture went away). Made again: `OnLoad` within 1 s. Ports already
  there when the MPC software starts: `OnLoad` once the project has loaded (about 27 s).
- **A long sysex from `SendMIDISysex` arrives whole**: the 85- and 93-byte frames (80 RGB
  and 88 strip lights) reached the helper complete and correct.
- **A script's top level can start a program after a power-on**: with the helper stopped,
  a restart of the MPC software started it through `jam-helper.so` (`package.loadlib`). A
  running helper is left alone.
- **`mpc.controlSurface.touchStrip.Hold/Move/Release` work.** The first `Hold` in a project
  shows "Touch FX inserted on Out 1/2" and inserts the Touch FX on the main output, as the
  MPC's own touch strip does.
- **Track volume's law**: with `Volume.value` at 0.1146 the mixer showed −31.6 dB, and
  0.7098 showed +0.05 dB. That fits a gain of 2·v² (0 dB at 0.7071), not a linear gain.
  The APC, Push and JAM scripts square their fader's position on top of that, so their
  faders reach 0 dB at 84% of their travel, while the MPC's own fader does at 71%.

## Performance budget

Each native call costs roughly one audio block (~2.9 ms), and the MPC's screen waits for
it (a script runs on the program's main thread: see the pads section above); issuing
more than ~32 per tick can stall the screen. The script batches LED refreshes to stay
under budget; property reads are free. Keep this in mind for any Phase 2 customisation.

## Confirmed on the MPC XL (2026-12-07)

- Model MPC XL, MPC OS **3.10.1.12**, aarch64 (Gen2).
- `defaultUseClipWorkflow = 1.0` → clip workflow active (real clip colours).
- User docs on `/nvme/MPC Documents`; `Devices/` created by the deploy step.
- The stock script loaded (`script file loaded` / `ready`), bound the Control port,
  and drove the APC correctly — see [`testing.md`](testing.md).
