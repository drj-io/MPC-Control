# Testing the Launchpad Pro MK3

There are two layers: checks that run on a computer with no MPC, and a hands-on
checklist on the MPC.

## On a computer

```
tests/run.sh launchpad-pro-mk3
MPC_IMG=~/Downloads/MPC-3.11.0-Gen2-update.img tests/run.sh launchpad-pro-mk3   # and the checksum
```

`tests/launchpad-pro-mk3/launchpadProMk3_test.lua` loads the real script against the
stand-in MPC ([`tests/lib/mpc_stub.lua`](../tests/lib/mpc_stub.lua)) and plays the
Launchpad's DAW port. It covers:

- **Loading and connecting:** loading and unloading, the inquiry, DAW mode and Session at
  OnLoad, a second hello when there is no answer, and the firmware log.
- **Clips:** clip lights (RGB, palette fallback, pulse, flash), sending only what changed,
  launching, Shift, Clear and Duplicate, scenes, and window moves.
- **Track buttons:** select, and the Record Arm, Mute, Solo and Stop Clip modes.
- **Faders:** the Volume, Pan, Sends and Device fader set-ups and positions, and the
  fader law.
- **Layouts and Note:** the Launchpad's layout reports and grid unmapping, and Note
  following the track type (drum rack routes and colours).
- **Transport, snapshots and replugging:** transport and its lights, snapshot store,
  recall, morph and forget, and replug.

The stand-in only knows what the MPC was seen to offer, so these tests can't show that a
call works on the MPC or that the Launchpad does what Novation's guide says. That is what
the checklist is for.

## On the MPC

1. Plug the Launchpad into the MPC's USB host port.
2. **Save your project**, then run `./install.sh --device launchpad-pro-mk3 --restart <mpc>`.
3. `ssh root@<mpc> 'journalctl -u acvs | grep "launchpadProMk3: "'` should show
   `script file loaded`, `ready` and `Launchpad Pro MK3, firmware …`, with no line
   containing `failed`.
4. Use a **scratch** project with a few tracks (one drum, one plugin) and coloured clips.

### First: what the script assumes

| # | Test | Expect |
|---|---|---|
| A1 | Press every button once, with the journal watched (`journalctl -fu acvs`) | Each does what the README says. The numbering is the guide's; the silkscreen names are the usual MK3 ones |
| A2 | The firmware line | Logged once, from the inquiry's answer |
| A3 | Press Note, Chord, Custom and Session on the Launchpad | `Launchpad shows: note` etc. in the journal |
| A4 | Pads after start-up | Exact clip colours (RGB). Near colours only: RGB isn't taken in Session; set the fallback as the way |
| A5 | Note on a plugin track, with the grid's notes on channel 1 | The track plays and no clip launches. Shows whether the MPC gives the script the MIDI port too |

### The features

