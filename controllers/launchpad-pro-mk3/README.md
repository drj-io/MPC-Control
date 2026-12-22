# Novation Launchpad Pro MK3 on the MPC

Use a **Novation Launchpad Pro [MK3]** as a control surface for a standalone **Akai MPC**:

- The 8×8 launches the clip matrix's clips, lit in **each clip's exact colour**. Playing
  clips pulse and queued clips flash, in time with the MPC.
- **Volume, Pan, Sends** and **Device** open the Launchpad's own drawn **faders**: track
  volume, pan, sends 1–4 and the Q-Links. Hit a fader softly and it glides; hit it hard
  and it jumps. The faders follow changes made on the MPC.
- **Note** follows the current track:
  - On a drum track it is a **drum rack of the MPC's 64 pads** (banks A–D), in their
    colours, played with real velocity.
  - On any other track it is the Launchpad's own scale keyboard, lit in the track's
    colour.
- **Sequencer** opens a **step view of the MPC's own step sequencer**: two bars (32 steps)
  of the selected clip for the pad you last hit, with the pads below to pick and play.
  **Session** goes back to the clips. **Shift + Sequencer** opens the Launchpad's own
  4-track step sequencer.
- The Launchpad's **Chord** mode, **Custom** modes and its own sequencer play MPC tracks.
  Its sequencer follows the MPC's tempo.
- **Fixed Length** turns the 8×8 into **64 snapshots of the mix**. You can recall a
  snapshot at once, or morph to it over 1 to 32 beats.

It's a **device script**: a Lua file the MPC loads by itself when the Launchpad is plugged
in. It needs no helper program and no computer once it is installed.

> **Status:** 🟡 works on an MPC Live III (MPC OS 3.11.0.12) with Launchpad firmware 0385.
> Some features haven't been tried by hand yet: see [Caveats](#caveats) and the
> checklist in [`docs/testing-launchpad-pro-mk3.md`](../../docs/testing-launchpad-pro-mk3.md).

## Requirements

- A Gen2 MPC on MPC OS 3.11.0.12 (it was built on an MPC Live III), with the **clip
  workflow** (the Clip Matrix). If every pad lights red, the MPC doesn't have it.
- A **Launchpad Pro MK3**, plugged into the MPC's USB host port. It is class-compliant
  and needs no drivers.

## Install

