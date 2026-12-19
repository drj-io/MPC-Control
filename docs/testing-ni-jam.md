# Testing the Maschine JAM

Three layers: checks on a computer, the browser JAM on an MPC (no JAM needed), and a real
JAM. (Protocol and design: [`protocol-ni-jam.md`](protocol-ni-jam.md).)

## On a computer

```
tests/run.sh ni-jam
```

Checks `niJam.lua` (Lua 5.4, signed `.ini`), runs `tests/ni-jam/niJam_test.lua` (the real
script against the stand-in MPC, with the lights checked byte by byte as the helper would
get them) and `tests/ni-jam/helper_sh_test.sh`, checks that `jam-helper` and
`jam-helper.so` are built from their sources as they are, and runs `go vet` and `go test`
on the helper: the USB reports both ways against golden reports, the encoder wrapping,
two fingers on a strip, the MIDI made of each control, the lights and their animations
on the tempo, keys, strums, following strips, snapshots and the browser JAM's page.

## On an MPC, with the browser JAM

```
controllers/ni-jam/helper/deploy.sh --sim <mpc-address>
```

Install first (`./install.sh --device ni-jam <mpc-address>`, then restart the MPC software;
**save first**). `deploy.sh` then builds the helper, puts it on the MPC, starts it with
the browser JAM, and opens the page through an SSH tunnel. It doesn't touch the MPC
software. Ctrl-C puts the real helper back. Use a **scratch** project with a few tracks (one drum, one plugin) and
coloured clips.

