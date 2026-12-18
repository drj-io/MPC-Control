# Ableton Push 2 on the MPC

Use an **Ableton Push 2** as a control surface for a standalone Akai MPC: launch clips,
run the transport, mix with the encoders and play drums or notes on the pads, in any key
and scale. Install it
with the installer in the project root (see the [main README](../../README.md#install)),
choosing **Ableton Push 2**.

> **Status:** first hardware pass on an MPC XL (MPC OS 3.10.1.12), 2026-12-09. What has
> and hasn't been checked is in [`docs/testing-push-2.md`](../../docs/testing-push-2.md).

## Before you start

- **Use the Push's power supply.** On USB power alone the Push limits its lights to a
  very low brightness.
- **The Push's display is drawn by a helper program** on the MPC. The installer copies
  it beside the script and starts it, and the script asks for it again each time it finds
  the Push, also after a power-on, so there is nothing to do by hand (how:
  [Known gaps](#known-gaps)). It also plays the keys and finds the MPC's instruments for
  the plugin list. Without it the display stays dark and the rest works.
  When you change a mode on the Push, the MPC's own screen shows a short message as
  well, for example "Push 2: encoders Pan".
- Needs the MPC's **clip workflow** (the Clip Matrix). If every pad turns red when you
  plug the Push in, your MPC doesn't have it enabled.

Plug the Push into the MPC's USB-A port: all pads flash white for a second, then show
the clip matrix.

## The pads

**Session** (the default) and **Note** choose what the 8×8 pads do. The active one is lit.

### Session: the clip launcher

The pads are a window onto the MPC's clip matrix: columns are tracks, rows are scenes,
top-left pad = top-left clip.

| Pad shows | Means |
|---|---|
| Dark | Empty slot |
| The clip's colour | A clip, stopped |
| Blinking between its colour and white | About to play (or, blinking fast, about to stop) |
| Pulsing between its colour and white | Playing |
| Red, blinking or pulsing | About to record / recording |
| Orange, blinking or pulsing | About to overdub / overdubbing |

White here is the **play colour**, which you can change, as you can the rest of the
colours: see [Themes and the play colour](#themes-and-the-play-colour). A clip that is
itself white (or has no colour) pulses between dim and bright white.

- **Press a pad** to launch that clip. Pressing an empty slot stops the track, as on
  the MPC.
- **Select + pad** selects the clip without launching it.
- The **scene buttons** (right of the pads) each launch a whole row. A playing scene's
  button is in the play colour.
- The **arrow keys** move the window by one track or scene; **Page ◀ ▶** and
  **Octave ▲ ▼** move it by up to a whole window (8). Each of these is lit only while
  there is somewhere to go in its direction: with no more than 8 tracks and 8 scenes
  they are all dark.

### Note: play the current track

Press **Note**. The layout follows the current track's type:

- **Drum tracks** (and clip programs): the bottom-left 4×4 pads are the MPC's 16 pads,
  in the same positions and colours. They play the current pad bank; change bank with
  **Octave ▲ ▼** or on the MPC. The other pads do nothing.
- **Everything else**: keys, in the root, scale and layout you choose on the
  [scale page](#keys-and-scales). The touch strip is pitch bend.

The keys reach the MPC as a MIDI keyboard of their own, **Push 2 Keys**, which you will
see among the MPC's MIDI inputs. The program that draws the Push's display also plays
it: it hears the pads and sends the MPC the note each one stands for. So the keys play
the current track as any keyboard does, and the MPC's own **Pad Perform** setting (which
changes what the MPC's pads play) makes no difference to them.

**What you play is shown.** A key you hold turns green, on every pad that has the same
note. Under the tempo, the display names what is held: the notes for keys (`C1 E1 G1`),
the MPC's pad for a drum pad (`A05`). The names stay for a moment after you let go.

**Shift + Note puts a keyboard on the display**, in place of the mixer: a piano
keyboard over the whole range the keys can play, with the keys you hold lit, and under
it the chord they make (`C add9`, `Dm7`, `C/E` for a C chord over an E) and the notes.
The chord's root is lit in a colour of its own, in every octave you play it in.
Shift + Note again brings the mixer back. The buttons round the display keep doing what
they did; only their names are not shown meanwhile.

![The keyboard page on the Push 2's display](../../docs/images/push-2-keyboard.png)

It shows what you play in the keys layout, in any scale and layout of the pads. It does
not show drum pads, or notes the MPC plays from a sequence. A chord is named when its
notes are one of about thirty chords, whatever their octaves; the lowest note decides
between two readings (C E G A is C6 over C, Am7 over A). Anything else shows the notes
alone.

**So are the drum pads a sequence plays.** In the drum layout, while the MPC plays, a pad
turns green for as long as the sequence sounds it. Most hits show, not all, and a pad's
first hit after Play can be missed: the MPC doesn't tell the Push what it plays, so the
Push keeps asking how the MPC's own pads are lit, a few pads at a time. Asking slows the
MPC's own screen a little while it plays (see [Known gaps](#known-gaps)); to leave it
out, put `playbackLights = off` in
[`settings.txt`](#themes-and-the-play-colour). Notes a sequence plays on a keys track
are not shown.

**Layout** steps through drum pads, pad zones and keys by hand. The choice lasts until
you change track.

**Pad zones** is for the MPC Live III and MPC XL, whose pads sense where they are hit.
The 8×8 becomes the MPC's 16 pads again, but each as a **block of 2×2**: one Push pad
for each of the pad's four zones, so a pad that plays a different sample from each zone
(see [Load to zone](#load-to-zone)) can be played from the Push. Each block is in its
pad's colour, every other block dim so that the blocks show. Octave ▲ ▼ change the pad
bank, as for drum pads. Which Push pad of a block plays which zone has not been checked
on an MPC yet (see [Known gaps](#known-gaps)).

### Keys and scales

Out of the box the keys are C major in the chromatic layout: one semitone per pad along
a row, each row a fourth above the one below, C1 in the bottom-left corner.

**The lights** show the scale: root notes in the **current track's colour**, the
scale's other notes white, notes outside the scale dark. (On a track that is white or
has no colour: roots white, the other scale notes dim.)

The **Colour** layout ("chromatic colour") plays the same notes as Chromatic, but each
note of the scale has a colour of its own, counted from the root. In C major: C green,
D blue, E purple (a blue violet), F pink, G red, A orange (a red orange), B yellow. Notes outside the scale are dark,
though they still play, and a pad you hold is white. A scale of more than seven notes
starts the colours again at its eighth note. **Colour dim** is the same in softer
colours: each one paler and darker.

**Scale** opens the scale page, and closes it again; it is bright while the page is
open. On the page the two rows of buttons by the display choose the key, and the display
labels them:

![The scale page on the Push 2's display, in each theme](../../docs/images/push-2-themes/all-scale.png)

| Buttons, from the left | Do |
|---|---|
| Upper row 1–6 | Root **C, G, D, A, E, B** |
| Lower row 1–6 | Root **F, B♭, E♭, A♭, D♭, G♭** |
| Upper 7 | Next **layout**: In key → Chromatic → Colour → Colour dim → Piano |
| Lower 7 | Next **row spacing**: Fourths → Thirds → Sequential |
| Upper 8 / Lower 8 | Previous / next **scale** |
| **Swing** encoder (it clicks) | Scrolls through the scales, one a click |

The chosen root's button is bright. Every change takes effect at once, and the MPC's
screen names it ("Push 2: D Dorian, in key"), so the page works without the display. The
pads keep playing while the page is open; the two rows go back to tracks and encoder
modes when you close it.

| Layout | The pads |
|---|---|
| **In key** | Only the scale's notes, so there are no wrong ones. Each row starts three scale steps above the one below (Thirds: two; Sequential: the rows follow on from each other) |
| **Chromatic** | Every semitone, the scale shown by the lights. Each row starts five semitones above the one below (Thirds: four; Sequential: eight, so the 64 pads are 64 semitones in order) |
| **Piano** | Rows in pairs: white keys below, black keys above them in their gaps, an octave to each pair. The root and scale only change the lights (notes outside the scale are dim, so the keyboard still shows) |

**The scales (24):** Major, Minor, Dorian, Phrygian, Lydian, Mixolydian, Locrian,
Harmonic Minor, Melodic Minor, Major Pentatonic, Minor Pentatonic, Blues, Whole Tone,
Diminished, Half-Whole Diminished, Phrygian Dominant, Lydian Dominant, Altered,
Hungarian Minor, Double Harmonic, Hirajoshi, In-Sen, Spanish 8-Tone, Chromatic.

**Octave ▲ ▼** move the pads by an octave. The bottom-left pad is always the root (C in
the Piano layout); each is lit only while there is somewhere to go.

**The key and the octave are remembered** in `settings.txt` (see
[Themes and the play colour](#themes-and-the-play-colour)), saved by the display helper
a couple of seconds after your last change. It is one setting for the whole Push, not
one per track or project: the MPC gives a script nowhere to keep those. If the helper
isn't running, see [what happens to a choice](#themes-and-the-play-colour) then.

Two limits, both from how a script has to play notes (through the MPC's own 64 pads):

- **The notes are C1 to D♯7.** A pad whose note would be outside that is dark and
  silent.
- **A pad doesn't light up while you hold it**, and the same note on other pads doesn't
  either: once a pad plays the track, the MPC no longer tells the script about it.

Don't press Octave or change the key while holding a pad, or that note can hang until
you play it again.

## The two rows of buttons by the display

**Lower row: one button per track in the window.**

| Mode | Chosen with | Pressing a track's button | Lights |
|---|---|---|---|
| Select (default) | – | Makes it the current track | Current track white, others their own colour, dim |
| Mute | **Mute** | Mutes / unmutes it | Muted tracks orange |
| Solo | **Solo** | Solos / unsolos it | Soloed tracks blue |
| Stop clips | **Stop Clip** | Stops its clips | Tracks with a playing or queued clip red |

Press Mute, Solo or Stop Clip again to go back to Select. While **Shift** is held, the
row is **record arm**: armed tracks are bright red.

**Shift + Stop Clip** stops every clip.

**Upper row: what the eight encoders control.** From the left: **Volume** (default),
**Pan**, **Send 1**, **Send 2**, **Send 3**, **Send 4**, **Q-Links**. The active one is
bright. The eighth button is unused.

While the [scale page](#keys-and-scales) is open (the **Scale** button), both rows
choose the key instead.

## Encoders

| Encoder | Controls |
|---|---|
| The eight above the display | The chosen parameter for the eight tracks in the window. In **Q-Links** mode, the MPC's Q-Links 1–8 (the current track's plugin or program parameters) |
| Master (far right) | Master volume |
| Tempo (far left, with clicks) | Tempo, 1 BPM a click |

Hold **Shift** for fine adjustment (tempo: 0.1 BPM a click). The encoders are endless,
so they always start from the parameter's current value: nothing jumps.

## Transport and other keys

| Key | Does | With Shift |
|---|---|---|
| **Play** | Play / stop. Green while playing | Play from the start |
| **Record** | Record. Blinks when primed, red while recording | Overdub (orange) |
| **Metronome** | Metronome on / off | The count-in before a recording, on / off. The MPC's screen says which; the key's light stays the metronome's |
| **Tap Tempo** | Tap the tempo | |
| **Quantize** | The MPC's quantise (TC) on / off | |
| **Double Loop** | Loop on / off for the current sequence | |
| **Automate** | Global automation: off → read (green) → write (red) | |
| **Undo** | Undo | Redo |
| **Setup** | The settings, on the display: see [Setup](#setup). Bright while the page is open | |
| **Scale** | Opens / closes the [scale page](#keys-and-scales) | |

## The MPC's screens, clips and buttons

| Key | Does | With Shift |
|---|---|---|
| **Browse** | [The MPC's files, as a list on the Push](#browsing-files): move through folders, load a sample, a kit or a preset. Browse again leaves | The MPC's own Browser, on the MPC's screen |
| **Mix** | Channel Mixer | Pad Mixer |
| **Clip** | Clip Matrix | Grid (the clip's notes) |
| **Device** | Track Edit (the track's instrument) | |
| **Master** | Home: the MPC's Main screen, and the Push back in **Session** with every page of its own closed (Browse or another menu, the scale page, the keyboard on the display) | |
| **Add Track** | Opens a choice of track type on the six left buttons above the display, named on the display: **Drum, Keygroup, Plugin, MIDI, Audio, CV**. One press makes that track. Add Track again leaves without making one. **Plugin** goes on to [the plugin and its preset](#choosing-a-plugin-and-a-preset) | |
| **Add Device** | On a plugin track: [choose its plugin, then the preset](#choosing-a-plugin-and-a-preset). On any other track: the MPC's **Sounds** button | On a plugin track: the presets straight away |
| **New** | A new clip in the selected slot, if it is empty | A new scene that captures what is playing |
| **Duplicate** | Copies the selected clip to the next empty slot below it | |
| **Delete** | *Session:* hold it and press a pad to delete that pad's clip; the key is red while held. *Note mode:* the MPC's **Erase** | |
| **Repeat** | The MPC's **Note Repeat**, for as long as it is held | |
| **User** | The MPC's **16 Level** | |
| **Swing** encoder | The MPC's swing, 1% a click. (On the [scale page](#keys-and-scales) it scrolls the scales) | |

A screen key is bright while the MPC shows its screen. The "selected" slot is the one
you last pressed, or chose with **Select** + pad or on the MPC. **Undo** takes back a
new, copied or deleted clip.

Repeat and User, and Delete in Note mode, are the MPC's own buttons: holding the
key holds the MPC's button. They have no Shift layer.

### Choosing a plugin and a preset

**Add Track → Plugin** makes a plugin track and goes straight on; **Add Device** does the
same for the plugin track you are on.

1. **The plugin.** The Push's display lists the MPC's instruments by name, in the look of
   your theme, the chosen one in the middle. It opens at the track's own plugin: on a new
   track, the MPC's default one, so Select straight away keeps it. Turn the **Swing** encoder, any of the eight
   encoders, or press the **Up / Down** arrows to move through the list; **Previous** and
   **Next** step through it too. **Select** puts the chosen plugin on the track, **Close**
   leaves the track's plugin as it is.
2. **The preset.** After Select the display lists the plugin's presets, the current one in
   the middle. The same encoders and arrows step through them, and so do **Previous** and
   **Next**; each one is loaded as you reach it, so you can play it at once. **Plugin**
   goes back to the list of plugins, **Done** leaves.
3. **Categories.** Most of the MPC's instruments sort their presets into categories (Hype:
   Bass Hard, Pad Warm, Lead Hard…; Fabric: Pianos, Plucks, Electric Pianos…). For those
   the right of the display names the preset's category and where in it you are
   ("Bass Hard, 3 of 102"). The **Left / Right** arrows, and **< Category** / **Category >**
   above the display, go to the first preset of the category before or after. Presets
   without a category (often the first, and an Init at the end) show as **Other**. The
   arrows follow the MPC's own order of presets, so in an expansion that comes back to a
   category later (Ignition Keys has three runs of Pad) you meet it more than once. A few
   instruments have no categories (Fabric Piano, Fabric Electric Piano): their presets are
   one list, as before.

Add Track or Add Device again, Scale, or one of the screen keys leaves at any point.

Nothing happens on the MPC's own screen while you choose: no window opens there, and you
can go on using it. The list is the instruments installed on your MPC, on its own drive
and on a drive that is plugged in, in alphabetical order. The program that draws the
Push's display finds them; without it (see [Troubleshooting](#troubleshooting)) the Push
goes straight to the presets.

### Browsing files

**Browse** lists the MPC's files on the Push's display, in the look of your theme, the
chosen name in the middle. A folder's name ends in `/`. The MPC's own screen stays as it
is. The list starts at the places there are: **Internal** (the MPC's own drive), each
drive plugged in, **Factory content** and **Factory tracks**. Next time, Browse opens in
the folder you were in.

| On the Push | Does |
|---|---|
| **Swing** encoder, the eight encoders, **Up / Down**, **Previous / Next** (upper buttons 2, 3) | Move through the list |
| Upper button 8 on a folder: **Open**. Also the **Right** arrow | Goes into the folder |
| The **Right** arrow on a sample | Plays it on the pad the margin names (see [Preview](#preview)) |
| Upper button 8 on a file: **Load**, or **Load to track** | Loads the file into the project (see below). The page stays open, so you can load several |
| **Preview** (upper button 5): off / on, bright while on | Plays each sample the list rests on, on a drum pad, before you keep it (see [Preview](#preview)) |
| **To zone 1** … **To zone 4** (upper button 6, on a sample), and the four left **lower buttons** | Puts the sample in one zone of the pad you hit last. The lower buttons choose the zone, the chosen one bright (see [Load to zone](#load-to-zone)) |
| **Folder up** (upper button 1), **Left** arrow | Back to the folder above, and from a place to the list of places |
| **Close** (upper button 7), **Browse** again | Leaves |

Each arrow key is lit while it has somewhere to go: **Up / Down** while there is a name
above or below, **Left** inside a folder, **Right** on a folder. (The lists of plugins
and presets light Up / Down the same way.)

What loading does depends on the file:

| File | What the MPC does with it |
|---|---|
| A sample (`.wav`, `.aif`, `.aiff`, `.mp3`, `.flac`, `.ogg`) | **On a drum track: puts it on the pad you hit last**, in place of what was there (the MPC's screen names the pad). On a plugin track: adds it to the project's samples only. Other kinds of track were not tried |
| A kit, track or program (`.xtd`, `.xty`, `.xtp`, `.xtk`, `.xtm`, `.xta`, `.xtc`, `.xpm`) | **Replaces the instrument of the current track** with it. The button says **Load to track** for these |
| A plugin preset (`.xpl`) | Puts that plugin, with the preset, on the current track, which must be a plugin track |

Only folders and these kinds of file are listed. **Projects are not**: loading one
replaces the project that is open, and that is left to the MPC's own Browser, which
asks first. For that, and for the MPC's search and filters, **Shift + Browse** shows the
MPC's own Browser on the MPC's screen.

#### Load to zone

On an MPC Live III or MPC XL a drum pad can play a different sample from each of its
four zones. **To zone** puts the chosen sample in one zone of **the pad you hit last**
and leaves the pad's other zones alone. It needs a drum track as the current track.

1. Hit the pad. Choose the zone with the four left **lower buttons** (Zone 1 to 4: bottom
   left, bottom right, top left, top right, as the MPC numbers them). In the pad zones layout the zone follows
   the Push pad you hit.
2. Stop on a sample and press upper button 6, which names the zone: **To zone 2**.
3. The MPC's screen flips to Track Edit for three or four seconds while the Push works
   it, then comes back and says what was done: how the pad's zones are laid out now
   ("Pad A02: 2 zones, side by side"), when that changed, then "Loaded Snare to Pad A02
   Zone 2".
4. The Push moves on to the next zone, so four presses fill Zones 1 to 4.

**Auto-zone.** After each load the pad's zones are laid out for the samples it has (in
its first four layers), on Track Edit's Tune/Mix page (the "MPCe" corners):

| Samples on the pad | Zones |
|---|---|
| 1 | It plays from all four zones |
| 2 | **Side by side**: the first on the left half (zones 1 and 3), the second on the right (2 and 4). Or **stacked**, chosen in Setup: the first on the bottom half (1 and 2), the second on the top (3 and 4) |
| 3 | Each on its own zone; zone 4 (or whichever has none) plays the first again |
| 4 | Each on its own zone |

"The first" is the lowest layer that has a sample; a layer with no sample plays from no
zone. With auto-zone **Off** in Setup each layer plays from its own zone only, whatever
the pad has (layer 1 from zone 1, layer 2 from zone 2 ...), so a pad with one sample then
plays it from zone 1 only.

How it works, and what follows from it:

- The MPC gives the Push no way to name a pad's layer, so the Push does what you would
  do by hand: it adds the sample to the project, opens Track Edit, taps the layers' zone
  corners, taps the layer's SAMPLE field and turns the data dial to the sample. It reads
  back what it can after each step and stops if something isn't as expected.
- **The Push waits while it works.** Its display shows a box, "Loading to zone 2", with
  the step it is on, and it takes no presses, encoder turns or pad hits until the load
  is done (the drum pads stop playing the MPC's pads for those seconds). Leave the MPC
  alone too: if a pad is hit on the MPC, the track changes, a window opens or the screen
  is moved, the load stops, says so, and takes the sample out of the project again if
  it had added it.
- The zone corners are read off the MPC's screen by the program that draws the Push's
  display. Without it the sample still goes into the layer, the zones are left as they
  are, and the message says so.
- Every step is in the MPC's undo history; Undo takes them back one at a time.
- Nothing is loaded while the MPC records or while a window is open on its screen.

#### Preview

With **Preview** on, a sample you stop on in the list is played, about a third of a
second after the list comes to rest, **by the MPC's own Browser**: the same audition you
get on the MPC, from disk, without loading anything. No pad is used, nothing goes into
the project or the undo history, and Load, To zone and the pads work as usual meanwhile.
It works on any kind of track.

**The Right arrow plays the chosen sample**, with Preview on or off. With Preview off it
is a way to hear only the samples you ask for.

How: the program that draws the Push's display keeps a folder on the MPC's internal
drive, **User > Push 2 Preview**, with one file in it. For each preview it copies the
sample into that file, and the Push switches the MPC Browser's **▶** off and on, which
makes the MPC play the chosen file again. What you see and what follows from it:

- While Preview is in use, **the MPC's screen shows its Browser on that folder**. It is
  walked there (Places, User, the folder) as soon as Preview goes on, or Browse opens
  with Preview on, which takes two or three seconds. Meanwhile the Push's display shows
  a box, "Getting Preview ready", and the Push waits, as for [Load to zone](#load-to-zone).
  After that a preview is quick and shows nothing. When you close Browse, the MPC's
  screen goes back to what it showed, and ▶ to how you had it.
- If you take the MPC's Browser somewhere else meanwhile, the next preview isn't heard
  from there; the Push notices and puts the Browser back on the folder, behind the box.
- The Push finds the folder as the newest one in User, so **the MPC's Browser has to be
  sorted by date (Modified, newest first)**, as it is out of the box. Sorted another
  way, the preview says so on the MPC's screen.
- Each preview copies the sample onto the internal drive (up to 64 MB a file).
- The MPC's Audition settings (its AUDITION button: level, Sync, Warp) apply.
- Preview goes back to off each time the Push is plugged in.

**The margin says where a load goes.** On a drum track the Browse page's right margin
names the pad: **Loads to / pad A03**, the pad you hit last. It follows the pads you
hit, on the Push or the MPC, within half a second. Load and To zone go to that pad.

If a window is open on the MPC, the Push loads nothing until it is closed. The list comes
from the program that draws the Push's display; without it, Browse shows the MPC's own
Browser instead.

**A dark key is an unused key.** Convert, Accent and Fixed Length have nothing behind
them (MPC OS 3.10.1 gives a script no way to switch fixed-length recording; Accent was
full velocity for a while and has been taken out for now). A key whose function
your MPC OS doesn't offer is dark too, and the MPC's log names it (`push2: buttons:`).

## Themes and the play colour

### Setup

**Setup** opens a page of settings on the display, and closes it again. Each setting has
its name over one of the encoders and its value under the name:

| Encoder, and the button under the name | Setting |
|---|---|
| 1: **Theme** | The look of the Push: turn through the 21 themes |
| 2: **Auto-zone** | How [Load to zone](#load-to-zone) lays out a pad's zones: **Side by side** (the default), **Stacked** or **Off** |

Turn the encoder over a setting to change it (about a fifth of a turn to a step), or
press the upper button under its name to step on (with Shift: back). **Close** (upper
button 8) or Setup again leaves. Settings are kept in `settings.txt`, as below.

A theme is a look for the whole Push: the display's colours, type and bar style, and the
colours of the lights. There are 21; the display names the theme for a moment when it
changes.

![The 21 themes on the Push 2's display](../../docs/images/push-2-themes/all.png)

| Theme | Display | Lights: play colour; record / mute / solo |
|---|---|---|
| **studio** (default) | Charcoal, white type, the chosen tab outlined, rounded bars in each track's colour | white; red / orange / blue |
| **arc** | Black, small capitals, values as thin knob arcs in track colours | white; cooler red / amber / blue |
| **vintage** | Near-black brown and cream, amber level meters, condensed capitals | amber; red / orange / teal |
| **neon** | Deep navy to purple, thin glowing cyan-to-magenta bars | cyan; pink / yellow / violet |
| **neondark** | Neon with the lights down: black, light capitals, hairline glowing bars and outlines | cyan; hot pink / yellow / violet |
| **terminal** | Green on black, block bars, scanlines, monospaced; the picture glitches for a moment every 7 to 25 seconds | green; red / amber / cyan |
| **darknet** | Black, white and one red: monospaced capitals, hairline levels with a red marker, a line in each track's colour that fades out from its middle; glitches as terminal does, with the colours coming apart | white; red / orange / blue |
| **redroom** | Red curtains over a chevron floor, cream serif capitals, levels as zigzag lines; now and then the picture runs backwards for a moment under a flickering light | warm white; red / orange / blue |
| **pulsar** | The plot of a pulsar's pulses: black, thin white capitals, each value a stack of white ridgelines that rise with it (for pan, the hills stand where the pan is) | white; red / orange / blue |
| **refinement** | A terminal where numbers are sorted by how they feel: pale blue on navy, figures all over the screen, levels as bordered boxes, and the values will not hold still | pale blue; red / amber / blue |
| **paper** | Light: off-white, ink, a vermilion accent, serif type | white; vermilion / orange / blue |
| **aurora** | Teal to indigo, pills, bars shading green to cyan to violet | mint; rose / gold / violet |
| **slowops** (shown as slow.ops) | After slowops.music: black lifting slightly towards the bottom, white small letters in a rounded face, tabs and bars shading cyan to blue | cyan; red / orange / blue |
| **brutalism** (Neo-Brutalism) | Light: flat off-white, heavy black capitals and oversized numbers, boxes with thick black borders and hard shadows, a lime tab, pink levels | lime; pink / orange / blue |
| **retrofuture** (Analog Retrofuturism) | The front panel of an old instrument: charcoal and cream, wide capitals, each value a meter with a needle and a red end, channel numbers, a little film grain | warm white; red / orange / teal |
| **afrofuture** (Afrofuturism) | A night sky in deep indigo with a ringed world on the horizon, values as gold orbits each with a small teal world, a band of gold, red and teal triangles along the bottom | teal; red / gold / violet |
| **swisspunk** (Swiss Punk) | Light: a grid and what breaks it. Small letters hard against the left of each column, big numbers, thick black rules, the chosen tab a red block out of line, a muted track's name struck through | white; red / orange / blue |
| **technoindustrial** (Japanese Techno-Industrial) | Machine labelling: near-black and grey, a warning-yellow tab, hazard stripes along the bottom, each level a barcode, unit numbers, registration marks, the current track held by corner brackets. No imitation lettering | yellow; red / orange / blue |
| **zine** (Underground Zine) | Light: photocopied paper with grain and halftone dots, typewriter type, boxes cut out by hand, levels as rows of printed dots, an orange tab | orange; red / yellow / blue |
| **renaissance** (Neo-Renaissance Surrealism) | A page from an old book of the heavens: near-black, parchment serif type, a great deal of room, each value on a graduated dial with a terracotta index, Roman numerals, faint great circles behind | warm white; terracotta / orange / blue |
| **artificer** (Artificer Punk) | A workshop drawing: heavy capitals, small annotations (`FIG.01`, the value as `0.71`), each level a rule with a brass pointer, orange registration marks | orange; red / yellow / blue |

In every theme mute, solo and record keep colours of their own, and a track's or clip's
own colour is never changed.

The **play colour** is what a pad pulses to while its clip plays, and the colour of a
playing scene's button. Each theme has one; you can set your own instead:

| `playColour` | A playing clip's pad |
|---|---|
| `theme` (default) | pulses between the clip's colour and the theme's play colour |
| `white`, `green` | pulses between the clip's colour and that colour |
| `"RRGGBB"` | the same with any colour, as six hex digits in quotes, e.g. `"FF8800"` |
| `clip` | pulses between the clip's own colour dim and bright |

Where a clip's colour is too close to the play colour to tell apart, its pad pulses from
the dim clip colour instead.

Both are kept in a small text file on the MPC, `settings.txt` in
`/nvme/MPC Documents/Devices/Push 2/`, together with the [key](#keys-and-scales):

```
theme = "neon"
playColour = "FF8800"
root = "D"
scale = "dorian"
layout = "inkey"
rows = "fourths"
octave = "1"
playbackLights = off
```

| Line | May be |
|---|---|
| `root` | `C`, `Db`, `D`, `Eb`, `E`, `F`, `Gb`, `G`, `Ab`, `A`, `Bb`, `B` (or, in quotes, `"C#"`, `"F#"`…) |
| `scale` | a scale's name in small letters without spaces: `major`, `minor`, `dorian`, `harmonicminor`, `minorpentatonic`, `halfwhole`, `phrygiandominant`, `spanish`… |
| `layout` | `inkey`, `chromatic`, `colour`, `colourdim`, `piano` |
| `rows` | `fourths`, `thirds`, `sequential` |
| `octave` | `-1`, `0` (the default), `1` or `2`: how many octaves the keys start above where they start by themselves. One that is too low or too high for the root is brought back in |
| `playbackLights` | `on` (the default) or `off`: whether a drum pad turns green while a sequence plays it |
| `autoZone` | `sides` (the default), `stacked` or `off`: how Load to zone lays out a pad's zones |

A line that is left out, or that the script can't make sense of, gives the default (the
script's log names what it didn't understand).

Three ways to change it:

- **On the Push:** the Setup page for the theme, the scale page for the key, Octave ▲ ▼
  for the octave. The display helper saves them to `settings.txt`. If the helper isn't running
  at that moment, the Push keeps the choice through an unplug and replug, and the helper
  saves it when it next starts. What is lost is a choice the helper never got to save
  before the MPC was switched off or its software restarted.
- **With the installer:** `./install.sh --theme neon --play-colour FF8800 mpc-xl.local`
  (Windows: `install.bat -Theme neon -PlayColour FF8800`). Either option can be given
  alone. Without them the installer leaves your settings alone, so reinstalling keeps
  your theme.
- **By hand:** edit the file.

A change made with the installer or by hand applies when you unplug and replug the Push;
the MPC doesn't need restarting.

## Troubleshooting

- **Nothing lights up.** Check the script is installed and the MPC software was
  restarted since: `ssh root@<mpc> 'journalctl -u acvs | grep "push2: "'` should show
  `script file loaded` and, with the Push connected, `ready`. No `script file loaded`
  means the MPC refused the script (wrong MPC OS version for the signature, or the files
  were changed in transit).
- **Lights are very dim.** Plug in the Push's power supply.
- **Colours look odd in Ableton Live afterwards.** The script replaces part of the
  Push's colour palette. Switch the Push off and on before using it with Live.
- **The keys play wrong notes: neighbouring pads the same, or a scale that isn't the one
  chosen.** The display helper isn't running, so its keyboard isn't there, and the keys
  are being played through the MPC's own pads instead. Those follow the MPC's **Pad
  Perform** setting (its NOTES button) and are right only with Pad Perform on
  **Chromatic**, Banks **Continuous**, starting from C1. Seen on the MPC XL (2026-12-10)
  with Pad Perform on Notes, C Major: the Push's D minor had repeated and wrong notes.
  Start the helper (run the installer again with `--no-restart`), then change the scale
  or press Session and Note. The journal says which way the keys are played:
  `push2: keys: played by the helper's keyboard` or `… through the MPC's pads`.
- **Browse shows the MPC's own Browser instead of a list on the Push.** The display
  helper isn't running or didn't answer within two seconds; the journal then has
  `push2: buttons: Browse: no answer from the display helper`. Run the installer again
  with `--no-restart` to start it. On the MPC,
  `"/nvme/MPC Documents/Devices/Push 2/push2-helper" browse` prints the places it would
  list, and with `-path <folder>` a folder.
- **Add Track → Plugin or Add Device shows presets, but no list of plugins.** The display
  helper isn't running, or hasn't listed the MPC's instruments yet: it leaves the list in
  `/tmp/push2-plugins.lua` on the MPC, and its log
  (`ssh root@<mpc> 'journalctl -u push2-helper | grep plugins'`) says how many it found.
  Run the installer again with `--no-restart` to start it.
- **The keys are silent.** Look for **Push 2 Keys** among the MPC's MIDI inputs
  (Preferences, MIDI / Sync): it must be allowed to play tracks, and the track must take
  its MIDI from all inputs or from that one.
- **Clip pads don't blink or pulse.** The Push times these animations itself; they ran
  on the MPC XL as it was set up for testing. If yours stay steady, please report it
  with your MPC's Sync settings.

## Known gaps

- **The display** is driven over a separate USB connection, not MIDI, which the MPC's
  script layer can't reach. A helper program on the MPC (`push2-helper`, source in
  [`helper/`](helper/)) draws on it from what the script reports. **It starts by
  itself**, also after a power-on: there is nothing to run by hand.
  - **How:** the installer copies the helper beside the script and starts it as a
    service. The MPC keeps no start-up setting through a power-off, so at each plug-in
    of the Push the script starts it again, through a small library of ours,
    `push2-helper.so` (source: [`helper/starter/starter.c`](helper/starter/starter.c)),
    whose one function runs `push2-helper.sh start`. That puts a few lines of our compiled
    code inside the MPC software; delete `push2-helper.so` from the Push 2's folder on
    the MPC to switch it off. Seen on the MPC XL (2026-12-10): the display came up by
    itself after a power-on, and the MPC software ends cleanly with the library loaded.
  - **If the display stays dark all the same:** run the installer again from a computer
    with `--no-restart` (Windows: `-NoRestart`). It does not touch the MPC software.

  Everything else on the Push works without the display. See
  [`docs/push-2-display.md`](../../docs/push-2-display.md#starting-after-a-power-on).
- **The lights' theme colours have not all been compared on a Push yet.**
- **A choice made on the Push while the display helper isn't running** (theme, key,
  octave) is kept until the helper saves it, but not through a power-off or a restart of
  the MPC software. New on 2026-12-12 and checked against a stand-in MPC only.
- **Shift + Metronome (the count-in) is new** (2026-12-12): the MPC's functions for it
  are there and the state was read on an MPC Live III, but nobody has pressed it yet.
  The MPC has no way to tell a script when the count-in changes, so no light shows it.
- **No chord pads.** A layout where each pad plays a triad was tried and taken out: it
  needs one Push pad to play three of the MPC's pads at once, and the MPC doesn't sound
  them together. (The MPC's own Pad Perform chords are still there on its pads.)
- **Nothing below C1 or above D♯7, and held pads don't light.** The keys are kept to
  the notes the MPC's 64 pads can play, so that they are the same notes when the helper's
  keyboard isn't there and the MPC's pads play them. The keyboard itself could go
  further.
- **The keys need the display helper.** A device script can't change a note or play one
  itself, so the helper does it, as the MIDI keyboard "Push 2 Keys". Without the helper
  the keys fall back on the MPC's pads and need the MPC's Pad Perform on Chromatic,
  Continuous (see Troubleshooting). Not yet tried on the keyboard: whether the MPC's Note
  Repeat (the Repeat key) repeats its notes as it does the pads'.
- **Drum layout uses 16 pads**, the current bank, not all four banks at once.
- **The MPC's screens, clips and buttons** (Browse, Mix, Clip, Device, Master, Add
  Track, New, Duplicate, Delete, Repeat, User, Add Device, the Swing encoder) are
  new and **only partly confirmed on an MPC**. Seen on the MPC XL (2026-12-10): Browse,
  Mix, Device and Master change the screen, and Add Track's choice makes tracks. The rest
  call functions that are there, but Akai's own scripts don't use them and nobody has
  pressed the keys yet. Nothing deletes more than one clip; there is no key for deleting
  a track or a scene.
- **Choosing a plugin is new, and was changed on 2026-12-11.** It used to show a picture
  of the MPC's own list, which came out upside down on an MPC Live III and did not always
  follow the chosen row. Now the list is the Push's own. Tried on the MPC Live III that
  day from a test console: the script read the list of 39 instruments, and loading a
  built-in instrument (Hype) and one from a plugged-in drive (Nacht) each put that plugin
  on the track with no window on the MPC. **Not yet done from the Push itself**, so what
  the page looks like on the Push and how it feels to use are unreported. Known limits:
  - Only instruments that have preset files on the MPC are listed. An instrument with
    none would be missing: choose that one on the MPC.
  - The list is in alphabetical order, not grouped by type or maker as the MPC's is.
  - It doesn't mark which plugin the track has now (the MPC doesn't tell a script). It
    opens at the plugin you chose last, or at the top.
  - A plugin you haven't activated is listed too; what the MPC does when it is selected
    has not been tried.
  - The track gets the plugin with its first preset file, which is not always the preset
    the MPC calls number one. The presets page follows whatever the MPC then reports.
- **Choosing a preset** was used once from the Push (MPC XL, 2026-12-10): presets were
  stepped through as the MPC's log and screen showed. Previous, Plugin and Done have not
  been reported.
- **Browsing files was rebuilt on 2026-12-11** as a list of the Push's own (it used to
  show a picture of the MPC's Browser). **Nobody has used the new page from the Push
  yet.** Tried on the MPC Live III that day, from a test console: loading a sample added
  it to the project's samples, and loading a kit (`.xtd`) replaced the current track's
  instrument, a plugin track becoming a drum track. Known limits:
  - Of the kinds of file listed, only `.wav`, `.xtd` and `.xpl` have been loaded. The
    others are the kinds the MPC's own Browser lists with them.
  - No projects, no sequences, no search and no filters: use the MPC's own Browser
    (Shift + Browse) for those.
  - A sample goes onto the pad hit last only on a drum track (seen on the MPC Live III,
    2026-12-12). On a plugin track it only joins the project's samples; keygroup, audio
    and MIDI tracks were not tried.
  - **Load to zone and the pad zones layout are new (2026-12-13) and have not been used
    from the Push yet.** Each step of Load to zone was tried by hand on an MPC Live III
    from a test console (adding the sample, finding the Tune/Mix and Velocity pages,
    tapping a zone corner, tapping a SAMPLE field and turning the dial, reading the
    layer's sample back), and the whole sequence only against a stand-in MPC. Not tried:
    the sequence at its real speed, the MPC XL (the same script; its screen is read the
    other way up, by its model's name), and a pad in another bank than the one showing.
    **Which zone is which**: zone 1 is the bottom left of a pad, 2 the bottom right, 3
    the top left, 4 the top right, for Load to zone and for the Push pads of a block
    alike. (Reported on the MPC Live III on 2026-12-13; the first build counted from the
    top left, and every zone was a row out.)
  - **The keyboard page (Shift + Note) is new (2026-12-13)**: drawn and checked as
    pictures in every theme, not yet looked at on the Push.
  - **Preview through the MPC's own Browser is new (2026-12-13).** Its steps were tried
    on an MPC Live III from a test console: walking the MPC's Browser to the folder,
    reading its ▶ and chosen row off the screen, and the MPC reading the file afresh
    each time ▶ goes on (seen by the file's access time; nobody listened). The whole of
    it was run there by the Push's own buttons from the console, not by hand on the
    Push, and on the MPC XL not at all. (It replaced two earlier ways the same day: a
    preview loaded onto the pad hit last and undone, and one on a pad of its own, H01
    or H16. Both borrowed a pad, and were clunky.)
  - A folder shows at most its first 1000 folders and files, and says when there are more.
  - If the MPC can't load a file it may open a window of its own to say so. Close it
    on the MPC.
- **What a sequence plays is shown only in the drum layout, and not every hit.** The MPC
  tells a script nothing about the notes it is playing. The only way found is to ask how
  brightly the MPC lights one of its own pads, one pad at a time, and the MPC's screen
  waits 2 to 3 ms for each answer. A drum hit is lit for only 35 to 100 ms. So the Push
  asks about four pads every 25 ms, mostly those that were lit lately. Measured on the
  MPC Live III with a six-pad pattern: about five hits in six showed, and the MPC's own
  timers (its screen's meters and animations) ran about a third slower while it played.
  Asking often enough to catch every hit slowed them to about a third. Only bank A's
  pads were tried. `playbackLights = off` in `settings.txt` leaves all of this out.
  - Notes played on a keys track are not shown: 64 pads are too many to ask about.
    Sending the track's notes to a MIDI port of the Push's was tried too: a drum or
    keygroup track can send its MIDI only to another track, not to a port (a plugin
    track was not looked at).
  - The display names only what you play on the Push, not what a sequence plays.
  - A drum pad you hit yourself is named on the display, and lights green only while
    the MPC plays.
- **Add Device chooses the track's instrument plugin only.** Nothing was found that puts
  an insert effect on a track.
- **Fixed Length, Convert and Accent do nothing.**
- Only one clip window is drawn on the MPC's screen at a time. With an APC mini mk2
  connected as well, each has its own window, and the screen shows the one moved last.