Run the installer from the project folder, as the [main README](../../README.md#install)
describes:

```
./install.sh --device launchpad-pro-mk3 mpc-live-iii.local
```

It copies two files to `/nvme/MPC Documents/Devices/Launchpad Pro MK3/` on the MPC. Save
your project, restart the MPC software (the installer offers to), and plug in the
Launchpad. It goes into DAW mode: the **Session** button lights and the pads show the
clips.

Check that it loaded: `ssh root@<mpc> 'journalctl -u acvs | grep launchpadProMk3'`. You
should see `script file loaded`, then `ready` and the Launchpad's firmware version once it
is plugged in.

## Session: the clips

The 8×8 is a window onto the clip matrix: each column is a track and each row is a scene.

| | Does |
|---|---|
| Pad | Launch the clip (and select it) |
| Shift + pad | Select the clip without launching it |
| Clear + pad | Delete the clip |
| Duplicate + pad, then another pad | Copy the first clip to the second slot |
| Scene button | Launch the row |
| Shift + scene button | Select the row; Shift + scene 8 stops all clips |
| ◄ ► ▲ ▼ | Move the window by one; with Shift, by eight |
| Play / Shift + Play | Play-stop / play from the start |
| Record / Shift + Record | Record / overdub |
| Quantise | Quantise (TC) on/off |

How a pad looks: in the clip's colour when the clip is ready, pulsing while it plays,
flashing green while it waits to start, and red while it records. A slot with no clip is
dark.

**The track buttons** (the row of eight under the pads) select tracks; the current track's
button is white. Record Arm, Mute, Solo and Stop Clip change what that row does:

| Button lit | The track buttons |
|---|---|
| Record Arm (red) | Arm or disarm the track |
| Mute (yellow) | Mute or unmute the track: lit = playing, dim = muted |
| Solo (blue) | Solo the track |
| Stop Clip (red) | Stop the track's clips; lit where something plays |

Press the lit button again to go back to selecting. Shift + Stop Clip stops every clip.

## Faders

| Button | The eight faders |
|---|---|
| Volume | The volume of the eight tracks in the window, in the tracks' colours |
| Pan | Their pan, centred |
| Sends | Send 1; press Sends again for sends 2, 3 and 4 |
| Device | The current track's Q-Links 1–8; ◄ ► switch to 9–16 and back |

Press the same button again, or Session, to go back to the clips. A fader moves to where
you hit it: slowly from a soft hit, at once from a hard one. A change made on the MPC moves
the fader too, except the Device faders, which take the Q-Links' values when you open
them. Volume follows the MPC's own fader law (the position squared).

## Note follows the track

- **On a drum track**, Note shows a drum rack of the MPC's pads: A01–A16 at the bottom
  left, B at the top left, C at the bottom right, D at the top right. Each pad is in its
  colour on the MPC and plays with the velocity you hit it.
- **On any other track**, Note is the Launchpad's own keyboard, in the scale chosen on
  the Launchpad, lit in the track's colour. Chord works the same way.

The keyboard, Chord and Custom send on the Launchpad's **MIDI** port, which the MPC plays
on the current track. If they don't sound, check **Menu → Preferences → MIDI/Sync**: the
*Launchpad Pro MK3 LPProMK3 MIDI* input needs **TRACK** on.

## Step view: the MPC's step sequencer

Press **Sequencer** and the 8×8 shows the MPC's own step sequencer, the one on its 16 step
buttons. It edits the **selected clip** (Shift + a clip's pad selects it), for the **pad
you last hit**, two bars at a time.

| Launchpad | Does |
|---|---|
| Rows 1–2 | Steps 1–8 and 9–16 of the first bar. A step with a note lights in the track's colour, an empty step dark grey (a little brighter on the beats). A tap adds or takes away a note, as the MPC's step button does. While the clip plays, a white light walks with it, where the clip is (not the song) |
| Rows 3–4 | The same for the next bar |
| Rows 5–8, left half | The 16 pads of a bank, pad 1 at the bottom left, as on the MPC. They play the MPC's pads with their velocity, and the pad you hit becomes the pad you edit (it pulses) |
| Scene buttons 1–4, ▲ ▼ | Banks A–D |
| ◄ ► | The two bars before / after (lit where there are bars to go to) |
| Session | Back to the clips |
| Sequencer again | Stays in the step view |
| Note, Chord, Custom, a fader button, Fixed Length | Leave the step view for those |
| Shift + Sequencer | The Launchpad's own sequencer (below), from the step view or the clips |

Good to know:

- A script can't read a clip's notes on the MPC, so the step view **reads the MPC's step
  button lights**, and taps its step buttons. They show one bar, so the step view turns
  the MPC's step page (its Prev / Next) to reach the other bar. You'll see the MPC's step
  buttons flick to the other bar and back. **Opening the step view on another clip sends
  them to bar 1.** After that they rest on the bar you tapped last. Turning the page doesn't move the play
  position.
- Don't page with the MPC's own step Prev / Next while the step view is open: the
  Launchpad counts the pages itself. If you did, open the step view again.
- **The white light follows the clip, not the song.** A clip launched in the middle of the
  song starts on the next bar line, and Play after Stop starts it again on the next bar line.
  The step view keeps count of that. It also checks itself against the MPC's own step
  buttons: while the MPC plays, the step under the MPC's playhead lights green there.
- A script can't ask how long a clip is either. **Until the clip has played a little, it
  counts as two bars.** The step view looks at that green light now and then while the
  clip plays. Once the clip has gone round once (a bar or two more on a long clip), the
  length is known: ► lights if there are bars 3 and on, and on a one-bar clip rows 3–4 go
  dark. The length is kept for that clip until the MPC software restarts. If the clip
  changes (made longer, say), the step view notices the light no longer fits, sends the
  MPC's step buttons back to bar 1 and learns it again.
- Each light read costs the MPC a millisecond or more, so they are spread out: a step you
  tap is read again within 0.1 s, both bars after you change pad, bar, clip or track, and
  otherwise one step of the bar the MPC shows every 0.1 s. A change made on the MPC's step
  buttons shows up within about 2 s; one made to the other bar (in the grid, say) when you
  next change pad or bar.
- The first time the step view opens after the MPC software starts, it takes about a second
  before the steps light: the MPC's step page is sent back to bar 1 first. After that it
  opens at once, on the bars you left (on another clip: its bars 1–2), and bars already read
  show at once when you move with ◄ ►, then are read again.
- The steps are 16ths in 4/4: the playhead assumes it. With the MPC's timing correct (TC)
  at another value, or another time signature, the MPC's steps and the walking light no
  longer match. If the green light keeps not fitting, the step view stops looking at it and
  the white light follows the launches alone.
- On a keys track the MPC's step buttons edit the last note played; the pads play that
  track's pads.

## Its sequencer plays the MPC

The Launchpad's step sequencer (**Shift + Sequencer**) has four tracks, each sending on a
MIDI channel of its own. To have it play MPC tracks in time:

1. **Menu → Preferences → MIDI / SYNC**: under *Sync Send*, set **Send** to **MIDI Clock**
   (double-tap the field for the list). Then, under *Output Ports*, turn on **SYNC** for
   *Launchpad Pro MK3 LPProMK3 MIDI*. This also makes the pads pulse and flash in the MPC's
   tempo.
2. On the Launchpad (Sequencer settings), give its tracks **MIDI channels 2, 3, 4 and 5**.
   Channel 1 is the clip launcher's, and channel 9 the drum rack's.
3. On the MPC, set each track that should play to take MIDI input from the Launchpad on
   one of those channels.
4. Press Play (or Play Start) on the MPC: the Launchpad's sequencer starts, runs in the
   MPC's tempo, and stops with it.

Leave the sequencer to the MPC: **don't start it with the Launchpad's own Play button.**
Started from the Launchpad, it runs on its own clock (120 BPM) and ignores the MPC's
tempo and Stop. If that happens, stop it on the Launchpad, then press Play on the MPC.
The MPC only sends clock while it's playing, so with the MPC stopped the Launchpad's
tempo view stays blank. Receiving clock is on by default on the Launchpad: hold **Setup**,
press the 4th track-select button, and the first pad of the third row from the bottom
(**Receive**) is bright when it's on.

## Snapshots

Press **Fixed Length** (lit yellow): the 8×8 shows 64 snapshot slots.

| | Does |
|---|---|
| Shift + pad | Keep the mix of the eight tracks in the window (volume, pan, sends 1–4, mute, solo) |
| Pad | Bring it back |
| Clear + pad | Forget it |
| Scene buttons 1–6 | How long a recall takes: at once, or a morph over 1, 4, 8, 16 or 32 beats |

While a morph runs, its pad pulses and the scene buttons fill up from the bottom. Press
Fixed Length again for the clips.

Snapshots stay while the MPC software runs, also when you unplug the Launchpad. They are
**lost when the MPC restarts**: a device script can't write a file.

## Caveats

**Where it has been tried**

- Only on an **MPC Live III, MPC OS 3.11.0.12**, with Launchpad firmware **0385**. Other
  Gen2 MPCs and MPC OS 3.10.1.12 should load it but are untested. The MPC may refuse it on
  other OS versions (see [signing](../../README.md#editing-the-script-and-signing)).
- Tried by hand: the clips and their colours, the track buttons, the Volume, Pan, Sends
  and Device faders, Note following the track, the Launchpad's sequencer on the MPC's
  clock, and the step view.
- **Not yet tried by hand:** snapshots and morphs, Chord on a plugin track, Clear and
  Duplicate on clips, and the drum rack's velocity across all four banks. The tests on a
  computer cover them, but please report what you find.

**The Launchpad**

- **Session stays lit in the step view, and Sequencer stays dark.** The step view is drawn
  on the Launchpad's Session layout, and in DAW mode the Launchpad lights its mode buttons
  itself: a script can't change those lights.
- **Unplugging and plugging in again** sometimes leaves the Launchpad dark on MPC OS 3.11:
  the MPC sees it but doesn't open it. Restart the MPC software (save first).
- **The keys are the Launchpad's own.** Note on a keys track uses the scale chosen on the
  Launchpad, not the MPC's Pad Perform scale, which the MPC doesn't give to scripts.
- **Aftertouch** goes to the current track (the MPC passes it on, not the script). Set it
  to Poly or Off on the Launchpad if it changes the sound.
- **The Launchpad's own sequencer** must be started and stopped by the MPC, with MIDI clock
  sent to the Launchpad (see [Its sequencer plays the MPC](#its-sequencer-plays-the-mpc)).
  Started from its own Play button, it runs at 120 BPM and ignores the MPC.

**The step view**

- A script can't read a clip's notes or length, so the step view **reads and presses the
  MPC's step buttons**. You'll see them flick between bars, and the MPC's own step
  Prev / Next shouldn't be used while it's open.
- **A clip counts as two bars until it has played round once.** Then its real length is
  known, until the MPC software restarts.
- **Steps are 16ths in 4/4.** With another timing correct (TC) value or time signature,
  the steps and the walking light don't line up.
- The first open after the MPC software starts takes about a second. A change made on
  the MPC shows on the Launchpad within about 2 s, or on the other bar only when you next
  change pad or bar.
- While it's open and the MPC plays, the script uses about 2 ms of every 20 ms of the
  MPC's time, a little more for a moment as it opens. No stutter has been noticed, but
  close the step view if the MPC's screen feels slow.

**Other limits**

- **Snapshots are lost when the MPC software restarts**: a device script can't write a
  file.
- The **Device** faders take the Q-Links' values when you open them, but don't follow a
  Q-Link turned on the MPC while they're shown.
- Needs the **clip workflow** (the Clip Matrix). Without it every pad lights red.

## Troubleshooting

- **Every pad red.** The MPC has no clip workflow (Clip Matrix).
- **Pads dark or in the wrong colours.** Check the journal (see Install). If the colours
  are near but not exact, the Launchpad isn't taking the RGB messages: please report it,
  with the firmware version from the journal.
- **Holding a pad changes the sound of the current track.** That is the Launchpad's
  aftertouch, which the MPC passes to the current track. Set it to **Poly** or **Off** in
  the Launchpad's settings.
- **Plugging in again** always starts on Session with the track buttons selecting;
  snapshots are kept.
- **Dark after unplugging and plugging in again.** On the MPC Live III (MPC 3.11) the
  Launchpad sometimes isn't picked up again after an unplug: the MPC sees it, but doesn't
  open it. Restart the MPC software (save first) and it comes back. If it happens every
  time, update the Launchpad's firmware with Novation's Components.
- **The sequencer ignores the MPC's tempo or Stop.** It was started from the Launchpad's
  own Play button. Stop it there, then press Play on the MPC (see above).

## Files

- `launchpadProMk3.lua`: the script. **If you edit it, re-sign it**
  ([`tools/README.md`](../../tools/README.md)); the MPC won't load a script that doesn't
  match its checksum.
- `launchpadProMk3.ini`: the signed descriptor the MPC reads.
- `device.ini`: the unsigned template used for signing. It also explains which port the
  script takes.
- The protocol: [`docs/protocol-launchpad-pro-mk3.md`](../../docs/protocol-launchpad-pro-mk3.md).