| # | Test | Expect |
|---|---|---|
| 1 | Start | The page's pads sweep through the colours, then show the clip matrix. The MPC's log (`journalctl -u acvs \| grep niJam:`) says `ready`, and no line says `failed` |
| 2 | Plug off / on (the page's button) | Off: the pads go dark and the MPC loses "Maschine JAM" from its MIDI devices. On: back as in 1 |
| 3 | Launch a clip from a pad | It plays on the MPC; the pad pulses in the clip's colour |
| 4 | Launch a clip on the MPC | The page's pad follows |
| 5 | Scene, Shift + scene 8 | The row launches; everything stops |
| 6 | Groups; MUTE / SOLO + group | Track selected (brightest); muted (dim) / soloed |
| 7 | SELECT / DUPLICATE / CLEAR + pads | Select only / copy / delete |
| 8 | Arrows, Shift + arrows, Page ◀ ▶ | The window moves by 1 / 8 |
| 9 | LEVEL, slide strip 1; Alt-drag for a second finger | Track 1's volume follows; fine with two fingers |
| 10 | Shift + LEVEL, AUX ×2, MACRO | Pan; send 1, send 2; current track's mix |
| 11 | CONTROL, slide; Page ▶ | Q-Links 1–8 move on the MPC, the strips show bars; Q-Links 9–16 |
| 12 | PERFORM, touch and slide strip 1 | The MPC's touch FX play |
| 13 | NOTES, slide strip 1; second finger | A C-major chord strummed on the current track; the whole chord |
| 14 | NOTES, scene 2, Up | Minor; an octave up (the MPC's screen says the key) |
| 15 | PAD MODE on a drum track | Bottom-left 4×4 plays the pads; top-right 4×4 changes their velocity; banks |
| 16 | Shift + PAD MODE on a plugin track | Keys in C major, root pads in the track's colour, held keys white |
| 17 | LOCK, Shift + pad 1; move faders; tap pad 1 | The mix comes back |
| 18 | LOCK, scene 4, tap a pad | A two-bar morph; the meters fill |
| 19 | LOCK, hold a pad, slide strip 1 | Morphs by hand |
| 20 | Restart the MPC software, LOCK | The snapshots are still there |
| 21 | Encoder; TEMPO + encoder; TEMPO tap; SWING + encoder | The data dial; tempo; tap tempo; swing |
| 22 | PLAY, Shift + PLAY, REC, Shift + REC | Play / stop, from start, record, overdub; meters show beat and bar |
| 23 | BROWSE, arrows, encoder; SONG; STEP | The MPC's Browser, worked from the JAM; Clip Matrix; step sequencer |
| 24 | GRID, AUTO, NOTE REPEAT, Shift + Page ◀ / ▶ | Quantise; automation; note repeat; metronome / loop |
| 25 | Power the MPC off and on, no deploy | The helper is running (`sh jam-helper.sh status`), started by `jam-helper.so` |

## With a real JAM (the tester)

1. Install: `./install.sh --device ni-jam <mpc-address>`, and restart the MPC software.
2. Plug the JAM straight into the MPC.
3. `./install.sh --probe <mpc-address>` and answer its questions. Send
   `ni-jam-report-<date>.txt` back.
4. If the probe wrote a `jam-map.json`, it is used at once (the helper restarts after the
   probe). Then the checklist above on the real JAM, in place of the page; also:

| # | Test | Expect |
|---|---|---|
| J1 | The pads' colours next to the MPC's clip colours | Close enough to tell clips apart |
| J2 | The strips' lights | Lit from the bottom, following the finger |
| J3 | Unplug and replug the JAM | Dark, then back within about 2 s |
| J4 | Plugged in through a hub | Note whether it works (power) |

## Results

| Date | Who | MPC, OS | What | Result |
|---|---|---|---|---|
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 1 Start | ✅ `ready`, no `failed`; the Clip Matrix shows the "Maschine JAM" window; lights reach the page (pads, strips, meters) |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 2 Plug off / on | ✅ off: the window goes from the Clip Matrix (`OnUnload`); on: `ready` within 1 s |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 9 LEVEL, strip 1 | ✅ track 1's fader follows (−31.6 dB at a third, +0.05 dB at 84%) |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 12 PERFORM | ✅ "Touch FX inserted on Out 1/2", the touch FX held while the finger is down |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 13 NOTES | ✅ recorded on JAM Keys: C E G C E G one by one up strip 1; a second finger on strip 4 plays F A C F A C at once |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 17 LOCK store / recall | ✅ Shift + pad 1 kept the mix (written to `snapshots.txt`); a tap on pad 1 put −31.6 dB back |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 20 Restart, LOCK | ✅ `LOCK: 1 snapshot(s) from snapshots.txt` |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 21 TEMPO + encoder | ✅ 95 → 98 → 95 BPM |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 23 BROWSE, SONG, STEP | ✅ Browser opens; Down and the encoder move its selection; Clip Matrix; step sequencer |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 25 Start after power-on | ✅ with the helper stopped, a restart of the MPC software started it through `jam-helper.so` (a real power-off not tried) |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 3 Pad launches a clip | ✅ "Classic Drum Machines" demo: the clip plays, its pad pulses, its scene goes green |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 4 Clip launched on the MPC | ✅ the pad and scene follow |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 5 Scene, Shift + scene 8 | ✅ the row launches; everything stops |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 6 Groups, MUTE / SOLO | ✅ selected brightest; MUTE + B: track 2 muted, B dim; SOLO + A: track 1 soloed, A yellow while SOLO is held |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 7 SELECT / DUPLICATE / CLEAR | ✅ select without launching; the clip copied to an empty slot; deleted |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 8 Arrows, Shift, Page | ✅ by 1 track; by 8 rows; Page by 8 tracks; the MPC's "Maschine JAM" box follows |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 10 Pan, sends, MACRO | ✅ strip 1 panned track 1 to L26 and back; bars right in each mode |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 11 CONTROL | ✅ Q-Link 1 follows the strip and reads back after Page ▶ / ◀ |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 14 NOTES, scene 2, Up | ✅ "JAM: C Minor, octave 2"; strummed C3 E♭3 G3 C4 E♭4 G4 |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 15 PAD MODE, drum track | ✅ the pad played the drum (track meter); velocity picker, banks A/B |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 16 Keys | ✅ on a drum track (the demo has no plugin track): scale layout, roots in the track's colour, held pad white, C3 at the chosen velocity |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 18 LOCK timed morph | ✅ "recall 1 over 8 beats", the meter fills, the volume arrives. ❌→✅ with the strips in NOTES, the scene buttons chose the scale in place of the morph time: fixed (LOCK comes first), checked on the MPC |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 19 LOCK by hand | ✅ +0.05 dB → −12.4 dB half way → −31.6 dB (the snapshot) |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 22 Transport | ✅ PLAY toggles, Shift + PLAY from the start, REC records, Shift + REC arms overdub (PLAY starts it, as on the MPC) |
| 2026-12-18 | developer | MPC Live III, 3.11.0.12 | 24 GRID, AUTO, NOTE REPEAT, metronome, loop | ✅ TC on/off; automation Read ⇄ Write (the MPC has no Off step here: README corrected); the note-repeat rates show while held; metronome and loop toggle |
