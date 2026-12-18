# Testing the Push 2

Two layers: checks that run on a computer with no MPC, and a hands-on checklist on the
MPC. (The APC mini mk2's are in [`testing.md`](testing.md).)

## On a computer

```
tests/run.sh push-2
```

Checks that `push2.lua` is valid Lua, that its signed `.ini` is there, and runs
`tests/push-2/push2_test.lua`: the real script against a stand-in for the MPC
([`tests/lib/mpc_stub.lua`](../tests/lib/mpc_stub.lua)). It covers loading and unloading
(no mappings or listeners left behind), the pad-to-clip mapping, every clip state's
light, the palette messages, transport keys and their lights, the tempo and track
encoders, Q-Link mode, the lower row's modes, window moves, the Note-mode layouts, the
display state, `settings.txt`, the play colour, the themes and the MPC keys (screens,
clips, Add Track's choice of track type, choosing a plugin and a preset, the Browse page, the
lights of played keys, the MPC's own buttons, Delete, swing, and an MPC that offers none of them). With Go installed it also
tests the display helper (`controllers/push-2/helper`): every theme draws every kind of
state, the frame format, saving a theme, and that the theme names in the script, the
helper and `device.conf` are the same.
More in [`tests/README.md`](../tests/README.md).

The stand-in only knows what the MPC was seen to offer, so it can't prove a call works on
the MPC. That is what the checklist is for.

## On the MPC

1. Plug the Push into the MPC's USB-A port, with its power supply.
2. **Save your project**, then `./install.sh --device push-2 --restart <mpc-address>`.
3. The installer prints the log lines; or
   `ssh root@<mpc-address> 'journalctl -u acvs | grep "push2: "'` →
   `script file loaded` and `ready`, and no line containing `failed`.
4. Use a **scratch** project with a few tracks (one drum, one plugin) and coloured clips.

| # | Test | Expect |
|---|---|---|
| 1 | Start-up | Pads flash white for a second, then show the clip matrix |
| 2 | Clip colours | Each clip's pad is close to its colour on the MPC; recolour one and the pad follows |
| 3 | Launch / stop | A pad launches its clip; the pad blinks, then pulses, between the clip's colour and white; an empty slot stops the track |
| 4 | Select + pad | Selects the clip on the MPC without launching it |
| 5 | Scenes | A scene button launches the row and turns white (the play colour) |
| 6 | Window | Arrows move by one, Page / Octave by up to eight (needs more than 8 tracks or scenes). Each is lit only while the window can move that way |
| 7 | Lower row | Current track white; pressing another selects it. Lit straight after an MPC restart, without moving the window |
| 8 | Mute / Solo / Stop Clip | Each mode acts on the track pressed; lights follow changes made on the MPC |
| 9 | Shift + lower row | Arms / disarms the track; Shift + Stop Clip stops everything |
| 10 | Play / Record | Drive the MPC; lights follow when started and stopped from the MPC |
| 11 | Metronome, Quantize, Double Loop, Automate, Undo | Each toggles its MPC setting and its light follows |
| 12 | Tap Tempo, tempo encoder | Tempo changes; Shift + tempo encoder moves by 0.1 |
| 13 | Encoders | Volume moves the right way at a usable speed; Pan and Sends 1–4; master encoder; Shift = fine |
| 14 | Q-Links | Upper-row button 7, then the encoders move the MPC's Q-Links |
| 15 | Note mode, drum track | Bottom-left 4×4 plays the kit, in the pads' colours |
| 16 | Note mode, plugin track | All pads play notes; touch strip bends; Layout switches keys ↔ drum pads; changing track picks the layout |
| 17 | Stray input | Touching an encoder, or pressing a pad hard in Session mode, makes no sound |
| 18 | Idle buttons | Shift, Select, Undo, Tap Tempo visibly lit, and the arrows, Page and Octave where the window can move; Convert dark |
| 19 | With an APC mini mk2 | Both plugged in: each works, and neither changes the other's lights |
| 20 | Unplug / replug | Comes back by itself, lights correct |
| 21 | Octave in Note mode | In the 4×4 layout, Octave ▲ ▼ step the MPC's pad bank (the MPC shows it) and the pads follow |
| 22 | Keys layout and Octave | Rows a fourth apart from C1; Octave ▲ ▼ move it to C2 and C3 and back, lit only where there is somewhere to go; the same pitch sounds from every pad that shows it; velocity feels right |
| 23 | Display | With the helper running (`controllers/push-2/helper/deploy.sh <mpc-address>`): encoder modes along the top, values in the middle, track names along the bottom, all following the MPC |
| 24 | Playing clips | A playing clip's pad pulses between its own colour and white, a queued one blinks between them; a white clip pulses dim to bright white; the clip can still be told by its colour |
| 25 | Setup | Setup steps through the 21 themes, Shift + Setup back: the lights and the display change together, the display names the theme, and mute, solo, record and play stay easy to tell apart in each |
| 26 | Theme is kept | After choosing a theme with Setup: unplug and replug the Push, and restart the MPC software; it comes back in that theme (helper running) |
| 27 | Installer settings | `./install.sh --theme neon --play-colour FF8800 --no-restart <mpc-address>`, replug: neon, and playing clips pulse to orange. A plain `./install.sh --device push-2 --no-restart` afterwards changes neither |
| 28 | Chords trial (done: failed, and the Chords layout was removed) | A fourth layout mapped each pad to three virtual pads, for a triad |
| 29 | Scale page | Scale lights up and the display shows the page. Each root button, layout (upper 7), rows (lower 7), scale (upper / lower 8) and the Swing encoder changes what the pads play at once; the display and the MPC's screen name it. Scale again: both rows are tracks and encoder modes as before |
| 30 | In key | D Dorian, in key: the bottom row plays D E F G A B C D, the next row starts on G; no pad anywhere plays a note outside the scale. Thirds: the next row starts on F. Sequential: it carries on from E |
| 31 | Chromatic and Piano | Chromatic: every pad plays, a semitone apart along a row; scale notes lit, others dark. Piano: white keys on rows 1, 3, 5, 7, black keys above them in their gaps, the gaps dark and silent |
| 32 | Lights | Root pads in the current track's colour, the scale's other notes white; changing track, or the track's colour, changes the roots. A white track: roots white, scale notes dim |
| 33 | Octave with scales | Octave ▲ ▼ in each layout keep the root bottom-left; pads past either end of C1–D♯7 are dark and silent; each button is lit only where it can go. No note hangs after changing the scale with no pad held |
| 35 | The display after a power-on | After an install, the display works without anything else being run. Switch the MPC off and on (Push connected): the display comes on by itself. Journal: `push2: display: helper asked for, through push2-helper.so`, and the MPC software's exit at the next restart is a clean one (`acvs.service: Deactivated successfully`, no `SEGV`). With `push2-helper.so` deleted from the Push 2's folder: the display stays dark, the journal says why, and `./install.sh --device push-2 --no-restart <mpc>` brings it on |
| 36 | The display after a late plug-in | With the helper running and the Push unplugged, plug the Push in: the display comes on |
| 37 | The display and the MPC software | With the helper running, restart the MPC software: the display goes dark while it is down and comes back with the script, with nothing run from the computer. `./install.sh --uninstall --device push-2`: the display goes dark and `systemctl status push2-helper` on the MPC finds no such service |
| 38 | Screens | Mix, Clip, Device and Master each show their MPC screen (Channel Mixer, Clip Matrix, Track Edit, Main); Shift + Browse the MPC's Browser (Browse alone: row 49); Shift + Mix the Pad Mixer, Shift + Clip the Grid. The key of the screen shown is bright, also when the screen is changed on the MPC |
| 39 | Repeat, User, Accent | Repeat held with a drum pad held repeats it, and stops on release; Repeat is bright while held. User switches 16 Level, as the MPC's own button does. Accent is dark and does nothing |
| 40 | New and Duplicate | Select an empty slot (Select + pad): New makes a clip there. Select a clip: Duplicate copies it to the next empty slot below. Shift + New adds a scene holding what is playing. Undo takes each back |
| 41 | Delete | Session: Delete held (red) and a pad removes that pad's clip without launching it, also with the window moved; an empty slot does nothing; without Delete the pad launches as before. Note mode: Delete held with a pad while playing erases that pad's notes, as the MPC's Erase does |
| 42 | Add Track | Add Track is bright and the display names six track types over the six left upper buttons, which are lit; the lower row is dark. Each makes its kind of track and the display goes back (Plugin goes on: row 46). Add Track again, or Scale, leaves without making one |
| 43 | Fixed Length | Dark, and does nothing (MPC OS 3.10.1 has no function for it) |
| 44 | Swing encoder | Changes the MPC's swing, a step a click, and the MPC's screen names the value; on the scale page it scrolls the scales and leaves the swing alone |
| 45 | Convert, and the rest | Convert is dark and does nothing. Rows 1 to 34 still hold. Unplug the Push while Repeat is held: the MPC's Note Repeat does not stay on |
| 46 | A plugin for a new track | Add Track, then Plugin: a plugin track is made, and the Push's display lists the MPC's instruments by name in the theme's look, the chosen one in the middle: the plugin the new track has (the MPC's default, which the MPC's Main screen names), within two seconds. Nothing opens on the MPC's screen. The Swing encoder, the eight encoders, Up / Down, Previous and Next move through the list, which stops at either end. Select puts the chosen plugin on the track (the MPC's Main screen names it), built-in and add-on alike, and goes on to its presets. The helper's log says `plugins: N instruments listed` |
| 47 | The preset | After Select the display lists presets, the current one marked in the middle and nothing listed past either end. The encoders, the arrows, Previous and Next step through them and each is heard when played. Plugin goes back to the list of instruments, which opens at the plugin just chosen; Done leaves, and the upper row is the encoder modes again |
| 47a | Preset categories | On Hype (or Fabric, Mini D…): the right of the display names the preset's category and its place in it ("Preview, 1 of 85"); the first preset says Other. Right and Category > go to the first preset of the next category, and the MPC's screen names the same preset; Left and < Category go back one category, from anywhere in it. Left is dark in the first category, Right in the last. The journal has no `preset categories:` line (that line means a category's preset was loaded from its file because the number didn't work). On Fabric Piano: no category is named, Left and Right are dark |
| 48 | Add Device, and leaving | On a plugin track Add Device shows the list of instruments (row 46), at the track's plugin, and is bright; Shift + Add Device goes straight to the presets. Close, Add Device again and Scale each leave, and the track's plugin is unchanged. With a window open on the MPC, Select says so on the MPC's screen and loads nothing. With the helper stopped (`systemctl stop push2-helper`) and `/tmp/push2-plugins.lua` removed, Add Device offers the presets only. On a track that isn't a plugin track it opens the MPC's Sounds. Nothing else on the MPC changes at any point |
| 34 | The key is kept | Choose a key, wait three seconds: `settings.txt` on the MPC has `root`, `scale`, `layout` and `rows` lines. Unplug and replug the Push, and restart the MPC software: it comes back in that key (helper running) |
| 49 | Browse | Browse is bright and the Push's display lists the places (Internal, each drive, Factory content, Factory tracks) in the theme's look; the MPC's screen does not change. The Swing encoder, the eight encoders, Up / Down, Previous and Next move through the list, which stops at either end; a folder's name ends in `/`. Open and the Right arrow go into a folder, whose name is then beside the list; Folder up and the Left arrow go back, onto the folder just left. On a sample the last button says Load: the MPC says "Loaded …" and the sample is in the project. On a kit (`.xtd`) it says Load to track, and the current track's instrument becomes that kit. A preset (`.xpl`) loads onto a plugin track and is refused, with a message, on another. The page stays open after a load. Close and Browse again leave; the next Browse opens in the same folder. Projects are not listed. With a window open on the MPC, Load says so and loads nothing. Shift + Browse shows the MPC's own Browser. With the helper stopped (`systemctl stop push2-helper`), Browse shows the MPC's own Browser after two seconds |
| 50 | The keys through the helper's keyboard | The journal says `push2: keys: played by the helper's keyboard (Push 2 Keys)` on Note, and the MPC lists "Push 2 Keys" among its MIDI inputs. Each pad plays the note its light stands for, in every layout and scale, once, at the velocity it was hit with, and the MPC records it. Set the MPC's Pad Perform (NOTES) to Notes or Chords: the Push's keys play the same notes as before. No note hangs after a change of scale or octave with pads held, after Session with pads held, or after unplugging the Push |
| 51 | The keys without the helper | Stop the helper (`systemctl stop push2-helper` on the MPC) while in Note mode: within a few seconds and a pad press or two the keys sound again, through the MPC's pads, and the journal says so. They are right only with Pad Perform on Chromatic, Continuous. Start the helper again (the installer with `--no-restart`), change the scale: the keyboard plays again |
| 52 | Played keys light | In the keys layout (helper running), a pad that is held is green, and so is every other pad with the same note; each goes back to its own colour when the last pad holding the note is let go. No pad stays green after a change of octave or scale with pads held, or after Session and Note |
| 53 | Played notes on the display | Under the tempo the display names what is held: the notes for keys, lowest first (`C1 E1 G1`, spelled as the scale is), the MPC's pad for a drum pad (`A05`; the letter follows the pad bank). The names are bright while held and stay, dimmer, for a second or two after. In Session nothing is named. On the scale page they show in place of "Pads from …" |
| 54 | Drum pads a sequence plays | Drum layout, a drum sequence playing: a pad of the 4x4 turns green while the sequence sounds it and goes back to its colour after. Most hits show (short ones can be missed, and a pad's first hit after Play). Nothing turns green when the MPC is stopped, in Session mode or in the keys layout. The MPC's own screen stays usable while it plays. With `playbackLights = off` in `settings.txt` (and the Push plugged in again) no pad turns green |
| 55 | Count-in | Shift + Metronome: the MPC's screen says "Push 2: count-in off" (or on), and the next recording starts without (or with) the count-in. Metronome alone still switches the metronome, and its light follows only that |
| 56 | The octave is kept | In the keys layout press Octave ▲, wait three seconds: `settings.txt` on the MPC has `octave = "1"`. Unplug and replug the Push: Note mode comes back an octave up. `octave = 5` written by hand: the default, and the journal says what it may be |
| 57 | A choice made without the helper | Stop the helper (`systemctl stop push2-helper` on the MPC), choose another theme with Setup and unplug and replug the Push: it comes back in that theme, and the journal says `not saved yet, kept from the Push: theme`. The replug starts the helper again, and within a few seconds `settings.txt` has the theme |
| 58 | Nothing left of the test tools | No `push2: probe:` line in the journal after the script is loaded, also with a `probe.lua` beside the script; Convert logs nothing |
| 59 | A sample onto a pad | Drum track current: hit a pad, then Browse and Load a sample. The MPC's screen says "Loaded … onto Pad …" naming that pad, and the pad plays the sample |
| 60 | Preview | Browse, Preview on (upper button 5): the MPC's screen shows its Browser on User > Push 2 Preview within a second or so, and the sample the list rests on is heard. Each sample you stop on is heard, a track file or folder is not; moving on stops it. Nothing is loaded (the project's samples and the undo history are as they were) and no pad is touched. Close: the MPC's screen goes back, and its ▶ is as you had it |
| 61 | Preview, the edges | Right arrow on a sample with Preview off: heard. A .aif, then a .wav: both heard. Take the MPC's Browser to another folder by hand, then preview: it goes back to Push 2 Preview and the sample is heard. To zone and Load while Preview is on: they work, and the MPC's Browser shows again after To zone. With a window open on the MPC: said, nothing played. Sort the MPC's Browser by name: the preview says to sort by Modified. Unplug the Push while a preview plays: it stops, and the MPC's screen goes back |
| 62 | Arrows on the Browse page | With Browse open: Up is dark on the first name and Down on the last; Left is dark at the list of places and lit inside a folder; Right is lit on a folder and dark on a file. In the lists of plugins and presets Up and Down follow the list. After Close the arrows show where the clip window can go again |
| 63 | Pad zones layout | Drum track, Note, then Layout: the MPC's screen says "pad zones", and the 8×8 shows sixteen blocks of 2×2 in the pads' colours, every other block dim. On a pad that plays a different sample from each zone, the four Push pads of its block play the four samples. **Note which Push pad of a block plays which corner of the MPC's pad.** Octave ▲ ▼ change the pad bank. Layout again: keys |
| 64 | Load to zone | Drum track, a pad hit, Browse on a sample: upper button 6 reads "To zone 1" and the four left lower buttons are lit, the first bright. Press it: the MPC's screen flips to Track Edit for a few seconds, comes back, and says "Pad …: one sample on all zones" (if the pad wasn't so already), then "Loaded … to Pad … Zone 1"; the lower buttons move on to zone 2. On the MPC, Track Edit, Tune/Mix for that pad: layer 1 has the sample and all four corners lit, layers 2 to 4 none. Zone 2: "2 zones, side by side", layer 1 the left corners, layer 2 the right; the left half of the pad plays the first sample, the right half the second. Zone 3: "4 zones", layer 1 on the bottom left and top right, layers 2 and 3 on their own corners. Zone 4: each layer on its own corner, each corner of the MPC's pad plays its own sample |
| 64a | Auto-zone in Setup | Setup, encoder 2: Side by side → Stacked → Off. Stacked: on an empty pad, zones 1 then 2: layer 1 on the bottom corners, layer 2 on the top ones. Off: one load to zone 1 leaves layer 1 on the bottom left corner only, the other layers one corner each. The choice is kept after a replug |
| 65 | Load to zone, the edges | A lower button chooses the zone, and upper button 6 names it. In the pad zones layout, hit a Push pad and open Browse: the zone is that pad's. Hit another pad while a load is working: it stops, says "another pad was hit", and the sample is not in the project. On a plugin track, while recording, with a window open: said, nothing changed. With the display helper stopped: the sample goes in and the message says the zones were not set. On the MPC XL: the same |
| 65a | Load to zone: please wait | While a load works, the Push's display shows "Loading to zone N" with the step under it, and the Push takes no presses, encoder turns or pad hits: scroll, press buttons and hit pads during a load; none of it does anything, and the load finishes. Afterwards the drum pads play again and the list moves |
| 66 | Keyboard page | Keys layout (helper running), Shift + Note: the MPC's screen says "keyboard on the display" and the Push's display shows a piano keyboard. A held key is lit at the right place and octave, and stays, dimmer, for a moment after. C E G: "C"; with D: "C add9"; E G C: "C/E"; D F A C: "Dm7"; two neighbouring keys: the notes alone. The buttons round the display work as before. The scale page shows over it. Shift + Note again: the mixer. Each theme: the lit keys stand out |
| 67 | The chord's root | On the keyboard page, C E G: the C is in another colour than the E and the G. E G C (the C on top): still the C. Two C's an octave apart with E and G: both C's. Notes that are no chord: all one colour |
| 68 | Setup page | Setup is bright and the display shows "Theme" over the first encoder with its value, and "Close" over the last button. Encoder 1 turns through the themes (lights and display change); the button under Theme steps on, with Shift back. The other encoders do nothing. Setup again or Close: the mixer, and the encoders are the mixer's. After three seconds `settings.txt` has the theme; after a replug the page shows it |
| 69 | Where a sample goes | Drum track, Browse: the right margin says "Loads to" / "pad A01" (the pad hit last). Hit another pad on the Push or the MPC: within half a second the margin names it, and the MPC's pad bank does not move. Load and To zone go to that pad. On a plugin track the margin names no pad |
| 70 | Master is home | In Note mode with the scale page open, or with the keyboard on the display (Shift + Note), or in Browse or Setup: Master shows the MPC's Main screen, the pads are Session (clips launch), the display is the mixer, and Scale is not bright. Scale opened and closed again does not bring the keyboard back |
| 71 | Chromatic colour layout | Note mode, Scale, Layout to Colour: the pads play as Chromatic; in C major C is green, D blue, E purple, F pink, G red, A orange, B yellow, on every pad with that note; C♯, D♯, F♯, G♯, A♯ are dark but still play. A held pad is white. Another root or scale moves the colours with it (D dorian: D green, F purple). The display names the layout Colour; it is kept after a replug. Purple and pink are easy to tell apart, and orange from yellow. Layout again: Colour dim, the same colours paler and darker, still easy to tell apart |

## Results: MPC XL, MPC OS 3.10.1.12, 2026-12-09

Installed with `install.sh --device push-2`. The MPC loaded the script beside the APC
mini mk2's (both logged `script file loaded`), and it logged `ready` with the Push
connected and no `failed` lines.

| # | Result |
|---|---|
| 1 | ❔ not reported |
| 2 | ✅ pad, scene and track-row lights reported as looking right; a recolour not tried |
| 3 | ✅ playing clips pulse |
| 4 | ✅ Select + pad selects without launching |
| 5 | ✅ scene buttons look right; launching a row not reported |
| 6 | ✅ after a fix. Page and Octave did nothing at first, with nothing logged. They called the MPC's `BankLeft/Right/Up/Down`; made of single steps instead, as the arrows are, they were reported working. Whether the `Bank` calls never work or only lacked room for a whole window wasn't established |
| 7 | ✅ lit by itself after an MPC restart |
| 8 | ✅ Mute, Solo and Stop Clip modes |
| 9 | ✅ Shift + lower row arms a track; Shift + Stop Clip not reported |
| 10 | ✅ Play and Record correct |
| 11 | ✅ all five, lights following the MPC |
| 12 | ✅ tempo encoder, with Shift, and Tap Tempo |
| 13, 14 | ✅ encoders work, including Q-Links |
| 15 | ✅ drum track plays from the 4×4 |
| 16 | ✅ plugin track plays from the pads; touch strip and Layout not reported |
| 17 | ✅ no stray sound |
| 18 | ✅ after a fix. Page and Octave were dark at first: the idle white level (9%) was too low. Trying levels by hand (`tools/mpc_midi.py`) showed 12%, 38% and 100% all visible; 38% built in and confirmed lit under the script |
| 19 | ✅ both controllers together |
| 20 | ✅ unplug and replug |
| 21 | ✅ on a drum track Octave ▲ ▼ change the pad bank and the 4×4 follows. In the keys layout the bank changes too (journal) but, as expected, the notes don't |
| 22 | ✅ reported working: rows a fourth apart, Octave ▲ ▼ shifting by octaves, with no errors in the journal. Several Push pads mapped to one MPC virtual pad is accepted. Built on a trial that showed virtual pad *n* plays note 36 + *n* on a plugin track whatever the pad bank |

The journal shows Note mode used in this session, in both the keys and the drum layout,
with no `failed` lines; what was heard wasn't reported. A drum pad coloured `FFFF00`
(not one of the MPC's 27 colours) was shown as the nearest of them, `E6FF00`.

## Themes and the play colour: 2026-12-09

Built after the results above; rows 23 to 27 are theirs.

| # | Result |
|---|---|
| 23 | ✅ first, plain layout seen on the Push and reported as looking great. The themed layouts are not reported yet |
| 24, 25 | ❔ not reported |
| 26 | 🟡 a theme chosen with Setup (arc) was saved to `settings.txt` by the helper, and after an MPC software restart the journal shows `settings: theme arc`. What the Push showed, and a replug, are not reported |
| 27 | 🟡 the installer's part is checked on the MPC: `--theme` and `--play-colour` write `settings.txt` as described, one option alone keeps the other's line, and a plain reinstall leaves the file alone. What the Push then shows is not checked |

The lights' colours of the themes were chosen on a screen, not on a Push, where
colours come out differently (greens stronger, dim colours darker). Expect some to need
adjusting after row 25.

The ten themes added on 2026-12-09 (pulsar, refinement, brutalism, retrofuture,
afrofuture, swisspunk, technoindustrial, zine, renaissance, artificer) are drawn and
checked as pictures only: neither their lights nor their display have been looked at on
the Push, and how smoothly refinement's moving numbers run on the MPC is not measured.

## Scales: 2026-12-09

Built after the results above; rows 28 to 34 are theirs. The build loaded on
the MPC XL after a restart: `script file loaded`, `settings: theme arc, play colour theme,
keys C Major, chromatic`, `ready`, no `failed` lines, and the status line carries the new
`page`, `root`, `layout`, `rows` and `scale` fields.

| # | Result |
|---|---|
| 28 | ❌ chords don't work. The journal shows the Chords layout chosen three times with no `failed` line: the MPC accepts several virtual pads for one pad, but doesn't play them together. The layout was removed |
| 29 | 🟡 the journal shows the scale page opened and closed, and roots, scales, row spacings and layouts chosen from it, each followed by its `save` line, with no `failed` lines. What was heard and seen is not reported |
| 30 to 33 | ❔ not reported |
| 34 | 🟡 after the session `settings.txt` held `root = "A"`, `scale = "lydian"`, `rows = "fourths"`, `layout = "inkey"` and the theme, written by the helper. After the next MPC software restart (the build without Chords) the journal's `settings:` line named the saved theme and key. A replug is not reported |

## The display helper as a service: 2026-12-10

Built after the results above; rows 35 to 37 are theirs.

| # | Result |
|---|---|
| 35 | ✅ **Install:** after `./install.sh --device push-2 --no-restart` the helper ran as the service `push2-helper` and its log showed it drawing (`display: /dev/bus/usb/…`). **Start by the script, with an MPC software restart standing in for a power-on:** the helper was stopped and the MPC software restarted; the journal said `push2: display: helper asked for, through push2-helper.so`, then `push2: ready`, systemd logged `Started Push 2 display helper` in the same second, the helper claimed the display, the library was mapped into the MPC software and no shell was left behind. **Exit with the library loaded:** at the next restart the MPC software ended with `acvs.service: Deactivated successfully`, no `SEGV` and no core dump; the new one logged `helper asked for, through push2-helper.so` again and the helper already running (same process) carried on. **Power-on:** the user switched the MPC off and on and the display came up by itself; the journal of that boot has `helper asked for, through push2-helper.so`, `push2: ready` and `Started Push 2 display helper` in one second, and the helper's `display: /dev/bus/usb/…` two seconds later. With `push2-helper.so` deleted: not tried. **What did not work, before the library:** Lua's own libraries (`helper not started: this MPC gives a script no way to run a program (package.loaded has: OrderedTable base debug json json-ordered math package string table)`), and the MPC's autorun (after a power-on with an `autorun.sh` in the root of the internal drive and of a FAT32 stick, the MPC asked nothing and the display stayed dark; reported by the user) |
| 36 | ❔ not run |
| 37 | 🟡 the restart half, from the journal: the helper ran on through an MPC software restart (same process before and after) and logged `display: /dev/bus/usb/…` again once the script was ready. What the display showed during the restart is not reported. `./install.sh --uninstall --device push-2`: the helper stopped and afterwards `systemctl status push2-helper` said `Unit push2-helper.service could not be found` |

## The MPC keys, and choosing a plugin and a preset: 2026-12-10

Rows 38 to 48, on the MPC XL (MPC OS 3.10.1.12). What is marked "from the journal" was
read from the script's log while the Push was being used; what the Push's display and the
MPC's screen showed at the time is not reported unless it says so.

| # | Result |
|---|---|
| 38 | 🟡 Browse, Master, Mix and Device changed the MPC's screen (from the journal: `Browser`, `Main Mode`, `Track Mixer`, `Track Edit`). Clip, Shift + Clip and Shift + Mix ❔ not reported |
| 39 to 41 | ❔ not reported |
| 42 | 🟡 the choice of track type made tracks (a plugin and an audio track were seen on the MPC). The display's menu page ❔ not reported |
| 43 | ✅ dark: the journal names Fixed Length as without a function |
| 44, 45 | ❔ not reported |
| 46 | 🟡 from the journal and a screenshot: Add Track, then Plugin made "Plugin 001", the MPC opened its list within the first look, the script showed the plugin page, and after Select the track's plugin was another one (Nacht in place of Fabric). The helper logged no failure to read the MPC's screen and used no measurable processor time. What the Push's display showed, and Type and Maker, ❔ not reported |
| 47 | 🟡 from the journal: the preset list followed the new plugin (its first preset, nothing listed above it) and stepped forward one preset at a time through nine presets; the MPC's screen then named the same preset as the list. Previous, Plugin, Done and the sound ❔ not reported |
| 48 | ❔ not reported |
| 49 | ❔ not reported (the helper read the Browser's list from the MPC's screen when asked to by hand) |
| 22, 30 to 33 | ❌ reported the same day: in D minor and other scales, neighbouring pads played the same note or wrong ones. Cause: the MPC's Pad Perform was on Notes, C Major, and the keys were made from the MPC's pads, which follow it. The keys were then moved to a MIDI keyboard of the helper's (rows 50, 51) |
| 50 | 🟡 from the MPC, before the script that uses it was loaded: the MPC software connected to "Push 2 Keys" at once, the helper's port was connected to the Push's beside the MPC's, and the time file was written every two seconds. The notes ❔ not yet heard |
| 51 | ❔ not tried |
| 46, on an MPC Live III | ❌ then ✅ 2026-12-11: the list of plugins was upside down on the Push. The Live III's screen is turned the other way from the XL's, and the helper read it the XL's way. The helper now goes by the MPC's model; read again with the MPC's list still open, the picture was upright with the chosen row (OPx-4) in the middle. Also reported: the Push's picture sometimes did not follow the chosen row; not yet tried again since the fix |
| 46 to 48, the list of the Push's own | 🟡 2026-12-11, on the MPC Live III from the test console, before the script that uses it was loaded: the helper listed 39 instruments (42 on the MPC XL), the script's way of reading the list from inside the MPC software gave all 39 with none refused, and `mpc.project.Load` with the first preset file of Hype, then of Nacht (on a plugged-in drive), each put that plugin on the plugin track with no window on the MPC. From the Push itself ❔ not yet: the new script is installed on both MPCs but not loaded until their MPC software is next started |
| 46, 47, from the Push | 🟡 2026-12-11, MPC Live III, from the journal after the new script was loaded: Add Track, then Plugin made "Plugin 001" and showed the list of instruments; it was stepped through one row at a time (Fabric … Feel It, Homage) and Select on Homage went on to the presets, the first of them "Epic Upright", which is Homage's first preset file. No failure in the script's or the helper's log. What the page looked like and how it felt ❔ not yet reported; Close, Plugin, Done and row 48 ❔ not reported |
| 49, the list of the Push's own | 🟡 2026-12-11, before the script that uses it was loaded. On the Mac: the helper's listing and the script's page, with folders made for the tests. On the MPC Live III from the test console: `mpc.project.Load` with a factory sample added it to the project's samples and the MPC said "Loaded Trap-Kick-Kick"; with a factory kit (`Trap-Kit-Default.xtd`) it replaced the current plugin track's instrument with the kit. `push2-helper browse` on both MPCs listed their places. From the Push itself ❔ not yet |
| 52, 53 | 🟡 2026-12-11: checked on the Mac only (the script's lights against a stand-in MPC, the display as pictures). On the MPC Live III the running script was seen to be told of every pad release (56 presses, 56 releases), which the lights depend on. On the Push: 52 ✅ reported the same day on the MPC Live III (the pads played light up); 53 ❔ not reported |
| 54 | 🟡 2026-12-11, MPC Live III, before the script that does it was loaded: from the test console, while a drum sequence played, the same way of asking (four pads every 28 ms) saw 9 to 11 of the 12 hits in each loop after the first, taking 30% of the script's time; the MPC program's timer thread woke 428 times a second in place of 629. On the Mac: the script's lights against a stand-in MPC. On the Push ✅ reported the same day after the script was loaded: the drum pad lights work. How many hits show, and the MPC's screen meanwhile, ❔ not reported |
| 55 | 🟡 2026-12-12: on the Mac against a stand-in MPC. On the MPC Live III the count-in was read (`GetCountInEnable()` gave `true`); switching it has not been tried. On the Push ❔ not reported |
| 56, 57 | 🟡 2026-12-12: on the Mac only (the script against a stand-in MPC, the helper's tests). On the MPC Live III the journal was seen to answer `--since=@<the settings file's time>`, which the helper now asks. On the Push ❔ not reported |
| 58 | 🟡 2026-12-12, after the script was loaded on the MPC Live III (`push2: ready`, the Push found) and the MPC XL (`script file loaded`): no `push2: probe:` line and no `failed` line from either. With a `probe.lua` beside the script it was tried against a stand-in MPC only (the file was taken off both MPCs first); Convert on the Push ❔ not pressed |
| 59 | 🟡 2026-12-12, MPC Live III, from the test console on a new project: a factory snare loaded with a drum track current went "onto Pad A01", and after a press of pad 3 in bank B the next load went to B03. The journal of the same day has eight loads made from the Push's Browse page on a drum track. What was heard ❔ not reported |
| 60, 61 | 🟡 2026-12-12: each step tried on the MPC Live III from the test console with factory samples (load onto the pad hit last, press, undo, Stop twice; pictures of the MPC's screen showed its meters and playhead move and stop), and the whole of it on the Mac against a stand-in MPC. Nothing was listened to. From the Push ❔ not tried: the script that has Preview was not loaded yet |
| 62 | ❌ then 🟡 2026-12-12: reported from the Push that the arrows were not properly lit on Browse (they still showed where the clip window could go). Changed the same day; checked against a stand-in MPC only. On the Push ❔ not reported |
| 63 | 🟡 2026-12-13: on the Mac against a stand-in MPC. On the MPC Live III the mapping function took every pad and zone it was given; what a mapped note plays ❔ not tried (it needs a pad hit) |
| 64, 65 | 🟡 2026-12-13: each step by hand on the MPC Live III from the test console (see mpc-controller-scripts.md, "A pad's layers and zones"); the helper's reader run once there on another screen (it said the zones were not shown) and against three pictures of the Tune/Mix page taken that day; the whole sequence on the Mac against a stand-in MPC. From the Push ❔ not tried: the script that has it was not loaded yet |
| 66 | 🟡 2026-12-13: on the Mac only: the script against a stand-in MPC, the chord names by test, the page drawn in all 21 themes and looked at in four. On the Push ❔ not tried |
| 64, on the MPC Live III | 🟡 2026-12-13, from the journal after the script was loaded: four loads from the Push to zones 1 to 4 of pad A03 (Dirt Snare 02, 03, 06, 08), each logged as loaded 2 to 4 seconds after the press, the first with "changed the pad to multizone". Twice the helper's first look at the zones failed on layer 4 (a message of the MPC's lay over the lower rows, after a preview was taken back) and a later look succeeded. Preview was on meanwhile, on the same pad. What was seen and heard ❔ not reported; the pad zones layout was not entered |
| 67, 68 | 🟡 2026-12-13: on the Mac only (the script against a stand-in MPC; the pages drawn and looked at). On the Push ❔ not tried |
| 69 | 🟡 2026-12-13: on the Mac against a stand-in MPC only. (Its first form, a preview on pad H01 or H16, was ❌ reported clunky the same day: the MPC stayed on pad bank H, so a pad meant as A01 hit H01. It was taken out.) On the Push ❔ not tried |
| 69 (its first form, taken out), on the MPC Live III | 🟡 2026-12-13, from the test console on a new project's drum track: the pad bank took 0 to 7; in bank H a press at velocity 0.01 made the pad hit last read 113; a factory kick loaded then was in the project and gone again after Undo; a soft press in bank A made the pad hit last read 1. From the Push ❔ not tried |
| 70 | 🟡 2026-12-13: on the Mac against a stand-in MPC. On the Push ❔ not tried |
| 60, 61 | 🟡 2026-12-13: Preview rebuilt the same day on the MPC's own Browser (it borrowed a pad before, ❌ reported clunky, and taken back by a load to a zone). Its steps tried on the MPC Live III from the test console; on the Mac against a stand-in MPC; then the whole of it on the Live III driven by the Push's buttons from the console (see the next row). By hand on the Push ❔ not tried |
| 60, 61 (on the MPC Live III, from the Push's buttons) | 🟡 2026-12-13, with the Push's button presses sent to the script from the test console: Browse, into Factory tracks, a factory tom; Preview on: the MPC showed its Browser on User > Push 2 Preview (about 2.4 s to get there), and the helper saw the MPC read each of four samples as the list came to rest on it, a few hundred ms after. Close: the MPC showed its Clip Matrix again; the project had no samples and nothing in its undo history. Preview off, the Right arrow on a sample: played in 0.4 s. What was heard ❔ not reported (nobody listened) |
| 63, 64 | ❌ then 🟡 2026-12-13: reported from the MPC Live III that every zone was a row out (zone 1 played where zone 3 is, 2 where 4 is, and so on): zone 1 is the bottom left of a pad. Changed the same day to 1 bottom left, 2 bottom right, 3 top left, 4 top right, for Load to zone and the pad zones layout; checked against a stand-in MPC only. On the Push ❔ not reported |
| 65a | 🟡 2026-12-13: asked for the same day ("race conditions making it wonky"); on the Mac against a stand-in MPC, and the box drawn in every theme. On the Push ❔ not tried |
| 60, 65a | 🟡 2026-12-13: asked for the same day: the MPC's Browser is now got ready when Preview goes on (or Browse opens with it on), behind the please-wait box ("Getting Preview ready"), so that a preview has only the quick part left; the Push takes no presses meanwhile. On the Mac against a stand-in MPC. On the Push ❔ not tried |
| 60, 65a (on the MPC Live III, from the Push's buttons) | 🟡 2026-12-13, with the Push's presses sent from the test console: Preview on showed "Getting Preview ready" through five steps, gone after 2.2 s with the MPC's Browser on its folder; the samples then stepped to were each read by the MPC 0.3 to 0.4 s after the list came to rest, with no box. What was heard ❔ not reported |
