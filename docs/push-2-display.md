# Push 2 display on the MPC: is it feasible?

**It works.** A helper program on the MPC ([`controllers/push-2/helper/`](../controllers/push-2/helper/))
draws on the Push's display from what the Push 2 script reports. The installer puts it on
the MPC and starts it; what is not yet confirmed is in [Status](#status-2026-12-09). The
sections after that are the feasibility study as written before the first frame, with the
outcomes noted.

Where the facts come from:

- **MPC**: checked on the MPC XL (MPC OS 3.10.1.12) with the Push 2 connected, 2026-12-09.
- **Push 2**: Ableton's "MIDI and Display Interface Manual", revision 1.1
  (<https://github.com/Ableton/push-interface>), display section read in full.

## Status, 2026-12-09

| Part | Standing |
|---|---|
| Sending frames | ✅ From the MPC, through the kernel's usbfs (no libusb), about 13 ms a frame, with MIDI carrying on beside it. Test pattern confirmed on the Push: geometry and colour order are right |
| Backlight | ✅ The display is black until its backlight is switched on by MIDI (sysex `08`, brightness 0–255). The script does that at load and switches it off at unload |
| State from the script | ✅ Through the MPC software's log: the script prints `push2: @display <part> <json>` for each changed part (status, tracks, values), at most every 40 ms, and the helper follows `journalctl -u acvs`. A file would be cleaner, but a controller script can't write one (`mpc.filesystem` has only `Help` there) |
| The screen | ✅ Encoder modes along the top, each encoder's value in the middle (or the Q-Link's name and value), track names along the bottom. The first, plain version was seen on the Push |
| Themes | 🟡 Twenty-one looks ([pictures](images/push-2-themes/all.png)), chosen by the script's `theme` (the Setup button, or `settings.txt`). Drawn and checked as pictures; not yet looked at on the Push |
| Saving a theme | 🟡 The script can't write `settings.txt`, so on Setup it logs `push2: @display save theme=<id>` and the helper rewrites that one line of the file. Seen on the MPC XL (2026-12-09): after Setup was used, `settings.txt` held `theme = arc`. Whether the Push then comes back in that theme is not reported |
| A menu | 🟡 While the script offers a choice (Add Track's track types) the screen shows it instead: each choice over the upper button that takes it, the title and how to leave across the middle. The script names everything (`"page":"menu"`, `"menu":{"title":…,"hint":…,"items":[…]}`), so a new menu needs no change to the helper. Drawn and checked as pictures (`testdata/menu.json`); not yet looked at on the Push |
| A list | 🟡 A menu may carry a list, which is drawn in the middle with a margin each side (`testdata/presets.json`, `testdata/plugins.json`). The script gives the names (`"list":{"rows":[…],"at":2}`: the MPC's instruments, a plugin's presets, a folder's files; the chosen one marked). Drawn and checked as pictures; the plugin list was used on the Push (MPC Live III, 2026-12-11), how it looks there is not reported. Until 2026-12-11 a list could also be a picture of a part of the MPC's own screen: see [No picture of the MPC's screen](#no-picture-of-the-mpcs-screen) |
| The MPC's folders | 🟡 The helper lists a folder of the MPC's drives when the script's Browse page asks for it: see [The folders of the MPC's drives](#the-folders-of-the-mpcs-drives). Tested on the Mac with folders made for the tests, and `push2-helper browse` run on both MPCs (2026-12-11) |
| What is played | 🟡 The helper hears the Push's pads, as it does to play the keys, and names what is held under the tempo: notes for keys, the MPC's pad for a drum pad (`"bank"` in the state says which bank). See [What is played](#what-is-played). Drawn and checked as pictures; not yet looked at on the Push |
| The MPC's instruments | 🟡 The helper lists them from the MPC's disk for the script's plugin page: see [The list of instruments](#the-list-of-instruments). Seen on the MPC Live III and the MPC XL (2026-12-11): 39 and 42 instruments found in under 0.2 s, and the script read the list from inside the MPC software |
| The scale page | 🟡 While the script's scale page is open the screen shows it instead ([pictures](images/push-2-themes/all-scale.png)): the twelve roots by their buttons, the scale and its notes, the layout and row spacing, the neighbouring scales. The key is saved as the theme is (`save root=`, `scale=`, `layout=`, `rows=`). Drawn and checked as pictures; not yet looked at on the Push |
| Building | ✅ Go, cross-compiled on the Mac (`GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build`): one static file, nothing needed from the MPC |
| Installing | ✅ `install.sh` copies the built program (`push2-helper`) and `push2-helper.sh` beside the script, checks both copies byte for byte, and starts the helper as a service in place of any that is running; `--uninstall` stops and removes it. Run from macOS on the MPC XL (2026-12-10), also with an older helper still running from `/tmp`: that one was stopped first; `--uninstall` run there too. The script's library, `push2-helper.so`, is copied and checked the same way. `install.ps1` does the same and has not been run |
| Running | ✅ A transient systemd service, `push2-helper` (see [Running as a service](#running-as-a-service)). Seen on the MPC XL: active, drawing, about 8 MB of memory, its log in `journalctl -u push2-helper` |
| Starting at boot | ✅ The Push 2 script starts the helper through a library of its own, `push2-helper.so`. Seen on the MPC XL (2026-12-10): the display came up by itself after a power-on. See [Starting after a power-on](#starting-after-a-power-on) for this and for what does not work |
| MPC software crash | 🟡 The helper now also reads what systemd logs about the MPC software (`acvs.service: Main process exited`, `Stopped`, `Started InMusic MPC Application`) and shows nothing from then until the script reports again. Tested with those lines as text; no crash was provoked on the MPC |

**Safety.** Ableton's manual warns that sending the display interface anything but the
documented frame header and pixel data can leave the Push unusable. The helper has one
function that sends, and it sends exactly those.

### No picture of the MPC's screen

Until 2026-12-11 the helper could read the MPC's own screen (from the kernel's display
driver, read-only) and show a part of it on the Push: first the MPC's list of plugins,
then the Browser's list of files, because a script is given neither list. It was taken
out. The picture came out upside down on an MPC Live III, whose screen is built in the
other way round from the MPC XL's; it depended on where one MPC OS draws each list; and
the row shown did not always follow the one chosen. Both lists are now the Push's own,
made from what is on the MPC's disk (the next two sections), and the helper no longer
opens the display driver at all.

What was learnt, in case it is wanted again: the screen's plane shows a picture of
800 × 1280, four bytes a pixel (blue, green, red, unused), which is the upright
1280 × 800 screen turned a quarter turn clockwise on the MPC XL and anticlockwise on the
MPC Live III. Nothing in the picture or the driver says which; the model's name in
`/proc/device-tree/model` does. `/dev/fb0` is there but empty.

Since 2026-12-13 the helper opens the display driver again, for one thing only and
nothing that is shown: [a pad's zones](#a-pads-zones-read-off-the-mpcs-screen).

### A sample for the MPC's Browser to play

The script's Preview has the MPC's own Browser audition a sample (`audition.go`): the
MPC software holds the only sound device, and its Browser plays the chosen file from disk,
afresh each time its ▶ switch goes on.

- **The question** is in the script's state: `"audition":{"id":7,"path":"/media/Drive/Kick.wav"}`.
  The path `"-"` asks for a short silence, `""` only for a look at the MPC's screen.
- **What is done:** the file is copied into `/nvme/Push 2 Preview/` (the MPC Browser's
  User place) as `Push 2 Preview.<its ending>`, by way of a `.part` file and a rename,
  and any other `Push 2 Preview.*` sample there is removed. Only samples are copied,
  only from the places Browse lists, and only up to 64 MB. Nothing else on the drive is
  touched. Its access time is then set to 1981.
- **The answer** is `/tmp/push2-audition.lua`: `return { id = 7, ok = true, play = false,
  row = true, read = false }`. `play` and `row` are the Browser's ▶ and its first row,
  read off the MPC's screen (pale blue `(199, 205, 225)` for on or chosen, the screen's
  dark `(23, 23, 23)` for off; anything else leaves them out, as on another screen).
  `read` is whether the MPC has read the file since: the drive (exFAT, `relatime`)
  moves the access time on at the first read. The answer is written again when `read`
  becomes true, for up to three seconds.

### A pad's zones, read off the MPC's screen

The script's "Load to zone" makes each of a drum pad's first four layers answer to one
zone of the pad. On the MPC that is a row of four-cornered icons on Track Edit's
Tune/Mix page, a corner for each zone; a script can tap a corner, but nothing tells it
whether a corner is lit ([how that was found](mpc-controller-scripts.md#a-pads-layers-and-zones-mpc-live-iii-2026-12-13)).
So the helper reads them (`zones.go`):

- **The question** is in the script's state while it has that page up:
  `"zones":{"id":1234}`. Each new look has a new id.
- **The answer** is `/tmp/push2-zones.lua`, written in one step:
  `return { id = 1234, layers = { { true, false, false, false }, … } }`, four layers of
  four corners (top left, top right, bottom left, bottom right), or
  `return { id = 1234, failed = "…" }`.
- **What is read:** for each corner two points of the upright screen, 40 pixels up or
  down from the icon's middle and 40 and 20 across; both must be white (lit) or both
  the icon's grey (unlit). The icon's middle must be the dark of the screen behind it.
  Anything else, such as another page or a message over the lower rows, is answered
  with `failed`, never with a guess. The script has checked the page already, by the
  Q-Links' names.
- **Which way up** is decided by the MPC's model, as above; an MPC that is neither an
  MPC XL nor an MPC Live III is refused.
- Nothing is drawn or changed on the MPC's screen, and the picture is mapped only for
  the moment of each look.

`push2-helper zones` on the MPC prints the answer for the screen as it is.

The helper also writes `/tmp/push2-pad.lua` at every pad hit it hears: `return 13, 7`,
the Push's pad (0 to 63 from the bottom left) and how many hits there have been. The
script reads it to make "Load to zone" follow the zone hit last in the pad zones
layout, where the pads are the MPC's and the script hears nothing of them.

### The list of instruments

The MPC gives a script no list of its plugins either, but they are on its disk
(`plugins.go`):

- **Where.** Each plugin is a folder, `<maker> - MPC - <name>` (or `- Qubiq -`), in
  `/usr/share/Akai/Content/Synths` (with the MPC's software), `/synths/Synths` (the MPC's
  own drive) or `Synths` on a drive that is plugged in (`/media/*/Synths`). Its presets
  are files in `Presets/`, numbered in the MPC's order: `0000-Awakening.xpl`.
- **What a preset file says.** It is XML, and its first lines name the plugin:
  `<PLUGIN name="Hype" format="MPC" category="Synth" manufacturer="AIR Music Technology"
  … isInstrument="1" … numInputs="0" …/>`.
- **What is listed.** A plugin whose first preset file calls it an instrument and gives it
  no audio inputs (the effect AIR Pitch Shifter is called an instrument in its files, with
  two inputs). The parts of the drum synth (`DrumSynth:Kick`…) are left out: they belong
  to drum tracks, and the MPC's own list for a plugin track leaves them out too. A plugin
  found in two places is listed once.
- **How the script gets it.** The helper writes `/tmp/push2-plugins.lua`, Lua that returns
  `{ { name = "Hype", maker = "AIR Music Technology", path = "/synths/…/0000-Almighty.xpl" }, … }`
  by name, at its start and again every two minutes if the folders hold something else.
  The script reads that with `loadfile` (given nothing to call) when its plugin page
  opens, and of each entry takes only a name and a path that ends in `.xpl`.
- **How a plugin is chosen.** The script calls `mpc.project.Load(path)` with the chosen
  plugin's preset file, and the MPC puts that plugin on the current track
  ([what was seen](mpc-controller-scripts.md#working-the-mpcs-own-screen-mpc-xl-2026-12-10)).
- **Where the list opens.** At the current track's plugin (on a new track, the MPC's
  default). The MPC names no track's plugin, but it names the track's presets, and each
  entry's file is its plugin's first preset, named after it (`0000-Awakening.xpl`). So
  the script takes the plugin whose file is named like the track's preset 0
  (`GetPluginPresetNamePreview(0)`); if two are, or the MPC has no names yet, it opens at
  the plugin chosen last, and looks again for about two seconds until the list is moved.
- **The categories of the presets.** The MPC gives a script no categories, but most
  instruments name them in their preset files: `<number>-<category>-<name>.xpl`
  (`0199-Bass Hard-House Bass.xpl` in Hype, `0602-Bells-Chimestar.xpl` in Fabric). Seen on
  the MPC Live III, 2026-12-14: 34 of its 39 instruments have them; in the AIR instruments
  the presets of a category are next to each other (Hype has 33 runs of categories,
  Fabric 29), but some expansions come back to a category later (Ignition Keys has Pad at
  presets 55, 79 and 96). The script follows the MPC's order, so there a category can come
  round more than once, and "of" counts that run of it. The numbers have gaps (Fabric goes from `0183` to `0200`, OPx-4 has some too), so
  a preset's place in the MPC's list is counted from the files in order, not read from its
  number. Fabric Piano and Fabric Electric Piano have no categories. The helper adds to each
  entry `presets = 1529` and, for an instrument with two or more categories covering at
  least half its presets, `categories = { { name = "Bass Hard", at = 199, file =
  "0199-Bass Hard-House Bass.xpl", first = "House Bass" }, … }` (`name = ""` for presets
  without one). The script goes to a category's first preset with `SetPluginPresetIndex(at)`
  if the MPC names preset `at` as `first`, else (or if the MPC hasn't moved there 0.6 s
  later) by loading `file` from the plugin's folder.
- **It only reads.** The folders and files are listed and the first 4 KB of one preset
  file per plugin is read. Nothing there is written.

### The folders of the MPC's drives

A script can hand the MPC a file to load, but it can't list a folder. So the script's
Browse page asks the helper (`browse.go`):

- **The question** is in the script's state while the page is open:
  `"browse":{"id":1234,"path":"/media/Drive/Kits"}`. The path `""` asks for the places
  Browse starts from. Each new question has a new id.
- **The answer** is `/tmp/push2-browse.lua`, written in one step, as Lua, because
  `loadfile` is the one way a script can read a file:
  `return { id = 1234, path = "/media/Drive/Kits", name = "Kits", parent = "/media/Drive", entries = { { name = "Old", dir = true }, { name = "Kick.wav" }, … } }`.
  The script reads it about ten times a second until the id is its question's, for at
  most two seconds, and gives the file nothing to call.
- **The places** are `/nvme` ("Internal"), each folder in `/media` (the drives, by their
  own names), `/synths` ("Factory content") and `/usr/share/Akai/SME0/Factory Tracks`
  ("Factory tracks"); a place this MPC doesn't have is left out. Only these and what is
  inside them are ever listed. Asked for anything else (`/etc`, a path with `..` that
  leads out, a link on a drive that leads out), the helper answers with the list of
  places.
- **What is listed.** Folders first, then files, each by name. Only files the script can
  load are named (samples, plugin presets, tracks and programs: `browseKinds`); not
  projects. Dot files and `System Volume Information` are left out. At most 1000 entries,
  with `more = true` when there were more.
- **It only reads folders.** No file is opened and nothing is written to a drive. A
  folder is listed when it is asked for, not ahead of time, and apart from the drawing, so
  a slow drive can't hold the display up.
- **What the script does with it.** It takes names and nothing else: a file's path is
  always the listed folder's path and the file's name, and a file is handed to the MPC
  (`mpc.project.Load`) only if its name ends in one of the kinds the script knows,
  whatever the answer says. See "Browse" in `push2.lua`, and
  [what Load does](mpc-controller-scripts.md#loading-a-file-mpc-live-iii-2026-12-11).

### What is played

The helper hears the Push's pads itself, to play the keys
([The helper as a MIDI keyboard](#the-helper-as-a-midi-keyboard)). The same hearing tells
it which pads are down in any layout, and the display names them under the tempo, in
place of the line that says what the pads are:

- **Keys:** the note each held pad plays, from the table the script gives the keyboard
  (`"play"`), spelled as the scale is, lowest first: `C1 E1 G1`.
- **Drum pads:** the MPC's pad, `A05`: the bank from the script's state (`"bank"`, 0 for
  A) and the pad's number among the sixteen, from the bottom left.
- **Session, and the pad zones layout:** nothing.

The names are bright while the pads are held and stay, dimmer, for a second and a half
after the last one is let go (a chord let go a finger at a time stays whole). The pads'
lights for held keys are the script's work, not the helper's.

Notes that the MPC plays from a sequence or a clip are not named on the display: neither
the helper nor the script is told about them. The script does light a drum pad while a
sequence plays it, by asking the MPC how its own pads are lit
([how, and what it costs](mpc-controller-scripts.md#the-mpcs-pads-and-what-they-tell-a-script-mpc-live-iii-2026-12-11)).

## The helper

`controllers/push-2/helper/` is one Go program, built for the MPC as a single static file.

| Command | Does |
|---|---|
| `push2-helper run [-theme NAME] [-settings FILE]` | On the MPC: follows the script's state and draws it, until stopped, and is the keys' MIDI keyboard meanwhile (see [The helper as a MIDI keyboard](#the-helper-as-a-midi-keyboard)). `-theme` forces a look whatever the script says |
| `push2-helper render -png OUT -state FILE [-theme NAME] [-banner] [-glitch N]` | On any computer: draws a state file (`testdata/*.json`) into a picture |
| `push2-helper themes -out DIR -state FILE` | One picture per theme and `all.png` with all of them (`<theme>-scale.png` and `all-scale.png` for a state with the scale page open). `docs/images/push-2-themes/` is made with `testdata/volume.json` and `testdata/scale.json` |
| `push2-helper testpattern` | On the MPC: colour bars, to check the display itself |
| `push2-helper browse [-path FOLDER]` | On the MPC: prints a folder as the script's Browse page is given it, or without `-path` the places Browse starts from (see [The folders of the MPC's drives](#the-folders-of-the-mpcs-drives)) |
| `push2-helper plugins` | On the MPC: prints the list of instruments as the script is given it (see [The list of instruments](#the-list-of-instruments)), to check what is found |

```
controllers/push-2/helper/build.sh                               # build it for the MPC
controllers/push-2/helper/deploy.sh mpc-xl.local                 # build, copy, (re)start
controllers/push-2/helper/deploy.sh --theme neon mpc-xl.local    # the same, forcing a theme
```

`build.sh` writes the two built files the installers copy, each with a hash of the
sources it was built from (`.from`): `controllers/push-2/push2-helper`, the program
(needs Go), and `push2-helper.so`, the library the script loads to start it (needs Zig
as a C compiler for the MPC; without Zig the library is left as it is). **Both built
files are kept in the repository**, so installing needs neither Go nor Zig; rebuild and
commit them with any change to the helper's sources. `tests/run.sh` fails if either is
older than its sources. `deploy.sh` is the shortcut while working on the helper. Neither
touches the MPC software.

### Running as a service

`push2-helper.sh`, beside the script on the MPC, runs the helper:

| Command (on the MPC, in the Push 2's folder) | Does |
|---|---|
| `sh push2-helper.sh start` | Starts the helper unless it is running. This is what brings the display back after the MPC has been switched on |
| `sh push2-helper.sh restart [-theme NAME]` | Stops it and starts the copy beside the file. The installer runs this after copying |
| `sh push2-helper.sh stop` / `status` | Stops it (the display goes dark) / says whether it is running |

The helper is a **transient systemd service**: `systemd-run --unit=push2-helper`, restarted
if it fails, at a low priority. That keeps it apart from the MPC software (its own log,
`journalctl -u push2-helper`; it carries on through an MPC software restart) and writes
nothing to the MPC's system: the unit exists in memory only. The program runs from a copy
in `/run` (memory), not from the script's folder, so the drive that folder is on is never
kept busy and the file there can be replaced while the helper runs. Before starting, any
helper that was started some other way is stopped, so two never draw at once; the display
interface can only be claimed by one in any case.

Because the unit exists in memory only, it is gone after a power-off. Through an MPC
software restart it carries on.

### Starting after a power-on

After a power-on something has to run `sh push2-helper.sh start`. What can:

| Who | How | Seen |
|---|---|---|
| The Push 2 script, with its own library | A script can't run a program, but it can load a library: `package.loadlib(<its folder> .. "push2-helper.so", "push2_start")`, then call the function, at each plug-in of the Push. The library ([`starter.c`](../controllers/push-2/helper/starter/starter.c), 5 KB, C library only) runs `sh <its folder>/push2-helper.sh start` and nothing else: it never touches the Lua state, keeps nothing in memory, and starts the shell with `posix_spawn` in a session of its own, with none of the MPC software's open files or `LD_PRELOAD`. The journal says `push2: display: helper asked for, through push2-helper.so`, or why not. Deleting the file switches it off | ✅ after an MPC software restart on the MPC XL (2026-12-10), helper stopped first: `push2: display: helper asked for, through push2-helper.so`, and the helper was started and drew. The MPC software then ended cleanly at its next restart with the library loaded (`acvs.service: Deactivated successfully`, no core dump), and the helper carried on through that restart. **After a power-on** the display came up by itself (reported by the user); the journal of that boot: `helper asked for, through push2-helper.so`, `Started Push 2 display helper` in the same second, the display claimed two seconds later. Before that, a test program with 8 threads and 20 open files loaded it as Lua does (`dlopen`, `dlsym`, call): the helper started from a folder with a space in its name; the shell had only `PATH`, `HOME` and `LANG`, no file of the test program's, its own session, and left no zombie, also with `SIGCHLD` ignored. |
| You, on the MPC's screen | The MPC's own autorun: with developer mode on, the MPC software offers to run an `autorun.sh` in the root of a drive when the drive is added ("The drive … contains an autorun script. Do you want to run it now?", then `systemd-run --wait --unit autorun-sh --collect --setenv AZ0X_SCRIPT_SRCDIR=<drive> sh "<drive>/autorun.sh"`, read from `/usr/bin/MPC`) | ❌ after a power-on (2026-12-10): with such a file in the root of the internal drive (`/nvme`) and of a FAT32 USB stick that was in at power-on, the MPC asked nothing and its log has no line about either. A stick plugged in while the MPC runs was not tried. The file, run by hand with that command, did start the helper; it is not part of this project |
| You, on the MPC's screen | Menu > Developer has a shell: `sh "/nvme/MPC Documents/Devices/Push 2/push2-helper.sh" start` there would do it | ❔ not tried |
| A computer | `./install.sh --device push-2 --no-restart <mpc>` | ✅ |
| The MPC's system, unasked | Nothing. The root filesystem, `/etc` and root's home are read-only, systemd's writable unit folders are all in memory, no per-user systemd is started, there is no cron, and no unit, device rule or system script runs anything from a drive that persists (each was read, 2026-12-10) | ❌ |
| The Push 2 script, with Lua's own libraries | Not on MPC OS 3.10.1. A script has no `os` or `io`, and they are not in `package.loaded` either, though the MPC program contains both. The script still looks there first, so an MPC OS that offers `os.execute` or `io.popen` would need no library | ❌ seen after an MPC software restart: `package.loaded has: OrderedTable base debug json json-ordered math package string table` |


**Following the log.** The helper first reads the last 5000 lines of the journal to find
the current state, noting where they end (`journalctl --show-cursor`), then follows from
exactly there (`--after-cursor`). A `save` line read while following is acted on. One
from the past is acted on only if it is newer than `settings.txt`: before it follows,
the helper asks the journal for what came since the file was last written
(`--since=@<the file's time>`), and saves the requests it finds there. Those were made
while no helper was running, or just before one was stopped. An older request is left
alone, so starting the helper never replays an old choice over a file that the
installer or an edit by hand has changed since; with no file at all nothing is replayed.
(The journal is kept in memory, so this reaches back to the last power-on at most.)

**Saving.** The helper saves only what it knows: `theme`, `root`, `scale`, `layout`,
`rows` and `octave`, each with a value from a fixed list (a scale: any plain word, so that a scale
added to the script needs no change here). It writes them as `key = "value"`, replacing
that key's line and keeping every other line of the file. Requests are collected and
written together once two seconds have passed without a new one (the Swing encoder asks
for a save at every click), and when the helper is stopped.

**The settings page.** A menu with `"values"` (the script's Setup) is drawn as a page
of settings: each item's name over its upper button as in any menu, its value under
the name with a line in the accent colour over it, where the encoder is that changes
it, and the page's title and hint below. The script names everything; a new setting
needs nothing in the helper but, if it is to be saved, a line in `savable`
(`sources.go`).

**Please wait.** With `"wait":{"title":…,"text":…}` in the status (the script's Load to
zone, while it works the MPC's screen) the page is dimmed and a box in the theme's look
says what is being done, over whatever page is open.

**The keyboard page.** With `"page":"piano"` in the status (the script's Shift + Note)
the picture is a piano keyboard over the 64 semitones the Push's keys can play, the
played keys lit, and under it the chord, the notes and the pads' key (`render.go`,
`pianoPage`). The helper knows the notes itself: it hears the pads and has the table of
what each plays (`"play"`), as for the names under the tempo. A played key is in the
first of the theme's strong colours that is unlike both the white and the black keys;
in a theme of one colour it takes the other kind's shade. The keys of the chord's root
are in the next strong colour that is unlike those and the first; a theme without one
marks no root. The chord is named in
`chords.go`: the held notes without their octaves must be exactly one of its shapes,
tried from the lowest note first, so that the bass decides between two readings and an
inversion is written with a slash.

**The scale page.** The script's status says which page is open and all there is to
show: `"page":"scale"`, `"root"` (0 to 11), `"layout"`, `"rows"`, `"keyBase"` (the note
of the bottom-left pad) and `"scale":{"name","notes","prev","next"}`, so the helper has
no list of scales of its own. It spells the notes itself: sharps or flats by the key
(D major has F♯ and C♯; the D♭ button with a minor scale is C♯ minor). The flat and
sharp signs are drawn as shapes, because hardly any of the fonts has them. On the
usual page the top-right corner names the key ("D Dorian") in the keys layout.

**Themes.** A theme has two halves under one name: the display's (`theme.go`: colours,
fonts, and the style of the tabs, bars and track names) and the lights' (`THEMES` in
`push2.lua`: the RGB of the script's fixed palette entries). Where things are on the
screen is the same in every theme. To add one, add it in both, add its name to `themes=`
in `controllers/push-2/device.conf`, and re-sign the script; a test fails if the three
lists differ.

**Motifs.** What makes some themes what they are is in `motifs.go`, and a theme asks for
it by name: a backdrop (stars, the great circles of a star chart, halftone dots, a screen
full of figures), grain, a band along the bottom edge (chevrons, triangles, hazard
stripes), registration marks, boxes with a border and a hard shadow or cut out by hand,
type set hard left, a small marking over each value (`CH.01`, `UNIT-01`, `FIG.01`, a
Roman numeral), and ways to draw a value that take the place of the number and bar: a
meter with a needle, a graduated dial, a rule, a barcode, printed dots, a stack of
ridgelines. A theme's ground (everything behind the text) is drawn once and kept.

**The picture that moves.** In the refinement theme the numbers do not hold still: each
figure drifts a pixel or two, in its own time. The helper then draws a new picture every
90 ms, and never spends more than an eighth of the time drawing (on a slow machine the
pictures come less often). Still whole frames only.

**The glitch.** The terminal and darknet themes' pictures glitch for a moment (0.1 to 0.4 s) every 7
to 25 seconds: bands of it slip sideways, a line of noise, sometimes the whole picture a
line or two down (`glitch.go`); in darknet the colours come apart as well, red one way and
blue the other. The red room theme has a glitch of its own: for that moment the whole
picture is shown left to right, under a light that flickers. It is done to the finished picture, so the display is
still only ever sent whole frames. `push2-helper render -glitch N` draws one into a
picture.

**Fonts.** Thirteen open-licensed families (Chakra Petch in three weights) are built into the program
([`helper/fonts/`](../controllers/push-2/helper/fonts/README.md), SIL Open Font License,
licence texts beside them). The neon theme uses a second font for its figures, because
its display font strikes through the zero; neon dark is set in that second font's lighter
weights throughout.

**16-bit colour.** The display has 32 levels of red and blue, so a slow gradient would
show as bands. Background gradients are dithered to the display's own levels.

## Why the script can't do it

The display is not a MIDI device. The Push 2 has three USB interfaces:

| Interface | Class | Endpoints | Driver on the MPC |
|---|---|---|---|
| 0 | vendor-specific (`ff`) | bulk OUT `0x01`, bulk IN `0x81` | **none** |
| 1 | audio control | – | `snd-usb-audio` |
| 2 | MIDI streaming | bulk OUT `0x02`, bulk IN `0x82` | `snd-usb-audio` |

Interface 0 is the display. A device script can only send notes, CCs and sysex to the
MIDI ports named in its `.ini`; it has no file, socket or USB access (`io` and `os` are
absent).

## Drawing on the display: looks straightforward

- **Nothing on the MPC has claimed the display interface**, so a program can open it
  without unbinding a driver or disturbing MIDI.
- **`libusb-1.0` is on the MPC** (`/usr/lib/libusb-1.0.so.0`), the device node is there
  (`/dev/bus/usb/006/…`), and SSH logs in as root. Ableton's example uses libusb:
  open `2982:1967`, claim interface 0, bulk-write to endpoint `0x01`.
- **The picture format is published and simple:**

  | | |
  |---|---|
  | Size | 960 × 160 pixels, 16 bits each |
  | Pixel | 5 bits blue, 6 green, 5 red (blue in the top bits), low byte first |
  | Frame | a 16-byte header (`FF CC AA 88`, then twelve `00`) as its own transfer, then 160 lines |
  | Line | 2048 bytes: 1920 of pixels, 128 of filler |
  | Scrambling | each line XORed with the repeating bytes `E7 F3 E7 FF` |
  | Total | 327,680 bytes of lines per frame |
  | Timeout | the display goes black if no frame arrives for 2 seconds |

  So the helper must keep sending, at least once every 2 seconds. Ten frames a second is
  about 3 MB/s, well within USB 2.

Not yet tried: actually sending a frame from the MPC, and whether MIDI carries on
undisturbed while a program holds interface 0. There is no reason to expect trouble.

## Getting the MPC's state to the helper: the open question

The helper needs track names, parameter values and the current mode. Only the script can
read those, and it can only pass on what the MPC's script API exposes: track names,
volumes, tempo and transport are there, and so are Q-Link names and values (`TargetName`,
`ValueString`). A browser or a waveform is not.

| Way | Standing |
|---|---|
| **The journal.** The script prints lines; the helper follows `journalctl -u acvs`. | **Chosen, in use.** Works today: this is how the `push2:` lines are read now. One-way and crude: every update is a log line in a journal the MPC keeps in memory (8.5 MB at the time of checking), so fast-changing values would have to be thinned out. How many lines a second it tolerates is unmeasured. |
| **A MIDI port of the helper's own**, named on a second `output=` line in the script's `.ini`; the script sends its text there as sysex. | **Untried, plausible.** The MPC software does connect to MIDI ports that belong to another program (its own `DeviceControlServer` has four, listed as `JUCE Virtual MIDI …`). Unknown: whether a device script's `output=` line can bind a port that isn't on the controller, and what happens when the helper isn't running. |
| **A file** the script writes. | **Ruled out.** The MPC program has an `mpc.filesystem.Write`, but controller scripts aren't given it. |
| **Listening in** on what the MPC software sends to the Push. | **Ruled out.** Tried with `arecordmidi -p 129:13`: `Operation not permitted`. The MPC software's ports don't accept subscribers. |
| **The MPC's remote add-in** (port 6720), bypassing the script. | Possible, but it is lost on every reboot and is a separate project to depend on. |

## What else stands in the way

1. **Building the helper.** The MPC has no compiler, Python or Lua. The helper has to be
   built for `aarch64` Linux on another machine (C or Rust) and bring its own text
   drawing and a font. This Mac has no cross-compiler installed yet.
2. **Starting it and keeping it running.** The MPC's root filesystem is read-only, so a
   normal system service can't be installed; `/nvme` is writable and survives reboots.
   The helper would have to be started over SSH after each boot, or hooked in the way the
   remote add-in is, which doesn't survive a reboot today either. It also has to cope
   with the Push being unplugged and replugged.
3. **It is a different kind of install.** The scripts today are two text files the MPC
   itself chooses to load. A helper is a root program this project copies onto the MPC:
   more to trust, more to break on an MPC OS update, and more for the installer and the
   uninstall path to handle.

## The helper as a MIDI keyboard

The Push's pads send fixed notes, and the script can neither change them nor play notes
itself. It first made octaves, scales and layouts by choosing which of the MPC's 64
virtual pads each Push pad plays. That holds only in one setting of the MPC's Pad
Perform (Chromatic, Continuous, from C1); in any other the keys play wrong notes, and a
script can't read or change that setting
([`mpc-controller-scripts.md`](mpc-controller-scripts.md), "Pads").

So the helper plays the keys (`helper/keys.go`, `seq_linux.go`), since 2026-12-10:

- It is a client of the kernel's MIDI sequencer called "Push 2", with a readable port
  "Keys". The MPC software takes that as a MIDI input, "Push 2 Keys", by itself.
- A second, hidden port is connected to the Push's own port ("Live Port"), which the MPC
  software reads too: the sequencer gives a port's messages to every listener. Only
  notes are asked for.
- The script's state names the note of each pad while the keys are up
  (`"play":{"notes":[64 notes, -1 for none]}`), and keeps all 64 pads mapped to
  itself, so the MPC software plays nothing for them. For each pad the helper sends the
  note named, at the velocity the pad was hit with, and ends it as the note it began
  whatever changed meanwhile.
- Every two seconds, while it is listening to the Push, the helper writes the time to
  `/tmp/push2-keys.lua` (`return <milliseconds, low 32 bits>`). The script reads that with
  `loadfile` whenever it sets up the keys: a time less than six seconds old means the
  keyboard plays, anything else means the MPC's virtual pads do, as before. A pad press
  more than three seconds after the last look checks again, so keys don't stay silent if
  the helper stops.
- The helper as a whole runs at low priority. The one thread that passes notes on runs
  in the lowest real-time class instead (`SCHED_FIFO` 1), so a note doesn't wait behind
  ordinary work; it sleeps until a pad is touched.

Seen on the MPC XL (2026-12-10): the MPC software connected to "Push 2 Keys" at once, the
helper's port was connected to the Push's beside the MPC's, and the time file was
written. **Not yet heard:** the notes themselves, played from the Push. The state changes
travel through the log, so a change of scale reaches the helper a moment (tens of
milliseconds) after the script. The keyboard could play below C1 and above D♯7; that is
not done yet. Held keys are lit by the script and named on the display since 2026-12-11
([What is played](#what-is-played)).

## What to try first

Each step can end the idea early.

1. **One frame.** Cross-compile a short C program that claims interface 0 and sends a
   test pattern; run it from `/tmp` over SSH while the script is active. Proves display
   access and the frame format, and that MIDI keeps working alongside. Needs a
   cross-compiler on the Mac; no script change and no MPC restart.
2. **The state channel.** One probe build of the script, so one MPC restart, answers
   both remaining questions:
   - *Second output:* add an `output=` line that matches a port of a running
     `arecordmidi` (it creates one), send a sysex to it, and see whether it is recorded.
   - *Journal rate:* print a burst of lines and see whether any are dropped or the MPC's
     screen stutters.

If step 1 passes and either half of step 2 does, the rest is ordinary work: a text
renderer, the messages between script and helper, start-up, and installer support. A
realistic first screen is eight track names with the values of the current encoder
parameter, plus tempo and mode. Mirroring the MPC's own screen is not realistic.

## Recommendation

Worth pursuing, as its own phase after the Push 2 checklist is finished. Start with
step 1: it settles the part everything else depends on and needs no restart.