| # | Test | Expect |
|---|---|---|
| 1 | Start-up | Session lit; pads show the clips; dark slots empty |
| 2 | Launch a clip, then a scene | Pad flashes green, then pulses in the clip's colour; scene pulses green |
| 3 | MIDI clock to the Launchpad (Preferences) at 90 BPM | Pulses and flashes in time with the MPC |
| 4 | Shift + pad; Clear + pad; Duplicate + pad + pad | Select only; delete; copy |
| 5 | ◄ ► ▲ ▼, with and without Shift | The MPC's window moves by 1 / 8 |
| 6 | Track buttons; then Record Arm, Mute, Solo, Stop Clip and the track buttons | Select; arm, mute, solo, stop; lights follow changes made on the MPC |
| 7 | Volume: hit a fader softly, then hard | Glides, then jumps; the MPC's volume follows (0 dB at about 84% of the fader) |
| 8 | Change a volume on the MPC with Volume shown | The Launchpad's fader moves |
| 9 | Pan; Sends ×4 | Pan centred and bipolar; sends 1→4 |
| 10 | Device on a plugin track; ◄ ► | Faders move Q-Links 1–8, then 9–16 |
| 11 | Volume again, or Session | Back to the clips |
| 12 | Note on a drum track | Drum rack in the pads' colours; bank D pad heard; soft/hard hits heard as such |
| 13 | Note on a plugin track | The Launchpad's keys in the track's colour, playing the track |
| 14 | Chord on a plugin track | Chords played on the track |
| 15 | Sequencer: four tracks on channels 2–5, MPC tracks on those channels, MPC playing | The four MPC tracks play the steps, in time; stop with the MPC |
| 16 | Play, Shift + Play, Record, Shift + Record, Quantise | As the README; lights follow |
| 17 | Fixed Length; Shift + pad; change the mix; tap the pad | Mix back at once |
| 18 | Scene 3 (4 beats), tap the pad | Morph over 4 beats; scenes fill up |
| 19 | Clear + snapshot pad | Forgotten |
| 20 | Unplug and replug in a fader layout with Mute on | Back in Session, track buttons select; snapshots kept |
| 21 | Restart the MPC software with the Launchpad in | Session after the project loads |
| 22 | Sequencer, on a drum track with a 2-bar clip selected | After about a second: the MPC's step buttons on bar 1; rows 1–2 bar 1, rows 3–4 bar 2, steps of the last hit pad in the track's colour, empty steps dark, beats brighter; the 16 pads of the bank below; scene 1 white; ◄ ► dark. Journal: `steps: the MPC's step sequencer (Drum Seq)` and the costs of a light read, the last hit pad and the playhead |
| 23 | Tap empty steps in bar 1, then a lit one | A note added / taken away on the MPC (its step buttons and Grid agree); the pad stays lit / goes dark after 0.1 s |
| 24 | Tap a step in bar 2 (row 3 or 4) | The MPC's step buttons turn to bar 2 and the note is in bar 2; they stay on bar 2 |
| 25 | Hit another pad in the step view; hit a pad on the MPC | It pulses; both bars change to that pad's within a second (the MPC's step buttons flick to the other bar and back) |
| 26 | Scenes 2–4, ▲ ▼ | Banks B–D: the pads play B01… |
| 27 | Play the MPC in the step view; then, playing, launch the selected clip from the clips in the middle of a bar, and open the step view again | The white light walks in time, on the step the MPC's green step light is on (and on the step you hear), through rows 1–2 then 3–4. After a launch mid-song: still on the step you hear, not the song's bar. Tap a step in the bar the step buttons don't show while it plays: the music doesn't jump |
| 28 | A 4-bar clip: play it once through, then ► and ◄ | Journal `steps: the clip is 4 bars` within a bar of it going round; ► lights and shows bars 3–4 (the MPC's step buttons on bar 3), ◄ bars 1–2 |
| 29 | A 1-bar clip, played | Rows 3–4 go dark within two bars; journal `steps: the clip is 1 bar` |
| 30 | Select another clip with the step view open (on the MPC) | Journal `steps: another clip selected`; its steps |
| 31 | Add a note on the MPC (its step buttons or Grid) | Shows on the Launchpad within about 2 s (on the other bar: at the next pad or bar change) |
| 32 | Sequencer, then Sequencer again; Session; Shift + Sequencer; Session; Sequencer, Note; Sequencer, Volume; Sequencer, Fixed Length | The step view (Session stays lit: the Launchpad's own light), still the step view; the clips; the Launchpad's own sequencer; the clips; the notes; the faders; the snapshots |
| 33 | The MPC's screen while the step view is open and the MPC plays | No stutter or lag that isn't there without it |

## Results

| Date | Who | MPC, OS | Item | Result |
|---|---|---|---|---|
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | Install | ✅ after a fix: the `.ini` match `LPProMK3 DAW` bound nothing; the full name `Launchpad Pro MK3 LPProMK3 DAW` binds (the MPC matches from the start of the name). OnLoad ~35 s after the restart, with the Launchpad plugged in |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | A2 | ✅ `firmware 0385`, from the inquiry's answer |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | A3 | ✅ Note, Chord, Session and Scale settings (Shift in Note) reported and logged. Note, Chord and Session send no CC: only the layout report |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | A4, 1 | ✅ Colours "look good"; Session lit |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | A5 | ✅ In Note layout nothing arrives on the DAW port (recorded with `arecordmidi -p 20:2`): Note's notes go out on the MIDI port only |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | A1 (part) | ✅ Grid notes 11-88 with velocity, scenes 89/79/69, Shift 90, Stop Clip 8, Volume 4, Sends 6, Device 7 as the guide numbers them; fader CCs 20-23 (volume), 36-39 (sends), 44-51 (device) on channel 5 |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 7, 9, 10 | 🟡 Volume and Sends faders work; Device opened Q-Links 1-8; Pan not yet seen |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 12, 13 | 🟡 Note followed the track (drum rack / the Launchpad's keys) on each track change |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | A1 | ✅ Every button checked on the DAW port: ◄ ► 91/92, left column 80…10, track select 101–108, Pan 5 (opens fader page 1), Fixed Length turns snapshots on. All match the guide and the script |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 9 | ✅ Sends faders, Sends again steps the send |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | Sequencer | 🟡 Sequencer views 7 and 13, pages 1–4, are reported to the script. Their notes do not arrive on the DAW port (they go to the MPC over the MIDI port) |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | Sequencer | ✅ With MIDI Clock sent to *LPProMK3 MIDI* (Preferences → MIDI / SYNC), the Launchpad's sequencer starts with the MPC's Play and Play Start, and stops with its Stop. The MPC sends clock only while playing (38 bytes/s at 95 BPM). Started by hand from the Launchpad's Play, the sequencer runs on its own 120 BPM and ignores the MPC's Stop. A 60 BPM Start/clock/Stop test file sent with `aplaymidi -p 20:0` drove it too |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 20 | ❌ One unplug and replug (22:31): the kernel logged endpoint halts and a `snd_usbmidi_error_work` workqueue BUG. The device came back, but the MPC software did not reopen its ports, so no OnLoad. A restart of the MPC software brought it back. To retest with a clean replug |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 20 (again) | ❌ A second cable replug (05:54 UTC) failed the same way: endpoint halts and the workqueue BUG on unplug, no OnLoad after. A software replug through `/sys/bus/usb/devices/7-1.1/authorized` gave no OnLoad either; a second one left the Launchpad refusing SET_CONFIGURATION (-32), and a `bConfigurationValue` write then crashed the MPC software (Crashpad report 05:59:20), which restarted itself. **Don't poke the Launchpad's USB from the shell** |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 20 (again) | ✅ Replug while that MPC software had started without a working Launchpad: OnLoad, `ready`, firmware 0385 six seconds after the plug. Working guess: a replug fails only when the unplug of a working Launchpad hits the kernel's `snd_usbmidi_error_work` BUG. Workaround: restart the MPC software. To try: newer Launchpad firmware |
| 2026-12-20 | developer | MPC Live III, 3.11.0.12 | 22, 23, 27 (one-bar build) | 🟡 Steps showed and tapped right; the playhead walked over bar 1's steps in every bar of a 2-bar clip (fixed: it shows only in the bars shown). Wish: four rows of steps (built: two bars) |
| 2026-12-20 | developer | MPC Live III, 3.11.0.12 | Step pages (probes) | ✅ The MPC's step Prev / Next turn its step buttons' page within 53 ms, stop at bar 1 and at the clip's last bar, and don't move the play position (stayed 5777 through 11 presses). A Tap in the same tick as Next lands on the new bar. A light read 1–3 ms, the last hit pad 2–3 ms, the playhead 2–3 ms. Page turns while playing: not yet tried |
| 2026-12-20 | developer | MPC Live III, 3.11.0.12 | 24, 27, 28 (two-bar build) | ✅ Taps on rows 3–4 landed on the right bar; a tap on the bar the step buttons didn't show, while playing, didn't make the music jump; ► to bars 3–4 once the playhead had been there, `the clip is 4 bars` at the wrap. Light read 2 ms, last hit pad 3 ms, playhead 3 ms. 🟡 The steps painted slowly: opening always sent the step page back to bar 1 (16 presses and a 0.5 s wait), ◄ ► blanked the rows, the last hit pad was read every 0.2 s. Changed: the page is remembered between visits, bars read are kept, the last hit pad is read every fourth tick |
| 2026-12-20 | developer | MPC Live III, 3.11.0.12 | 32 | ❌ Session often didn't leave the step view: the Launchpad sends nothing for Session while it shows Session. Changed: Sequencer goes back to the clips, Shift + Sequencer opens the Launchpad's own |
| 2026-12-20 | developer | MPC Live III, 3.11.0.12 | 27 (playhead) | ❌ With a clip launched at the sequence's bar 2, the white light ran a bar ahead of the sound: `PlayheadPosition()` is the sequence's position (looping 0–15360, `GetEndOrLoop()`), not the clip's. Fixed (next row) |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 27–30 (self-test, no Launchpad presses) | ✅ A test build opened the step view itself and drove the MPC in an empty project: clips of 2, 3 and 1 bars, launched mid-song, Stop and Play, Play from start, launched before the step view opened, ► to bars 3–4 and taps while playing, another clip selected while playing. The white light's step matched the MPC's green step light every time (at most a step behind, from when each was read). `the clip is 3 bars`, `1 bar`, `2 bars` each within a bar of the clip going round (2.3 s after opening on a playing clip); no notes read wrong. The clip matrix's progress bar agreed with (song position − clip start) mod length. Light read 1–3 ms, playhead 0–1 ms. 🟡 Not yet heard or seen on the Launchpad by a person |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 22, 24, 27–30, 32 (self-test through the Launchpad's entry points) | ✅ The Sequencer report opened the step view (the Launchpad's own Session answer ignored); ► paged an 8-bar clip to bars 7–8 and no further; taps on bars 7 and 8 landed there on the MPC; ◄ back; Sequencer again went back to the clips (as it then did). At 140 BPM and 70 BPM, with 8-, 1- and 4-bar clips: the white light agreed with the MPC's green step light in all 26 checks (at most a step behind), none while a clip was queued; lengths learned within a bar of going round. Fixed: the light read in the moment between the MPC selecting another clip and the step view noticing (every 0.2 s) counted for the clip before |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 33 (tick cost) | ✅ The script's tick, stopped: under 0.1 ms. Playing, step view closed: 0.2 ms mean, 9 ms most. Step view open and playing: 1.7–2.1 ms mean; 11 ms most once the bars are read, up to 28 ms while it reads both bars (8 light reads a tick, 7 ticks over 10 ms). Ticks came every 20 ms on average throughout. To hear: any stutter on the MPC while it opens |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 32 | ❌ Session lit in the step view, not Sequencer; Session did nothing there; Sequencer again went back to the clips. Changed: the script lights Session / Sequencer on the Session layout, takes Session's CC 93 as the way back (it had been ignoring it), and Sequencer again stays in the step view. To try |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 32 | 🟡 Session (CC 93 arrives) goes back to the clips; Sequencer again stays in the step view; Note → Sequencer opens it. But Session stays lit and Sequencer dark in the step view: the palette colour on channel 1 doesn't override the Launchpad's own mode lights. Changed: also sent as RGB sysex, and again 0.2 s after each layout switch. To try |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 32 | ❌ RGB and the later resend didn't light Sequencer either: in DAW mode the Launchpad keeps its mode lights to itself. Taken out again; Session stays lit in the step view |
| 2026-12-21 | developer | MPC Live III, 3.11.0.12 | 32 | ✅ "Works properly": Sequencer opens the step view and again keeps it; Session goes back to the clips; Note leaves it, and Session from there. Session staying lit accepted |
