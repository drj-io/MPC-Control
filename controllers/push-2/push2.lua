-----------------------------------------------------------------------------------------------
-- push2.lua: Ableton Push 2 as a control surface for the MPC (clip matrix, transport, mixer).
--
-- LEDs are driven by MPC state (property listeners), not by button presses: a press calls the
-- MPC, the MPC changes state, the listener repaints. The Push 2's display is a USB device of its
-- own that a script cannot reach: a helper program on the MPC draws it (see the Display section).
--
-- settings.txt beside this file (optional) chooses the theme and the colour of a playing clip:
--     theme = studio            studio, arc, vintage, neon, neondark, terminal, darknet, redroom, pulsar,
--                               refinement, paper, aurora, slowops, brutalism, retrofuture,
--                               afrofuture, swisspunk, technoindustrial, zine, renaissance or
--                               artificer
--     playColour = white        white, green, clip, theme or "RRGGBB"
--     root = D                  C, Db, D, Eb, E, F, Gb, G, Ab, A, Bb or B
--     scale = dorian            a scale's id (see SCALES)
--     layout = inkey            inkey, chromatic, colour, colourdim or piano
--     rows = fourths            fourths, thirds or sequential
--     octave = 1                -1 to 2: octaves above where the keys start by themselves
--     playbackLights = off      on (the default) or off: see "Pads a sequence plays"
--     autoZone = stacked        sides (the default), stacked or off: how Load to zone lays out a
--                               pad's zones (see actions.zoneWant)
--
-- Surface (MIDI layout from Ableton's Push 2 MIDI interface document; everything on channel 1):
--   pads 8x8            notes 36-99, note = 36 + col + row*8, row 0 = BOTTOM
--     Session mode      launch the clip in the window (Select held: select it only)
--     Note mode         drum layout (bottom-left 4x4 = the MPC's current pad bank) on a drum
--                       track, otherwise keys in the chosen root, scale and layout (played
--                       by the display helper's MIDI keyboard, "Push 2 Keys"; through the
--                       MPC's virtual pads without it); Layout steps through drum pads, pad
--                       zones (the 8x8 as the sixteen pads, each a block of 2x2, one Push
--                       pad for each of the pad's four zones) and keys.
--                       A key that is held is green on every pad with its note, and the
--                       display names what is held (the helper hears the pads). A drum
--                       pad is green while the playing sequence sounds it (most hits:
--                       see "Pads a sequence plays")
--   scene buttons       CC 43 (top) ... 36 (bottom)   launch that row
--   lower display row   CC 20-27    per track: select (default), or mute / solo / stop clips
--                                   after pressing Mute / Solo / Stop Clip. Shift = record arm
--   upper display row   CC 102-108  what the 8 encoders control: Volume, Pan, Send 1-4, Q-Links
--   encoders            CC 71-78    that parameter for the 8 tracks in the window (Shift = fine)
--   master encoder      CC 79       master volume
--   tempo encoder       CC 14       tempo, 1 BPM a click (Shift = 0.1)
--   arrows              CC 44-47    move the window by 1;  Page </> and Octave ^/v by 8
--                                   (Note mode: Octave = pad bank for drums, octave for keys)
--   Play 85 (Shift = from start), Record 86 (Shift = overdub), Metronome 9 (Shift = the
--   count-in before a recording, on / off), Tap Tempo 3,
--   Quantize 116, Double Loop 117 (= loop on/off), Automate 89, Undo 119 (Shift = redo),
--   Session 51 / Note 50 / Layout 31 (pad mode), Shift 49, Select 48
--   Shift + Note        the display shows a keyboard: the keys that are played, and their chord
--   Setup 30            the settings, on a page of the display: each of the first encoders, and
--                       the button under its name, changes one (so far the theme: the lights'
--                       colours and the display's look)
--   Scale 58            the scale page: while it is open the two display rows choose the root
--                       (upper C G D A E B, lower F Bb Eb Ab Db Gb), button 7 the layout (upper)
--                       and the row spacing (lower), button 8 the scale (upper = previous,
--                       lower = next), and the Swing encoder (CC 15) scrolls the scales
--   Mix 112 (Shift = pad mixer), Clip 113 (Shift = grid), Device 110, Master 28
--                       the MPC's screens: channel mixer, clip matrix, track edit, main.
--                       Master is also home on the Push: Session, and every page of the
--                       Push's own closed (a menu, the scale page, the keyboard)
--   Browse 111          the folders of the MPC's drives as a list on the display, which the
--                       helper reads for the script: the Swing encoder and the arrows move
--                       through it, the upper display row opens a folder and loads a file
--                       (see "Browse"); Preview there has the MPC's own Browser play each sample
--                       (see "Preview"), the Right arrow plays the chosen one, the margin names
--                       the pad a load goes to, and Load to zone puts a sample in one zone of the pad hit last
--                       (the lower display row chooses the zone). Shift = the MPC's own
--                       Browser, on the MPC's screen
--   Add Track 53        opens a choice of track type on the upper display row (Drum, Keygroup,
--                       Plugin, MIDI, Audio, CV): one press makes that track. After Plugin: a
--                       list of the MPC's instruments, at the new track's (default) plugin,
--                       then the plugin's presets (see "Choosing a plugin")
--   Add Device 52       on a plugin track: the list of instruments, then the presets, by category
--                       with Left / Right (Shift = the presets straight away). On any other
--                       track: the MPC's Sounds button
--   New 87              a clip in the selected empty slot (Shift = a new scene that captures what
--                       is playing)
--   Duplicate 88        the selected clip, copied to the next empty slot below it
--   Delete 118          Session: while it is held, a pad deletes its clip. Note mode: the MPC's
--                       Erase button
--   Fixed Length 90     fixed-length recording on / off
--   Repeat 56, User 59  the MPC's own Note Repeat and 16 Level buttons
--   Swing encoder 15    the MPC's swing (outside the scale page)
--   A key is lit when it does something. Convert 35 and Accent 57 have nothing behind them,
--   and a key above whose function this MPC doesn't offer has nothing either: taken by the
--   script, light off (see "MPC keys").
-----------------------------------------------------------------------------------------------

local deviceName = "push2";   -- must match the file name; the MPC exposes the table push2
local port = 0;               -- order of output= lines in push2.ini

local cols, rows = 8, 8;
local PAD_BASE = 36;          -- pads are notes 36-99
local PADS = cols * rows;

-- Notes the Push sends that are not pads: encoder touches (0-10) and the touch strip (12).
-- They are routed to the script and ignored, so that they don't play the current track.
local TOUCH_NOTES = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12 };

local CC = {
  tapTempo = 3, metronome = 9, tempo = 14, swing = 15,
  lower = 20,            -- 20-27, under the display, left to right
  master = 28, stopClip = 29, setup = 30, layout = 31, convert = 35,
  scene = 36,            -- 36-43, beside the pads; 43 is the TOP one
  left = 44, right = 45, up = 46, down = 47, select = 48, shift = 49, note = 50, session = 51,
  addDevice = 52, addTrack = 53, octaveDown = 54, octaveUp = 55, repeatKey = 56, accent = 57,
  scale = 58, user = 59, mute = 60, solo = 61, pageLeft = 62, pageRight = 63,
  encoder = 71,          -- 71-78, above the display
  masterEncoder = 79,
  play = 85, record = 86, new = 87, duplicate = 88, automate = 89, fixedLength = 90,
  upper = 102,           -- 102-109, above the display buttons row
  device = 110, browse = 111, mix = 112, clip = 113,
  quantize = 116, doubleLoop = 117, delete = 118, undo = 119,
};

-- Clip states (order confirmed by the stock MPK script).
local S = { NoSlot = 0, Empty = 1, Ready = 2, WillPlay = 3, Playing = 4, WillStopPlaying = 5,
            WillRecord = 6, Recording = 7, WillStopRecording = 8,
            WillOverdub = 9, Overdubbing = 10, WillStopOverdubbing = 11 };

-- LED animation = the MIDI channel of the message (Ableton's table). An animated LED is sent
-- twice: the colour it starts from on channel 0, then the colour it goes to on the animation's
-- channel. The Push times animations from MIDI clock if it gets one.
local A = { none = 0, pulse4th = 9, blink16th = 12, blink8th = 13 };

-----------------------------------------------------------------------------------------------
-- Colours. The Push 2 shows colours by palette index, and the palette can be redefined, so the
-- script writes its own entries (indices 45-117) and uses only those: the 27 MPC track/clip
-- colours at full and low brightness, a few fixed colours, and seven soft colours for the keys
-- (NOTE_COLOURS). Each entry also has a "white"
-- value, which is what a single-colour button shows for that index.
--
-- The fixed colours are named for what they mean, and a theme says what each looks like:
--   white   the current track, the chosen mode      grey    a button that works but isn't active
--   green   playing (transport), automation read    red     record, record arm, stop clips
--   orange  mute, overdub                           blue    solo
--   play    a playing or queued clip: the pad pulses or blinks between the clip's own colour
--           and this one (see clipLed)
-----------------------------------------------------------------------------------------------

local C = { off = 52, grey = 53, white = 54, green = 55, greenDim = 56, red = 57, redDim = 58,
            orange = 59, orangeDim = 60, blue = 61, blueDim = 62, play = 63 };
-- A single-colour button shows only the white value: FULL for lit, IDLE for a button that works
-- but isn't active (38%: lower than that is hard to see on the Push's white buttons).
local FULL, IDLE = 0xFF, 0x60;

-- The themes, in the order the Setup button steps through them; the first is the default. Each
-- is also a look of the display, under the same id: the list is repeated in helper/theme.go and
-- in device.conf (themes=), and helper/themes_test.go checks that the three agree.
local THEMES = {
  { id = "studio",   label = "Studio",   play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x161616,
    green = 0x00FF00, red = 0xFF0000, orange = 0xFF5000, blue = 0x0030FF },
  { id = "arc",      label = "Arc",      play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x10141A,
    green = 0x30FFA0, red = 0xFF2848, orange = 0xFF9020, blue = 0x2878FF },
  { id = "vintage",  label = "Vintage",  play = 0xFF8C00, white = 0xFFC070, grey = 0x1A1206,
    green = 0xA0FF00, red = 0xFF1400, orange = 0xFF4800, blue = 0x00A8B8 },
  { id = "neon",     label = "Neon",     play = 0x00E5FF, white = 0xE8D0FF, grey = 0x120822,
    green = 0x00FFC0, red = 0xFF0060, orange = 0xFFC800, blue = 0x8000FF },
  { id = "neondark", label = "Neon Dark", play = 0x00E5FF, white = 0xD8B8FF, grey = 0x0A0416,
    green = 0x00FFB0, red = 0xFF0050, orange = 0xFFD000, blue = 0x7000FF },
  { id = "terminal", label = "Terminal", play = 0x00FF40, white = 0x90FF90, grey = 0x041804,
    green = 0x00FF00, red = 0xFF2000, orange = 0xFFA000, blue = 0x00C0FF },
  { id = "darknet",  label = "Darknet",  play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x121212,
    green = 0x20FF40, red = 0xFF0008, orange = 0xFF6A00, blue = 0x1040FF },
  { id = "redroom",  label = "Red Room", play = 0xFFE0B0, white = 0xFFE8C8, grey = 0x160A04,
    green = 0x40FF60, red = 0xFF0010, orange = 0xFF8000, blue = 0x3060FF },
  { id = "pulsar",   label = "Pulsar",   play = 0xFFFFFF, white = 0xE0E0E0, grey = 0x0E0E0E,
    green = 0x30FF50, red = 0xFF0020, orange = 0xFF7800, blue = 0x2848FF },
  { id = "refinement", label = "Refinement", play = 0x80E0FF, white = 0xC8F0FF, grey = 0x04101A,
    green = 0x30FFA0, red = 0xFF3030, orange = 0xFFA020, blue = 0x3070FF },
  { id = "paper",    label = "Paper",    play = 0xFFFFFF, white = 0xFFF0D8, grey = 0x181410,
    green = 0x00E040, red = 0xFF2810, orange = 0xFF7000, blue = 0x1040FF },
  { id = "aurora",   label = "Aurora",   play = 0x40FFB0, white = 0xD8FFF0, grey = 0x04161A,
    green = 0x00FF80, red = 0xFF2060, orange = 0xFFB020, blue = 0x8040FF },
  { id = "slowops",  label = "slow.ops", play = 0x00D5E8, white = 0xF0FAFF, grey = 0x101416,
    green = 0x00FF90, red = 0xFF2040, orange = 0xFF9A00, blue = 0x2080FF },
  { id = "brutalism", label = "Neo-Brutalism", play = 0xC8FF30, white = 0xFFFFFF, grey = 0x141414,
    green = 0x60FF00, red = 0xFF0060, orange = 0xFF8000, blue = 0x3050FF },
  { id = "retrofuture", label = "Analog Retrofuturism", play = 0xFFD9A0, white = 0xFFE2B8, grey = 0x161008,
    green = 0x70FF30, red = 0xFF2800, orange = 0xFF7A00, blue = 0x20A0C0 },
  { id = "afrofuture", label = "Afrofuturism", play = 0x00D8C0, white = 0xFFE8C0, grey = 0x0C0818,
    green = 0x00FF70, red = 0xFF3018, orange = 0xFFB000, blue = 0x7030FF },
  { id = "swisspunk", label = "Swiss Punk", play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x181818,
    green = 0x30FF30, red = 0xFF0A0A, orange = 0xFF6000, blue = 0x2050FF },
  { id = "technoindustrial", label = "Japanese Techno-Industrial", play = 0xFFD800, white = 0xE8E8E8, grey = 0x121212,
    green = 0x40FF40, red = 0xFF1818, orange = 0xFF5000, blue = 0x3070FF },
  { id = "zine",     label = "Underground Zine", play = 0xFF6A20, white = 0xFFF0D8, grey = 0x161410,
    green = 0x30FF20, red = 0xFF0018, orange = 0xFFD000, blue = 0x2060FF },
  { id = "renaissance", label = "Neo-Renaissance Surrealism", play = 0xFFE0B0, white = 0xFFE6C4, grey = 0x14100A,
    green = 0x60E040, red = 0xE02810, orange = 0xFF9000, blue = 0x4060E0 },
  { id = "artificer", label = "Artificer Punk", play = 0xFF5A18, white = 0xFFF0DC, grey = 0x151512,
    green = 0x50FF30, red = 0xFF0A0A, orange = 0xFFC000, blue = 0x3080FF },
};
local themeIndex = {};                   -- id -> place in THEMES
for i, t in ipairs(THEMES) do themeIndex[t.id] = i; end
local theme = THEMES[1];

-- The play colour: "theme" (the theme's own), "clip" (no colour of its own: the pad pulses
-- between the clip's colour dim and bright), or an RGB value. playRGB is what that comes to.
local playSetting = "theme";
local playRGB = theme.play;
-- Colours the Push has before the script's palette is written (its power-on palette), for the
-- start-up flash: white, and red for "no clip matrix".
local DEFAULT_WHITE, DEFAULT_RED = 122, 127;

-- The MPC's 27 track/clip colours (the set in Akai's own mpkMiniMkIV.lua).
local MPC_COLOURS = {
  0xFFFFFF, 0x00FF00, 0xFF0000, 0xFF6D17, 0xFF4400, 0xFF8800, 0xECEC24, 0xFFD500, 0xE6FF00,
  0xA2FF00, 0x55FF00, 0x11FF00, 0x00FF33, 0x00FF80, 0x00FFC4, 0x00F7FF, 0x00AAFF, 0x0066FF,
  0xA2A9AD, 0x0022FF, 0x5200FF, 0x6F00FF, 0xB200FF, 0xFF00FF, 0xFF00BB, 0xFF0077, 0x29B574 };
local COLOUR_BASE = 64;                  -- full brightness: 64-90
local DIM_OFFSET = #MPC_COLOURS;         -- low brightness: 91-117
local colourIndex = {};                  -- RGB -> palette index (full brightness)
for i, rgb in ipairs(MPC_COLOURS) do colourIndex[rgb] = COLOUR_BASE + i - 1; end

local function components(rgb) return (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF; end
local function dimmed(rgb)
  local r, g, b = components(rgb);
  return ((r // 6) << 16) | ((g // 6) << 8) | (b // 6);
end
-- How far apart two colours look: squared component differences weighted 2:4:3 for R:G:B.
local function colourDistance(a, b)
  local ar, ag, ab = components(a);
  local br, bg, bb = components(b);
  return 2 * (ar - br) ^ 2 + 4 * (ag - bg) ^ 2 + 3 * (ab - bb) ^ 2;
end

-- The fixed palette entries for the theme and play colour in use: index, RGB, white.
-- The colours of the chromatic colour layouts (see "Keys and scales"): one for each note of a
-- scale, from the root: green, blue, purple, pink, red, orange, yellow. "colour" shows them as
-- they are: they are MPC colours, so they have entries already. "colourdim" shows softer copies:
-- paler and darker, in entries of their own, below the script's others (the Push's own palette
-- there is not used).
local NOTE_COLOURS = { rgb = { 0x00FF00, 0x0022FF, 0x5200FF, 0xFF00BB, 0xFF0000, 0xFF4400, 0xFFD500 },
                       soft = { 45, 46, 47, 48, 49, 50, 51 },
                       PALE = 0.25,        -- how far each colour is taken towards white
                       LEVEL = 0.4 };      -- then how bright it is
function NOTE_COLOURS.softened(rgb)
  local out = 0;
  for shift = 16, 0, -8 do
    local c = (rgb >> shift) & 0xFF;
    c = math.floor((c * (1 - NOTE_COLOURS.PALE) + 255 * NOTE_COLOURS.PALE) * NOTE_COLOURS.LEVEL + 0.5);
    out = out | (c << shift);
  end
  return out;
end

local function fixedPalette()
  local t = theme;
  return {
    { C.off, 0x000000, 0 },        { C.grey, t.grey, IDLE },             { C.white, t.white, FULL },
    { C.green, t.green, FULL },    { C.greenDim, dimmed(t.green), IDLE },
    { C.red, t.red, FULL },        { C.redDim, dimmed(t.red), IDLE },
    { C.orange, t.orange, FULL },  { C.orangeDim, dimmed(t.orange), IDLE },
    { C.blue, t.blue, FULL },      { C.blueDim, dimmed(t.blue), IDLE },
    { C.play, playRGB, FULL },
  };
end

-- A pad that pulses between two colours that look alike seems not to pulse at all. These say
-- which colours are that close to the play colour: the MPC colours by palette index, and the
-- theme's white (what a clip without a colour shows).
local NEAR = 16000;
local nearPlay, whiteNearPlay = {}, true;
local function resolveColours()
  playRGB = type(playSetting) == "number" and playSetting or theme.play;
  nearPlay = {};
  for i, rgb in ipairs(MPC_COLOURS) do
    nearPlay[COLOUR_BASE + i - 1] = colourDistance(rgb, playRGB) < NEAR;
  end
  whiteNearPlay = colourDistance(theme.white, playRGB) < NEAR;
end
resolveColours();

-- The palette index for an MPC colour (ARGB or RGB); nil for no colour (0). A colour outside
-- the MPC's set gets the nearest of the 27 in hue: it is first scaled so that its brightest
-- component is FF, then compared by squared component differences weighted 2:4:3 for R:G:B.
local nearestCache = {};
local unknownColoursLogged = {};
local log;   -- defined below
local function paletteIndex(argb, dim)
  local rgb = (argb or 0) & 0xFFFFFF;
  if rgb == 0 then return nil; end
  local index = colourIndex[rgb] or nearestCache[rgb];
  if not index then
    local r, g, b = components(rgb);
    local top = math.max(r, g, b);
    r, g, b = r * 255 // top, g * 255 // top, b * 255 // top;
    local bestDistance;
    for i, candidate in ipairs(MPC_COLOURS) do
      local cr, cg, cb = components(candidate);
      local d = 2 * (r - cr) ^ 2 + 4 * (g - cg) ^ 2 + 3 * (b - cb) ^ 2;
      if bestDistance == nil or d < bestDistance then index, bestDistance = COLOUR_BASE + i - 1, d; end
    end
    nearestCache[rgb] = index;
    if not unknownColoursLogged[rgb] then
      unknownColoursLogged[rgb] = true;
      log(string.format("colour %06X not in the MPC colour table: using %06X", rgb, MPC_COLOURS[index - COLOUR_BASE + 1]));
    end
  end
  return dim and index + DIM_OFFSET or index;
end

-- Push 2 sysex (inner bytes, no F0/F7): Ableton's header, then the command.
local SYSEX_HEADER = string.char(0x00, 0x21, 0x1D, 0x01, 0x01);
-- Set palette entry: 03 <index> then red, green, blue, white, each as 7 low bits + 1 high bit.
local function paletteSysex(index, rgb, white)
  local r, g, b = components(rgb);
  return SYSEX_HEADER .. string.char(0x03, index, r & 0x7F, r >> 7, g & 0x7F, g >> 7,
                                     b & 0x7F, b >> 7, white & 0x7F, white >> 7);
end
local REAPPLY_PALETTE = SYSEX_HEADER .. string.char(0x05);   -- makes lit LEDs take new entries

-----------------------------------------------------------------------------------------------
-- State
-----------------------------------------------------------------------------------------------

local shiftHeld, selectHeld = false, false;
local loaded = false;         -- from a completed OnLoad set-up until teardown
-- The keys with an MPC action (see "MPC keys"): held = Delete is down. And the drum pads a
-- sequence is sounding (see "Pads a sequence plays"): sounding[i] for pad i (0..15), looked
-- for while showPlayback is set.
local actions = { held = false, sounding = {}, showPlayback = true };

-- Pad mode: "clip" (Session button), or one of the Note-mode layouts: "drum", "zones" and
-- "keys". In Note mode the layout follows the current track's type (drum or keys); the Layout
-- button steps to the next one, and its choice lasts until the current track changes.
local padMode = "clip";
local layoutOverride = nil;
local LAYOUT_NEXT = { keys = "drum", drum = "zones", zones = "keys" };

-- The zones layout: the 8x8 as the MPC's sixteen pads, each a block of 2x2, one Push pad for
-- each of the pad's four zones (the pads of an MPC Live III or MPC XL sense where they are
-- hit). For Push pad i (0-63 from the bottom left): the MPC's pad (0-15, from its bottom left)
-- and the zone less one, 0-3: zone 1 is the bottom left of a pad, 2 the bottom right, 3 the
-- top left, 4 the top right (reported by the user on an MPC Live III, 2026-12-13, after a first
-- build that counted from the top left had every zone a row out).
function actions.zonePad(i) return (i % 8) // 2 + ((i // 8) // 2) * 4; end
function actions.zoneOf(i) return ((i // 8) % 2 == 1 and 2 or 0) + (i % 8) % 2; end
-- The corner of a layer's icon on the MPC's Track Edit screen (1 top left, 2 top right, 3 bottom
-- left, 4 bottom right, as the display helper reads them) for each zone.
actions.ZONE_CORNER = { 3, 4, 1, 2 };
-- Which zones play which layer after a Load to zone, from the layers that have a sample
-- (`full`, in order) and Setup's auto-zone choice (actions.autoZone):
--   off                  each layer on its own zone (layer 1 on zone 1 ...)
--   one sample           on all four zones
--   two                  side by side (the first on zones 1 and 3, the left half; the second on 2
--                        and 4) or stacked (the first on 1 and 2, the bottom half; the second on 3
--                        and 4)
--   three or four        each on its own zone, and a zone that has none plays the first
-- Outside "off" a layer with no sample is on no zone. Returns want[layer][zone] and what that
-- is called on the MPC's screen (nil for "off").
actions.autoZone = "sides";
actions.AUTO_ZONES = { "sides", "stacked", "off" };
actions.AUTO_ZONE_LABEL = { sides = "Side by side", stacked = "Stacked", off = "Off" };
function actions.zoneWant(full, auto)
  local want = {};
  for layer = 1, 4 do want[layer] = { false, false, false, false }; end
  local n = #full;
  if auto == "off" or n == 0 then
    for layer = 1, 4 do want[layer][layer] = true; end
    return want, nil;
  end
  if n == 1 then
    for z = 1, 4 do want[full[1]][z] = true; end
    return want, "one sample on all zones";
  end
  if n == 2 then
    local halves = auto == "stacked" and { { 1, 2 }, { 3, 4 } } or { { 1, 3 }, { 2, 4 } };
    for i = 1, 2 do
      for _, z in ipairs(halves[i]) do want[full[i]][z] = true; end
    end
    return want, auto == "stacked" and "2 zones, stacked" or "2 zones, side by side";
  end
  local covered = {};
  for _, layer in ipairs(full) do want[layer][layer], covered[layer] = true, true; end
  for z = 1, 4 do
    if not covered[z] then want[full[1]][z] = true; end
  end
  return want, "4 zones";
end

-- Keys. The Push's pads send fixed notes and a script can't change a note. A layout is a table
-- from pad to note (see "Keys and scales"), and the notes are played one of two ways:
--   the helper's keyboard  the display helper is also a MIDI keyboard on the MPC ("Push 2
--            Keys", helper/keys.go). It hears the Push's pads itself and plays each pad's note
--            from the table the script gives it with the display state; the script keeps the
--            pads to itself so that the MPC plays nothing of its own. This is the way used
--            whenever the helper says it is there (keys.keyboard).
--   the MPC's pads  without the helper: each pad is mapped to one of the MPC's 64 "virtual
--            pads". Those play the notes 36-99 (C1-D#7), one each, only while the MPC's Pad
--            Perform is Chromatic and Continuous from C1: in any other setting the keys play
--            wrong notes.
-- Pads whose note is outside 36-99 are dark and silent either way.
local POOL_LOW, POOL_HIGH = 36, 99;
local DRUM_PADS = 16;
local function drumPadNote(i) return PAD_BASE + (i % 4) + (i // 4) * cols; end   -- bottom-left 4x4
local drumNoteSet = {};
for i = 0, DRUM_PADS - 1 do drumNoteSet[drumPadNote(i)] = true; end

-- What the lower display row does to each track.
local trackMode = "select";   -- "select" | "mute" | "solo" | "stop"

-- The display (see the Display section): the file the state is written to, or nil when there is
-- no way to write one, and the function that says a part of what is shown has changed.
local displayFile = nil;
local markDisplay = function() end;

-- What the 8 encoders control; chosen with the upper display row (button index = list index).
local ENCODER_MODES = { [0] = "volume", "pan", "send1", "send2", "send3", "send4", "qlink" };
local ENCODER_LABEL = { volume = "Volume", pan = "Pan", send1 = "Send 1", send2 = "Send 2",
                        send3 = "Send 3", send4 = "Send 4", qlink = "Q-Links" };
local ENCODER_PROPERTY = { volume = "Volume", pan = "Pan", send1 = "Send1", send2 = "Send2",
                           send3 = "Send3", send4 = "Send4" };
local encoderMode = "volume";
-- One full encoder turn is about 200 steps: a turn covers a parameter's whole range.
local ENCODER_STEP, ENCODER_FINE = 1 / 200, 1 / 1000;
local BPM_MIN, BPM_MAX = 30, 300;

local padCache, ccCache = {}, {};   -- note / CC -> last LED command sent; only changes are sent
local paletteSent = false;          -- the Push has the script's palette (this session)

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

-- On MPC hardware, print goes to the journal: journalctl -u acvs (timestamped there).
log = function(msg)
  pcall(function() print(deviceName .. ": " .. tostring(msg)); end);
end

-- pcall(fn), with a failure logged the first time only for each label. A call that doesn't work
-- on this MPC then shows up once in the journal, and is otherwise ignored.
local failuresLogged = {};
local function report(label, ok, ...)
  if not ok and not failuresLogged[label] then
    failuresLogged[label] = true;
    log(label .. " failed: " .. tostring((...)));
  end
  return ok, ...;
end
local function try(label, fn) return report(label, pcall(fn)); end

-- A short message on the MPC's screen: the Push's own display is dark, so mode changes are
-- shown there.
local function feedback(text)
  try("ShowTUIFeedback", function() mpc.ui.ShowTUIFeedback("Push 2: " .. text); end);
end

local function aperture() return push2.clipMatrixAperture; end
local function clip(col, row) return aperture().clipProperties[col][row]; end

-- Pad note <-> window position. Push rows count from the bottom; aperture rows from the top.
local function padNote(col, apertureRow) return PAD_BASE + col + (rows - 1 - apertureRow) * cols; end
local function padPosition(note)
  local n = note - PAD_BASE;
  return n % cols, rows - 1 - n // cols;
end

-- LEDs. `colour` is a palette index; `animation` is A.none or an animation channel, in which
-- case `from` is the colour the animation starts from.
local function led(cache, send, number, colour, animation, from)
  animation = animation or A.none;
  local key = animation == A.none and colour or (from .. ">" .. animation .. ":" .. colour);
  if cache[number] == key then return; end
  cache[number] = key;
  if animation ~= A.none then send(0, number, from, port); end
  send(animation, number, colour, port);
end
local function padLed(note, colour, animation, from)
  led(padCache, push2.midiOut.SendMIDINoteOn, note, colour, animation, from);
end
local function buttonLed(cc, colour, animation, from)
  led(ccCache, push2.midiOut.SendMIDICC, cc, colour, animation, from);
end

-- The global track index and object under window column 0-7, or nil past the last track.
local function windowTrack(col)
  local global = aperture().ToGlobalColumn(col);
  if global == nil or global < 0 or global >= mpc.tracks.normalTracks.Count.value then return nil; end
  return global, mpc.tracks.normalTracks[global];
end

-- Boolean view of a track flag (Mute/Solo/RecArm). MPC state properties can be numbers where 0
-- means off, and Lua treats 0 as true, so the raw value must never be tested directly.
local function trackFlag(track, name)
  local p = track and track[name];
  if p == nil then return false; end
  local ok, v = pcall(function() return p.value; end);
  if not ok or v == nil or v == false or v == 0 then return false; end
  return true;
end

local function truthy(v) return not (v == nil or v == false or v == 0); end

-- Every note and CC the script takes, on channel 0 (MIDI channel 1): OnLoad routes them to the
-- script, teardown routes them back. Tap Tempo is not here: it is mapped straight to the MPC's
-- own Tap Tempo control. Nor are Repeat, User and Delete: `actions` routes those,
-- straight to one of the MPC's controls where it can.
local surfaceNotes, surfaceCCs = {}, {};
for note = PAD_BASE, PAD_BASE + PADS - 1 do surfaceNotes[#surfaceNotes + 1] = note; end
for _, note in ipairs(TOUCH_NOTES) do surfaceNotes[#surfaceNotes + 1] = note; end
for i = 0, 7 do
  surfaceCCs[#surfaceCCs + 1] = CC.lower + i;
  surfaceCCs[#surfaceCCs + 1] = CC.scene + i;
  surfaceCCs[#surfaceCCs + 1] = CC.encoder + i;
  surfaceCCs[#surfaceCCs + 1] = CC.upper + i;
end
for _, cc in ipairs({ CC.metronome, CC.tempo, CC.swing, CC.stopClip, CC.setup, CC.scale, CC.layout, CC.left, CC.right,
                      CC.up, CC.down, CC.select, CC.shift, CC.note, CC.session, CC.octaveDown,
                      CC.octaveUp, CC.mute, CC.solo, CC.pageLeft, CC.pageRight, CC.masterEncoder,
                      CC.play, CC.record, CC.automate, CC.quantize, CC.doubleLoop, CC.undo,
                      -- the MPC keys (see that section), and Convert and Accent, which do nothing
                      CC.master, CC.convert, CC.accent, CC.addDevice, CC.addTrack, CC.new, CC.duplicate,
                      CC.fixedLength, CC.device, CC.browse, CC.mix, CC.clip }) do
  surfaceCCs[#surfaceCCs + 1] = cc;
end

local TAP_TEMPO_CONTROL = "Tap Tempo";   -- the MPC's name for its control (as in mpkMiniMkIV.lua)

local function routeSurface(toScript)
  local script = push2.mappings.script;
  for _, note in ipairs(surfaceNotes) do
    if toScript then script.AddNoteToScript(0, note); else script.RemoveNoteToScript(0, note); end
  end
  for _, cc in ipairs(surfaceCCs) do
    if toScript then script.AddCCToScript(0, cc); else script.RemoveCCToScript(0, cc); end
  end
  try("Tap Tempo mapping", function()
    local surface = push2.mappings.controlSurface;
    if toScript then surface.AddCCToControl(0, CC.tapTempo, TAP_TEMPO_CONTROL);
    else surface.RemoveCCToControl(0, CC.tapTempo); end
  end);
  actions.route(toScript);
end

-----------------------------------------------------------------------------------------------
-- State -> LED
-----------------------------------------------------------------------------------------------

-- A playing or queued clip: the pad goes between the clip's own colour and the play colour, so
-- that it still says which clip it is. Where the two look alike, and when the play colour is
-- set to "clip", it goes between the clip's colour dim and bright instead.
local function playLed(argb, animation)
  local own = paletteIndex(argb);
  local dim = own and own + DIM_OFFSET or C.grey;
  if playSetting == "clip" then return own or C.white, animation, dim; end
  local alike = whiteNearPlay;
  if own then alike = nearPlay[own]; end
  return C.play, animation, alike and dim or (own or C.white);
end

-- Returns colour, animation, from for one clip slot. Selection is not shown.
local function clipLed(state, argb)
  if state == S.NoSlot or state == S.Empty then
    return C.off;
  elseif state == S.Ready then
    return paletteIndex(argb) or C.white;    -- a ready clip must never look empty
  elseif state == S.WillPlay then            return playLed(argb, A.blink8th);
  elseif state == S.Playing then             return playLed(argb, A.pulse4th);
  elseif state == S.WillStopPlaying then     return playLed(argb, A.blink16th);
  elseif state == S.WillRecord then          return C.red, A.blink8th, C.off;
  elseif state == S.Recording then           return C.red, A.pulse4th, C.redDim;
  elseif state == S.WillStopRecording then   return C.red, A.blink16th, C.off;
  elseif state == S.WillOverdub then         return C.orange, A.blink8th, C.off;
  elseif state == S.Overdubbing then         return C.orange, A.pulse4th, C.orangeDim;
  elseif state == S.WillStopOverdubbing then return C.orange, A.blink16th, C.off;
  end
  return C.off;   -- unknown state: dark rather than wrong
end

local function updatePad(col, row)
  local c = clip(col, row);
  padLed(padNote(col, row), clipLed(c.State.value, c.Colour.value));
end

-- Drum layout: pad i (0..15) shows the MPC pad's colour, or green while the playing sequence
-- sounds it. (A hit of the pad itself doesn't flash it: MPC OS 3.10.1 exposes no listenable
-- press state on mpc.controlSurface.pads[i].)
local function updateDrumPad(i)
  if actions.sounding[i] then padLed(drumPadNote(i), C.green); return; end
  local ok, argb = try("pad.Colour", function() return mpc.controlSurface.pads[i].Colour.value; end);
  padLed(drumPadNote(i), ok and paletteIndex(argb) or C.off);
end
-- The zones layout: the four Push pads of MPC pad p, in the pad's colour. Every other block is
-- dim, so that the blocks can be told apart when the pads are all one colour.
function actions.updateZonePad(p)
  local ok, argb = try("pad.Colour", function() return mpc.controlSurface.pads[p].Colour.value; end);
  local colour = ok and paletteIndex(argb, (p % 4 + p // 4) % 2 == 1) or C.off;
  for i = 0, PADS - 1 do
    if actions.zonePad(i) == p then padLed(PAD_BASE + i, colour); end
  end
end

-----------------------------------------------------------------------------------------------
-- Keys and scales
-----------------------------------------------------------------------------------------------

-- What the pads play in the keys layout: a root note, a scale, and a layout of the 64 pads.
--   layout  inkey      only the scale's notes
--           chromatic  every semitone (the scale shows in the lights)
--           colour     every semitone as in chromatic, each note of the scale in a colour of its
--                      own (from the root: green, blue, purple, pink, red, orange, yellow), the
--                      notes outside the scale dark
--           colourdim  the same, in softer colours
--           piano      rows in pairs: white keys, and above them the black keys in their gaps.
--                      Always from C: the root and scale only change the lights
-- (A pad can't play a chord: mapping one pad to several virtual pads is accepted by the MPC
-- without an error, but tried on an MPC XL it did not sound them together.)
--   rows    how far each row is above the one below: fourths, thirds or sequential (a row
--           carries on from the end of the one below). Not used by piano
-- The bottom-left pad is the root, at keys.base(); Octave moves it by octaves.
--
-- Everything is a field of the one table, because a Lua function can hold only 200 local
-- variables and this file is one function. The actions (keys.apply and after) are added further
-- down, once what they call is defined.
local saveSetting;   -- (key, value): a choice made on the Push, to be kept. See "Settings and themes"
local keys = { root = 0, scale = 1, layout = "chromatic", rows = "fourths", octave = 0,
               page = false,     -- page: the scale page is open on the two display rows
               board = false,    -- board: the display shows a keyboard in place of the mixer
               held = {},        -- pad (0-63) -> the note it sounds, while it is held down
               sounding = {} };  -- note -> how many held pads sound it
do
  -- id, the name shown, and the semitones above the root.
  local SCALES = {
    { id = "major", label = "Major", 0, 2, 4, 5, 7, 9, 11 },
    { id = "minor", label = "Minor", 0, 2, 3, 5, 7, 8, 10 },
    { id = "dorian", label = "Dorian", 0, 2, 3, 5, 7, 9, 10 },
    { id = "phrygian", label = "Phrygian", 0, 1, 3, 5, 7, 8, 10 },
    { id = "lydian", label = "Lydian", 0, 2, 4, 6, 7, 9, 11 },
    { id = "mixolydian", label = "Mixolydian", 0, 2, 4, 5, 7, 9, 10 },
    { id = "locrian", label = "Locrian", 0, 1, 3, 5, 6, 8, 10 },
    { id = "harmonicminor", label = "Harmonic Minor", 0, 2, 3, 5, 7, 8, 11 },
    { id = "melodicminor", label = "Melodic Minor", 0, 2, 3, 5, 7, 9, 11 },
    { id = "majorpentatonic", label = "Major Pentatonic", 0, 2, 4, 7, 9 },
    { id = "minorpentatonic", label = "Minor Pentatonic", 0, 3, 5, 7, 10 },
    { id = "blues", label = "Blues", 0, 3, 5, 6, 7, 10 },
    { id = "wholetone", label = "Whole Tone", 0, 2, 4, 6, 8, 10 },
    { id = "diminished", label = "Diminished", 0, 2, 3, 5, 6, 8, 9, 11 },
    { id = "halfwhole", label = "Half-Whole Dim.", 0, 1, 3, 4, 6, 7, 9, 10 },
    { id = "phrygiandominant", label = "Phrygian Dominant", 0, 1, 4, 5, 7, 8, 10 },
    { id = "lydiandominant", label = "Lydian Dominant", 0, 2, 4, 6, 7, 9, 10 },
    { id = "altered", label = "Altered", 0, 1, 3, 4, 6, 8, 10 },
    { id = "hungarianminor", label = "Hungarian Minor", 0, 2, 3, 6, 7, 8, 11 },
    { id = "doubleharmonic", label = "Double Harmonic", 0, 1, 4, 5, 7, 8, 11 },
    { id = "hirajoshi", label = "Hirajoshi", 0, 2, 3, 7, 8 },
    { id = "insen", label = "In-Sen", 0, 1, 5, 7, 10 },
    { id = "spanish", label = "Spanish 8-Tone", 0, 1, 3, 4, 5, 6, 8, 10 },
    { id = "chromatic", label = "Chromatic", 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 },
  };
  local ROOT_NAMES = { [0] = "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" };
  local ROOT_BY_NAME = { ["c#"] = 1, ["d#"] = 3, ["f#"] = 6, ["g#"] = 8, ["a#"] = 10 };
  for number = 0, 11 do ROOT_BY_NAME[ROOT_NAMES[number]:lower()] = number; end
  local LAYOUTS = { "inkey", "chromatic", "colour", "colourdim", "piano" };
  local LAYOUT_LABEL = { inkey = "in key", chromatic = "chromatic", colour = "chromatic colour",
                         colourdim = "chromatic colour dim", piano = "piano" };
  -- The colour layouts play every semitone, as chromatic does.
  local CHROMATIC = { chromatic = true, colour = true, colourdim = true };
  local ROWS = { "fourths", "thirds", "sequential" };
  -- Rows apart: in semitones for the chromatic layout, in scale steps for the others.
  local ROW_STEP = { chromatic = { fourths = 5, thirds = 4, sequential = 8 },
                     scale = { fourths = 3, thirds = 2, sequential = 8 } };
  -- Piano: semitones above C for each column of a white-key row and of a black-key row.
  local PIANO_WHITE = { [0] = 0, 2, 4, 5, 7, 9, 11, 12 };
  local PIANO_BLACK = { [1] = 1, [2] = 3, [4] = 6, [5] = 8, [6] = 10 };
  -- The lowest note may be this far below and above C1: one step below the first root that is
  -- in range, where part of the bottom row is then silent, up to three octaves above C1.
  local BASE_MIN, BASE_MAX = POOL_LOW - 11, POOL_LOW + 35;
  -- The scale page's root buttons, left to right, in fifths as on a Push with Live.
  keys.BUTTONS = { upper = { 0, 7, 2, 9, 4, 11 }, lower = { 5, 10, 3, 8, 1, 6 } };
  keys.HELP = { root = "C, Db, D, Eb, E, F, Gb, G, Ab, A, Bb or B", scale = "a scale's name, such as dorian",
                layout = table.concat(LAYOUTS, ", "), rows = table.concat(ROWS, ", "),
                octave = "a whole number from -1 to 2" };

  local function indexOf(list, value)
    for i, v in ipairs(list) do if v == value then return i; end end
    return nil;
  end

  -- The note of the bottom-left pad. The piano layout doesn't move with the root.
  function keys.base()
    return POOL_LOW + 12 * keys.octave + (keys.layout == "piano" and 0 or keys.root);
  end
  function keys.canShift(delta)
    local base = keys.base() + 12 * delta;
    return base >= BASE_MIN and base <= BASE_MAX;
  end
  -- After a change of root or layout: bring the octave back to where the layout is allowed.
  function keys.clamp()
    while keys.base() < BASE_MIN do keys.octave = keys.octave + 1; end
    while keys.base() > BASE_MAX do keys.octave = keys.octave - 1; end
  end

  -- The note `steps` scale steps above the bottom-left pad.
  local function scaleNote(steps)
    local scale = SCALES[keys.scale];
    return keys.base() + 12 * (steps // #scale) + scale[steps % #scale + 1];
  end

  -- The note pad i plays (i = 0 at the bottom left, counting along the rows). nil if the pad
  -- has no note, or its note is outside what the MPC's virtual pads can play.
  function keys.note(i)
    local col, row = i % cols, i // cols;
    local note;
    if keys.layout == "piano" then
      local offset = (row % 2 == 0 and PIANO_WHITE or PIANO_BLACK)[col];
      if not offset then return nil; end
      note = keys.base() + 12 * (row // 2) + offset;
    elseif CHROMATIC[keys.layout] then
      note = keys.base() + col + row * ROW_STEP.chromatic[keys.rows];
    else
      note = scaleNote(col + row * ROW_STEP.scale[keys.rows]);
    end
    if note < POOL_LOW or note > POOL_HIGH then return nil; end
    return note;
  end

  -- Pad i's light: the root in the current track's colour, the scale's other notes white, the
  -- rest dark (in the piano layout dim, so that the keyboard can still be seen). A track that
  -- is white itself, or has no colour, leaves white for the root and dim for the scale. A note
  -- that is being played is green, on every pad that has it.
  function keys.colour(i)
    local note = keys.note(i);
    if not note then return C.off; end
    if keys.layout == "colour" or keys.layout == "colourdim" then
      -- Each note of the scale in its colour (NOTE_COLOURS; a scale of more than seven notes
      -- goes round again). Being played: white, which no note of the scale is. Outside the
      -- scale: dark.
      if keys.sounding[note] then return C.white; end
      local degree = indexOf(SCALES[keys.scale], (note - keys.root) % 12);
      if not degree then return C.off; end
      degree = (degree - 1) % #NOTE_COLOURS.rgb + 1;
      return keys.layout == "colourdim" and NOTE_COLOURS.soft[degree] or colourIndex[NOTE_COLOURS.rgb[degree]];
    end
    if keys.sounding[note] then return C.green; end   -- being played: see keys.touch
    local ok, argb = pcall(function() return mpc.tracks.currentTrack.Colour.value; end);
    local rootColour = ok and paletteIndex(argb) or C.white;
    local plain = rootColour == C.white or rootColour == colourIndex[0xFFFFFF];
    local interval = (note - keys.root) % 12;
    if interval == 0 then return plain and C.white or rootColour; end
    if indexOf(SCALES[keys.scale], interval) then return plain and C.grey or C.white; end
    return (keys.layout == "piano" and not plain) and C.grey or C.off;
  end

  -- "D Dorian, in key, thirds": for the journal and the MPC's screen.
  function keys.label()
    local text = ROOT_NAMES[keys.root] .. " " .. SCALES[keys.scale].label .. ", " .. LAYOUT_LABEL[keys.layout];
    if keys.layout ~= "piano" and keys.rows ~= "fourths" then text = text .. ", " .. keys.rows; end
    return text;
  end
  -- The name of a note, as "D1" (C1 = 36).
  function keys.noteName(note) return ROOT_NAMES[note % 12] .. (note // 12 - 2); end

  -- Set one of root, scale, layout, rows or octave from a settings value. False if it isn't one.
  function keys.set(what, value)
    if type(value) == "string" then value = value:lower(); end
    if what == "root" then
      local number = ROOT_BY_NAME[value] or (math.type(value) == "integer" and value >= 0 and value <= 11 and value);
      if not number then return false; end
      keys.root = number;
    elseif what == "scale" then
      local found;
      for i, scale in ipairs(SCALES) do if scale.id == value then found = i; end end
      if not found then return false; end
      keys.scale = found;
    elseif what == "layout" then
      if not indexOf(LAYOUTS, value) then return false; end
      keys.layout = value;
    elseif what == "rows" then
      if not indexOf(ROWS, value) then return false; end
      keys.rows = value;
    elseif what == "octave" then
      -- (The helper writes every value in quotes, so a number may come as text. No root can go
      -- outside -1 to 2: see BASE_MIN and BASE_MAX. keys.clamp sees to the root that is set.)
      local number = math.tointeger(tonumber(value));
      if not number or number < -1 or number > 2 then return false; end
      keys.octave = number;
    else
      return false;
    end
    keys.clamp();
    return true;
  end
  -- A setting as it is written in settings.txt.
  function keys.saved(what)
    if what == "root" then return ROOT_NAMES[keys.root]; end
    if what == "scale" then return SCALES[keys.scale].id; end
    return keys[what];
  end
  function keys.reset()
    keys.root, keys.scale, keys.layout, keys.rows, keys.octave = 0, 1, "chromatic", "fourths", 0;
  end

  -- Steps for the scale page's buttons: the next layout, the next row spacing, a scale `delta`
  -- along the list (which goes round).
  function keys.nextLayout() keys.layout = LAYOUTS[indexOf(LAYOUTS, keys.layout) % #LAYOUTS + 1]; end
  function keys.nextRows() keys.rows = ROWS[indexOf(ROWS, keys.rows) % #ROWS + 1]; end
  function keys.stepScale(delta) keys.scale = (keys.scale - 1 + delta) % #SCALES + 1; end

  -- For the display: the scale's name, its notes as semitones above the root, and the names of
  -- the scales before and after it in the list.
  function keys.scaleInfo()
    local scale = SCALES[keys.scale];
    return scale.label, table.concat(scale, ","),
           SCALES[(keys.scale - 2) % #SCALES + 1].label, SCALES[keys.scale % #SCALES + 1].label;
  end

  -- Whether the helper's keyboard is there to play the keys. While it listens to the Push, the
  -- helper writes the time into a file in the MPC's memory-only /tmp every two seconds, as Lua,
  -- because loadfile is the one way a script can read a file. The time is timer.Now()'s: the
  -- low 32 bits of the milliseconds since 1970.
  local KEYBOARD_FILE, KEYBOARD_FRESH_MS = "/tmp/push2-keys.lua", 6000;
  keys.KEYBOARD_CHECK_MS = 3000;
  function keys.clock()
    local ok, now = pcall(function() return math.tointeger(push2.timer.Now()); end);
    return ok and now or nil;
  end
  function keys.keyboard()
    local ok, chunk = pcall(loadfile, KEYBOARD_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return false; end
    local read, stamp = pcall(chunk);
    stamp = read and math.tointeger(stamp) or nil;
    local now = keys.clock();
    if not (stamp and now) then return false; end
    return (now - stamp) & 0xFFFFFFFF < KEYBOARD_FRESH_MS;
  end
end

local function refreshPads()
  if padMode == "keys" then
    for i = 0, PADS - 1 do padLed(PAD_BASE + i, keys.colour(i)); end
  elseif padMode == "drum" then
    for note = PAD_BASE, PAD_BASE + PADS - 1 do
      if not drumNoteSet[note] then padLed(note, C.off); end
    end
    for i = 0, DRUM_PADS - 1 do updateDrumPad(i); end
  elseif padMode == "zones" then
    for p = 0, DRUM_PADS - 1 do actions.updateZonePad(p); end
  else
    for col = 0, cols - 1 do
      for row = 0, rows - 1 do updatePad(col, row); end
    end
  end
end

-- The window column of the MPC's current track, or nil when it is outside the window or isn't a
-- normal track. currentTrack.Index counts normal tracks first, then master tracks.
local function currentTrackColumn()
  local ok, col = try("currentTrack.Index", function()
    local index = mpc.tracks.currentTrack.Index.value;
    if index >= mpc.tracks.normalTracks.Count.value then return nil; end
    return aperture().ToLocalColumn(index);
  end);
  if ok and col and col >= 0 then return col; end
  return nil;
end

-- Any clip in window column `col` playing, recording or queued (so it can be stopped)?
local function columnActive(col)
  for row = 0, rows - 1 do
    local s = clip(col, row).State.value;
    if s and s >= S.WillPlay then return true; end
  end
  return false;
end

-- Lower display row: one button per window track.
--   Shift held  record arm: armed red, others dim red
--   select      the track's colour, dim; the current track white
--   mute        muted orange, others dim orange
--   solo        soloed blue, others dim blue
--   stop        tracks with a playing or queued clip red, others grey
-- A column past the last track is dark.
local function trackButtonColour(col, current)
  local _, t = windowTrack(col);
  if not t then return C.off; end
  if shiftHeld then return trackFlag(t, "RecArm") and C.red or C.redDim; end
  if trackMode == "mute" then return trackFlag(t, "Mute") and C.orange or C.orangeDim; end
  if trackMode == "solo" then return trackFlag(t, "Solo") and C.blue or C.blueDim; end
  if trackMode == "stop" then return columnActive(col) and C.red or C.grey; end
  if col == current then return C.white; end
  local ok, argb = pcall(function() return t.Colour.value; end);
  return ok and paletteIndex(argb, true) or C.grey;
end

-- A scale-page button's light (row "upper" or "lower", col 0-7): the chosen root bright, every
-- other button that does something dim. The lower button 7 (rows) does nothing for the piano.
local function scaleButtonColour(row, col)
  local root = keys.BUTTONS[row][col + 1];
  if root then return root == keys.root and C.white or C.grey; end
  if row == "lower" and col == 6 and keys.layout == "piano" then return C.off; end
  return C.grey;
end

local function updateTrackButtons()
  markDisplay("tracks");
  if actions.menu then             -- a menu takes both rows; its choices are on the upper one,
    local lower = actions.menu.lower;   -- and a menu may have switches on the lower one
    for col = 0, cols - 1 do
      local item = lower and lower[col + 1];
      buttonLed(CC.lower + col, item and (item.on and C.white or C.grey) or C.off);
    end
    return;
  end
  if keys.page then
    for col = 0, cols - 1 do buttonLed(CC.lower + col, scaleButtonColour("lower", col)); end
    return;
  end
  local current = currentTrackColumn();
  for col = 0, cols - 1 do buttonLed(CC.lower + col, trackButtonColour(col, current)); end
end

-- Scene button LED. sceneProperties[row].State uses the clip-state enum and covers the whole
-- scene, including tracks outside the window. Row 0 is the top button, CC 43.
local function sceneCC(row) return CC.scene + rows - 1 - row; end
local function updateSceneButton(row)
  local ok, s = try("sceneProperties.State", function() return aperture().sceneProperties[row].State.value; end);
  if ok and s == S.Playing then buttonLed(sceneCC(row), C.play);
  elseif ok and (s == S.WillPlay or s == S.WillStopPlaying) then buttonLed(sceneCC(row), C.play, A.blink8th, C.off);
  else buttonLed(sceneCC(row), C.grey); end
end

local function updateSceneButtons()
  for row = 0, rows - 1 do updateSceneButton(row); end
end

-- Upper display row: the encoder target, the active one bright (the eighth button has no
-- target). With the scale page open, its buttons.
local function updateEncoderButtons()
  markDisplay("status");
  if actions.menu then
    for col = 0, cols - 1 do
      local item = actions.menu.items[col + 1];
      buttonLed(CC.upper + col, item and (item.on and C.white or C.grey) or C.off);
    end
    return;
  end
  if keys.page then
    for col = 0, cols - 1 do buttonLed(CC.upper + col, scaleButtonColour("upper", col)); end
    return;
  end
  for i = 0, 6 do
    buttonLed(CC.upper + i, ENCODER_MODES[i] == encoderMode and C.white or C.grey);
  end
  buttonLed(CC.upper + 7, C.off);
end

local function updateModeButtons()
  markDisplay("status");
  buttonLed(CC.mute, trackMode == "mute" and C.orange or C.orangeDim);
  buttonLed(CC.solo, trackMode == "solo" and C.blue or C.blueDim);
  buttonLed(CC.stopClip, trackMode == "stop" and C.red or C.redDim);
  buttonLed(CC.session, padMode == "clip" and C.white or C.grey);
  buttonLed(CC.note, padMode ~= "clip" and C.white or C.grey);
  buttonLed(CC.layout, padMode ~= "clip" and C.grey or C.off);
  buttonLed(CC.scale, keys.page and C.white or C.grey);
end

-- Transport and global buttons follow the MPC.
local function read(label, fn)
  local ok, v = try(label, fn);
  if ok then return v; end
  return nil;
end

local function updatePlay()
  markDisplay("status");
  buttonLed(CC.play, truthy(read("Playing", function() return mpc.sequencer.Playing.value; end)) and C.green or C.grey);
end

-- RecordState / OverdubState: 0 off, 1 primed, 2 running.
local function updateRecord()
  markDisplay("status");
  local rec = read("RecordState", function() return mpc.sequencer.RecordState.value; end) or 0;
  local dub = read("OverdubState", function() return mpc.sequencer.OverdubState.value; end) or 0;
  if rec == 2 then buttonLed(CC.record, C.red);
  elseif rec == 1 then buttonLed(CC.record, C.red, A.blink8th, C.redDim);
  elseif dub == 2 then buttonLed(CC.record, C.orange);
  elseif dub == 1 then buttonLed(CC.record, C.orange, A.blink8th, C.orangeDim);
  else buttonLed(CC.record, C.redDim); end
end

local function updateMetronome()
  buttonLed(CC.metronome, truthy(read("MetronomeEnabled", function() return mpc.sequencer.MetronomeEnabled.value; end)) and C.white or C.grey);
end
local function updateQuantize()
  buttonLed(CC.quantize, truthy(read("quantiser.Enabled", function() return mpc.sequencer.quantiser.Enabled.value; end)) and C.white or C.grey);
end
local function updateLoop()
  buttonLed(CC.doubleLoop, truthy(read("Loop", function() return mpc.sequencer.Loop.value; end)) and C.white or C.grey);
end
-- Global automation: "Read" green, "Write" red, "Off" grey.
local function updateAutomate()
  local mode = read("GlobalAutomationFilterType", function() return mpc.project.GlobalAutomationFilterType.value; end);
  buttonLed(CC.automate, mode == "Write" and C.red or (mode == "Read" and C.green or C.grey));
end

local STATIC_GREY = { CC.tapTempo, CC.undo, CC.shift, CC.select, CC.setup };

-- The arrows, and Page / Octave beside them, are lit only while the window can move that way.
-- If the MPC won't say, they stay lit. While a menu is open that uses an arrow (a list for Up
-- and Down, Browse for all four), that arrow is lit while it has somewhere to go in the menu.
local NAVIGATION = {
  { can = "CanMoveLeft", step = CC.left, window = CC.pageLeft, arrow = "left" },
  { can = "CanMoveRight", step = CC.right, window = CC.pageRight, arrow = "right" },
  { can = "CanMoveUp", step = CC.up, window = CC.octaveUp, octave = true, arrow = "up" },
  { can = "CanMoveDown", step = CC.down, window = CC.octaveDown, octave = true, arrow = "down" },
};
-- In Note mode the Octave buttons belong to the layout: the pad bank for drum pads (always lit),
-- the octave for keys (lit while there is another octave that way).
local function octaveColour(up)
  if padMode == "drum" or padMode == "zones" then return C.grey; end
  return keys.canShift(up and 1 or -1) and C.grey or C.off;
end
local function updateNavigation()
  markDisplay("status");
  local a = aperture();
  local menu = actions.menu;
  -- Whether the menu's arrow has somewhere to go; nil if the arrow is not the menu's. A menu
  -- says so itself (menu.can), or its list does: a name above or below the chosen one.
  local function menuCan(arrow)
    if not menu then return nil; end
    local sideways = arrow == "left" or arrow == "right";
    if arrow == "left" and not menu.back or arrow == "right" and not menu.forward then return nil; end
    if not sideways and not menu.turn then return nil; end
    if menu.can then
      local ok, can = pcall(menu.can, arrow);
      if ok and can ~= nil then return can and true or false; end
    end
    if not sideways and menu.list then
      local ok, names, at = pcall(menu.list);
      if ok and type(names) == "table" and at then return (names[at + (arrow == "up" and 0 or 2)] or "") ~= ""; end
    end
    return true;
  end
  for _, n in ipairs(NAVIGATION) do
    local can = read(n.can, function() return a[n.can].value; end);
    local colour = can == false and C.off or C.grey;
    local inMenu = menuCan(n.arrow);
    buttonLed(n.step, inMenu == nil and colour or (inMenu and C.grey or C.off));
    if n.octave and padMode ~= "clip" then colour = octaveColour(n.window == CC.octaveUp); end
    buttonLed(n.window, colour);
  end
end

local function refreshButtons()
  updateTrackButtons();
  updateSceneButtons();
  updateEncoderButtons();
  updateModeButtons();
  updatePlay(); updateRecord(); updateMetronome(); updateQuantize(); updateLoop(); updateAutomate();
  updateNavigation();
  for _, cc in ipairs(STATIC_GREY) do buttonLed(cc, C.grey); end
  actions.refresh();
end

local function refreshAll()
  refreshPads();
  refreshButtons();
end

-- Forget what the Push is believed to show and send every LED again.
local function repaintAll()
  padCache, ccCache = {}, {};
  refreshAll();
end

-- Write the script's palette entries, then have the Push apply them to its LEDs. A change of
-- theme only changes the fixed ones.
local function sendPalette(fixedOnly)
  local out = push2.midiOut;
  for _, entry in ipairs(fixedPalette()) do out.SendMIDISysex(paletteSysex(entry[1], entry[2], entry[3]), port); end
  if not fixedOnly then
    for i, rgb in ipairs(MPC_COLOURS) do
      local index = COLOUR_BASE + i - 1;
      out.SendMIDISysex(paletteSysex(index, rgb, FULL), port);
      out.SendMIDISysex(paletteSysex(index + DIM_OFFSET, dimmed(rgb), IDLE), port);
    end
    for i, rgb in ipairs(NOTE_COLOURS.rgb) do
      out.SendMIDISysex(paletteSysex(NOTE_COLOURS.soft[i], NOTE_COLOURS.softened(rgb), IDLE), port);
    end
    paletteSent = true;
  end
  out.SendMIDISysex(REAPPLY_PALETTE, port);
end

-- Every pad one colour: the start-up flash, and dark at unload.
local function fillPads(colour)
  local out = push2.midiOut;
  for note = PAD_BASE, PAD_BASE + PADS - 1 do out.SendMIDINoteOn(0, note, colour, port); end
  padCache = {};
end

-----------------------------------------------------------------------------------------------
-- Listeners
-----------------------------------------------------------------------------------------------

-- listen("label", function returning the property, callback): failures are logged once, and
-- every property listened to is remembered so that teardown can stop them all.
local listened = {};
local function listen(label, property, fn)
  try(label .. ":listen", function()
    local p = property();
    p:listen(fn, deviceName);
    listened[#listened + 1] = p;
  end);
end
local function clearListeners()
  for _, p in ipairs(listened) do
    try("stopListening", function() p:stopListening(deviceName); end);
  end
  listened = {};
end

-- Mute/Solo/RecArm/Colour listeners on the eight tracks under the window, so the lower row
-- follows changes made on the MPC. Those tracks are global, so these are re-registered whenever
-- the window moves (the clip listeners sit on fixed window-local slots and are not).
local mixerListened = {};
local MIX_KEY = deviceName .. "/mix";
local MIX_PROPERTIES = { "Mute", "Solo", "RecArm", "Colour" };
local function listenMix(label, property, fn)
  try("mix:listen " .. label, function()
    local p = property();
    p:listen(fn, MIX_KEY);
    mixerListened[#mixerListened + 1] = p;
  end);
end
local function tracksShownChanged() markDisplay("tracks"); end
local function valuesShownChanged() markDisplay("values"); end
local function clearMixerListeners()
  for _, p in ipairs(mixerListened) do
    try("mix:stopListening", function() p:stopListening(MIX_KEY); end);
  end
  mixerListened = {};
end
local function registerMixerListeners()
  clearMixerListeners();
  for col = 0, cols - 1 do
    local _, t = windowTrack(col);
    if t then
      for _, name in ipairs(MIX_PROPERTIES) do
        listenMix(name, function() return t[name]; end, updateTrackButtons);
      end
      -- For the display only: the track's name, and the parameter the encoders are on.
      if displayFile then
        listenMix("Name", function() return t.Name; end, tracksShownChanged);
        local shown = ENCODER_PROPERTY[encoderMode];
        if shown then listenMix(shown, function() return t[shown]; end, valuesShownChanged); end
      end
    end
  end
  if displayFile and encoderMode == "qlink" then
    for i = 0, cols - 1 do
      listenMix("qlink.TargetName", function() return mpc.controlSurface.qlinks[i].TargetName; end, valuesShownChanged);
      listenMix("qlink.ValueString", function() return mpc.controlSurface.qlinks[i].ValueString; end, valuesShownChanged);
    end
  end
  markDisplay("tracks");
  markDisplay("values");
end

-- Where the window is, as text ("?" if the MPC won't say).
local function origin()
  local a = aperture();
  local ok, x, y = pcall(function() return a.OriginX.value, a.OriginY.value; end);
  if ok then return tostring(x) .. "," .. tostring(y); end
  return "?";
end

-- The window moved: the eight window tracks changed, so re-bind the mixer listeners, then repaint.
-- Held back while page() is still stepping, and skipped when the window is where it was last
-- time, so that a move of eight (eight notices from the MPC) does this once.
local stepping = false;
local shownOrigin;
local function windowMoved()
  if stepping then return; end
  local now = origin();
  if now ~= "?" and now == shownOrigin then return; end
  shownOrigin = now;
  registerMixerListeners();
  refreshPads();
  updateTrackButtons();
  updateSceneButtons();
  updateNavigation();
end

local setPadMode, noteLayout;   -- defined below

-- The number of tracks changed. This also covers start-up: when OnLoad runs as the MPC software
-- starts, the project isn't loaded yet and the track list reads as empty, so the listeners on
-- the window's tracks can only be bound once the tracks appear.
local function trackCountChanged()
  registerMixerListeners();
  updateTrackButtons();
  updateNavigation();
end

-- The MPC's current track changed: the lower row marks it, and Note mode follows its type.
local function currentTrackChanged()
  if #mixerListened == 0 then registerMixerListeners(); end   -- in case the count gave no notice
  updateTrackButtons();
  if padMode ~= "clip" then
    layoutOverride = nil;
    setPadMode(noteLayout());
  end
  if padMode == "keys" then refreshPads(); end   -- the root pads are in the track's colour
  actions.forgetPlayed();                        -- another track's pads rest at other brightnesses
end

local function registerListeners()
  for col = 0, cols - 1 do
    for row = 0, rows - 1 do
      local function changed()
        if padMode == "clip" then updatePad(col, row); end
        if trackMode == "stop" and not shiftHeld then updateTrackButtons(); end
      end
      listen("clip.State", function() return clip(col, row).State; end, changed);
      listen("clip.Colour", function() return clip(col, row).Colour; end, changed);
    end
  end
  for row = 0, rows - 1 do
    listen("sceneProperties.State", function() return aperture().sceneProperties[row].State; end,
           function() updateSceneButton(row); end);
  end
  -- Index and Name both change with the current track (Name is what the stock MPK script uses).
  listen("currentTrack.Index", function() return mpc.tracks.currentTrack.Index; end, currentTrackChanged);
  listen("currentTrack.Name", function() return mpc.tracks.currentTrack.Name; end, currentTrackChanged);
  listen("currentTrack.Colour", function() return mpc.tracks.currentTrack.Colour; end,
         function() if padMode == "keys" then refreshPads(); end end);
  listen("normalTracks.Count", function() return mpc.tracks.normalTracks.Count; end, trackCountChanged);
  listen("OriginX", function() return aperture().OriginX; end, windowMoved);
  listen("OriginY", function() return aperture().OriginY; end, windowMoved);
  for _, n in ipairs(NAVIGATION) do
    listen(n.can, function() return aperture()[n.can]; end, updateNavigation);
  end

  listen("BPM", function() return mpc.project.BPM; end, function() markDisplay("status"); end);
  -- For the display's naming of a drum pad that is hit.
  listen("pads.CurrentBank", function() return mpc.controlSurface.pads.CurrentBank; end, function() markDisplay("status"); end);
  listen("Playing", function() return mpc.sequencer.Playing; end, function()
    updatePlay();
    if padMode == "drum" then actions.wake(); end   -- the pads a sequence plays are looked for
  end);
  listen("RecordState", function() return mpc.sequencer.RecordState; end, updateRecord);
  listen("OverdubState", function() return mpc.sequencer.OverdubState; end, updateRecord);
  listen("MetronomeEnabled", function() return mpc.sequencer.MetronomeEnabled; end, updateMetronome);
  listen("quantiser.Enabled", function() return mpc.sequencer.quantiser.Enabled; end, updateQuantize);
  listen("Loop", function() return mpc.sequencer.Loop; end, updateLoop);
  listen("GlobalAutomationFilterType", function() return mpc.project.GlobalAutomationFilterType; end, updateAutomate);
  actions.listen();
end

-----------------------------------------------------------------------------------------------
-- Encoders
-----------------------------------------------------------------------------------------------

-- An encoder sends how far it turned since the last message, as 7-bit two's complement:
-- 1..63 clockwise, 127..65 anticlockwise (127 = one step back).
local function encoderDelta(value)
  if value < 64 then return value; end
  return value - 128;
end

local function clamp01(x) return math.max(0, math.min(1, x)); end

-- A property's value as a knob position, 0..1, and back. MPC track Volume is a LINEAR gain in
-- 0..1 but its on-screen faders use a 'square' law, so a volume is the position squared; pan
-- and sends are the position itself.
local function readPosition(property, isVolume)
  local v = property.value;
  if type(v) ~= "number" then error("value is a " .. type(v)); end
  if isVolume then v = math.sqrt(math.max(0, v)); end
  return clamp01(v);
end
local function writePosition(property, isVolume, position)
  position = clamp01(position);
  property.value = isVolume and position * position or position;
end

-- Move a track parameter by `steps` encoder steps from wherever it is: an encoder has no
-- position of its own, so there is nothing to pick up.
local function nudge(label, track, name, steps)
  try(label, function()
    local property, isVolume = track[name], name == "Volume";
    local position = readPosition(property, isVolume) + steps * (shiftHeld and ENCODER_FINE or ENCODER_STEP);
    writePosition(property, isVolume, position);
  end);
end

local function handleEncoder(i, steps)
  if steps == 0 then return; end
  local name = ENCODER_PROPERTY[encoderMode];
  if not name then return; end      -- Q-Link mode: the encoders are mapped straight to Q-Links
  local _, track = windowTrack(i);
  if track then nudge("encoder " .. name, track, name, steps); end
end

local function handleMasterEncoder(steps)
  if steps == 0 then return; end
  local masters = mpc.tracks.masterTracks;
  if masters and masters[0] then nudge("master Volume", masters[0], "Volume", steps); end
end

-- Tempo: 1 BPM a click, 0.1 with Shift. The value is kept to one decimal.
local function handleTempo(steps)
  if steps == 0 then return; end
  try("BPM", function()
    local bpm = mpc.project.BPM.value + steps * (shiftHeld and 0.1 or 1);
    bpm = math.floor(bpm * 10 + 0.5) / 10;
    mpc.project.BPM.value = math.max(BPM_MIN, math.min(BPM_MAX, bpm));
  end);
end

-- Q-Link mode maps the 8 encoder CCs straight to the MPC's Q-Links ("infinite" CCs: 1-63
-- clockwise, 64-127 anticlockwise, which is what the Push sends). A CC maps to the script OR a
-- Q-Link, never both, so each side removes the other.
local function routeEncoders(toQlink)
  local q = push2.mappings.controlSurface and push2.mappings.controlSurface.qlinks;
  if not q then return; end
  local script = push2.mappings.script;
  for i = 0, cols - 1 do
    local cc = CC.encoder + i;
    if toQlink then
      try("RemoveCCToScript(qlink)", function() script.RemoveCCToScript(0, cc); end);
      try("AddInfiniteCCToQLink", function() q.AddInfiniteCCToQLink(0, cc, i); end);
    else
      try("RemoveInfiniteCCToQLink", function() q.RemoveInfiniteCCToQLink(0, cc); end);
      try("AddCCToScript(qlink)", function() script.AddCCToScript(0, cc); end);
    end
  end
end

local function setQLinkFine(fine)
  try("SetQLinkFineAdjust", function() push2.mappings.controlSurface.qlinks.SetQLinkFineAdjust(fine); end);
end

local function setEncoderMode(mode)
  if not mode or mode == encoderMode then return; end
  if mode == "qlink" then routeEncoders(true); setQLinkFine(shiftHeld);
  elseif encoderMode == "qlink" then setQLinkFine(false); routeEncoders(false); end
  encoderMode = mode;
  if displayFile then registerMixerListeners(); end   -- the display follows another parameter now
  log("encoders: " .. encoderMode);
  feedback("encoders " .. ENCODER_LABEL[encoderMode]);
  updateEncoderButtons();
end

-----------------------------------------------------------------------------------------------
-- Pad modes
-----------------------------------------------------------------------------------------------

local DRUM_KEY = deviceName .. "/drum";
local function registerDrumListeners()
  for i = 0, DRUM_PADS - 1 do
    try("pad.Colour:listen", function()
      mpc.controlSurface.pads[i].Colour:listen(function()
        if padMode == "drum" then updateDrumPad(i); elseif padMode == "zones" then actions.updateZonePad(i); end
      end, DRUM_KEY);
    end);
  end
end
local function clearDrumListeners()
  for i = 0, DRUM_PADS - 1 do
    try("pad.Colour:stopListening", function() mpc.controlSurface.pads[i].Colour:stopListening(DRUM_KEY); end);
  end
end

-- Route the pads for a mode. A note maps to the script OR an MPC pad OR nothing, so each mode
-- undoes the one before it.
--   clip  all 64 pads -> the script
--   drum  the bottom-left 16 -> the MPC's current pad bank; the rest stay on the script (inert)
--   zones all 64 -> one zone each of the current bank's sixteen pads (actions.zonePad, zoneOf)
--   keys  with the helper's keyboard: all 64 stay on the script (inert), and the helper
--         plays them (keys.route is "keyboard"). Without it ("pads"): each pad -> the MPC
--         virtual pad of its note (several pads can share a virtual pad, but a pad plays only
--         one); pads without a note in range stay on the script. Must be undone with the same
--         root, scale, layout, rows and octave.
local function routePads(mode, on)
  local m = push2.mappings;
  if mode == "zones" then
    for i = 0, PADS - 1 do
      local note = PAD_BASE + i;
      if on then
        try("RemoveNoteToScript(zones)", function() m.script.RemoveNoteToScript(0, note); end);
        -- If the MPC refuses, take the pad back: unmapped, it would sound its own fixed note.
        if not try("AddNoteToMpcPadQuadrant", function()
          m.pads.AddNoteToMpcPadQuadrant(0, note, actions.zonePad(i), actions.zoneOf(i));
        end) then
          pcall(function() m.script.AddNoteToScript(0, note); end);
        end
      else
        try("RemoveNoteToMpcPadQuadrant", function() m.pads.RemoveNoteToMpcPadQuadrant(0, note); end);
        try("AddNoteToScript(zones)", function() m.script.AddNoteToScript(0, note); end);
      end
    end
  elseif mode == "drum" then
    for i = 0, DRUM_PADS - 1 do
      local note = drumPadNote(i);
      if on then
        try("RemoveNoteToScript(drum)", function() m.script.RemoveNoteToScript(0, note); end);
        try("AddNoteToMpcPad", function() m.pads.AddNoteToMpcPad(0, note, i); end);
      else
        try("RemoveNoteToMpcPad", function() m.pads.RemoveNoteToMpcPad(0, note); end);
        try("AddNoteToScript(drum)", function() m.script.AddNoteToScript(0, note); end);
      end
    end
  elseif mode == "keys" then
    keys.held, keys.sounding = {}, {};   -- what was held is no longer where it was
    if on then
      keys.route, keys.checked = keys.keyboard() and "keyboard" or "pads", keys.clock() or 0;
      if keys.route ~= keys.routeSaid then
        keys.routeSaid = keys.route;
        log(keys.route == "keyboard" and "keys: played by the helper's keyboard (Push 2 Keys)"
            or "keys: played through the MPC's pads, because the helper's keyboard isn't there; "
               .. "they are right only while the MPC's Pad Perform is Chromatic, Continuous, from C1");
      end
    end
    local route = keys.route;
    if not on then keys.route = nil; end
    markDisplay("status");         -- the helper is told what to play, or to stop
    for i = 0, PADS - 1 do
      local pad, note = PAD_BASE + i, keys.note(i);
      if note and route == "pads" then
        if on then
          try("RemoveNoteToScript(keys)", function() m.script.RemoveNoteToScript(0, pad); end);
          -- If the MPC refuses, take the pad back: unmapped, it would sound its own fixed note.
          if not try("AddNoteToVirtualPad", function() m.pads.AddNoteToVirtualPad(0, pad, note - POOL_LOW); end) then
            pcall(function() m.script.AddNoteToScript(0, pad); end);
          end
        else
          try("RemoveNoteToVirtualPad", function() m.pads.RemoveNoteToVirtualPad(0, pad); end);
          try("AddNoteToScript(keys)", function() m.script.AddNoteToScript(0, pad); end);
        end
      end
    end
  end
end

-- Leave the current pad mode's routing without painting or reporting (used by teardown too).
local function leavePadMode()
  if padMode == "drum" or padMode == "zones" then clearDrumListeners(); end
  routePads(padMode, false);
  padMode = "clip";
end

local function padModeLabel(mode)
  if mode == "keys" then return keys.label(); end
  return ({ clip = "clips", drum = "drum pads", zones = "pad zones: each pad is 2 x 2" })[mode];
end
setPadMode = function(mode)
  if mode == padMode then return; end
  leavePadMode();
  routePads(mode, true);
  padMode = mode;
  actions.padModeChanged();      -- Delete is the script's in Session, the MPC's Erase in Note mode
  if mode == "drum" or mode == "zones" then registerDrumListeners(); end
  log("pad mode: " .. mode);
  feedback(padModeLabel(mode));
  refreshPads();
  updateModeButtons();
  updateNavigation();
  if mode == "drum" then actions.wake(); end   -- if the MPC is playing: the pads it plays
end

-- The Note-mode layout for the MPC's current track: drum pads for a pad-based track (Drum, and
-- Clip programs), keys for everything else. The Layout button's choice wins until the current
-- track changes.
noteLayout = function()
  if layoutOverride then return layoutOverride; end
  local kind = read("currentTrack.Type", function() return mpc.tracks.currentTrack.Type.value; end);
  kind = type(kind) == "string" and kind:lower() or "";
  if kind:find("drum", 1, true) or kind == "clip" then return "drum"; end
  return "keys";
end

-----------------------------------------------------------------------------------------------
-- Actions
-----------------------------------------------------------------------------------------------

-- Move the window: by one, or by up to a whole window. A whole window is made of single steps,
-- which the MPC ignores at the edge of the matrix, so it stops there. (Buttons calling the MPC's
-- own BankLeft/Right/Up/Down were reported to do nothing on the MPC XL, 2026-12-09, with no
-- error logged.)
local MOVE = { left = "MoveLeft", right = "MoveRight", up = "MoveUp", down = "MoveDown" };
local function page(dir, whole)
  local a = aperture();
  local steps = 1;
  if whole then steps = (dir == "left" or dir == "right") and cols or rows; end
  local from = origin();
  stepping = true;
  try("move " .. dir, function()
    for _ = 1, steps do a[MOVE[dir]](1); end
  end);
  stepping = false;
  if whole then log("window " .. dir .. ": " .. from .. " -> " .. origin()); end
  windowMoved();
end

-- Change what the keys play: `change` alters root, scale, layout, rows or octave. The pads are
-- unmapped by the old table and mapped by the new one. `what` names the setting, if it is one
-- that is kept (all of them are, when changed by hand): the display helper is asked to save it,
-- as a theme is.
function keys.apply(change, what)
  local mapped = padMode == "keys";
  if mapped then routePads("keys", false); end
  change();
  keys.clamp();
  if mapped then
    routePads("keys", true);
    refreshPads();
  end
  updateNavigation();
  if keys.page then updateTrackButtons(); updateEncoderButtons(); end
  log("keys: " .. keys.label() .. ", from " .. keys.noteName(keys.base()));
  if what then saveSetting(what, tostring(keys.saved(what))); end
  feedback((what and what ~= "octave") and keys.label() or ("keys from " .. keys.noteName(keys.base())));
end

-- A pad was pressed while the helper's keyboard plays the keys. Now and then, see that the
-- keyboard is still there: if the helper has stopped, the pads go to the MPC's pads instead,
-- which is better than silence.
function keys.pressed()
  if keys.route ~= "keyboard" then return; end
  local now = keys.clock() or 0;
  if (now - keys.checked) & 0xFFFFFFFF < keys.KEYBOARD_CHECK_MS then return; end
  keys.checked = now;
  if keys.keyboard() then return; end
  routePads("keys", false);
  routePads("keys", true);
end

-- A pad went down or up while the helper's keyboard plays the keys: the note it plays is lit
-- (green) on every pad that has it, for as long as a pad holds it. The helper names the notes on
-- the display itself: it hears the pads too. (Only what is played on the Push is shown. The MPC
-- tells a script nothing about the notes a sequence plays: the pad functions that might,
-- LightRGBColor and its neighbours, each take the script about 3 ms, the length of one of the
-- MPC's audio buffers, so that asking for 64 pads over and over is not something to do beside
-- the MPC's sound. Timed on the MPC Live III, OS 3.10.1, 2026-12-11.)
function keys.touch(pad, down)
  local was = keys.held[pad];
  local note = nil;
  if down and padMode == "keys" and keys.route == "keyboard" then note = keys.note(pad); end
  if note == was then return; end
  keys.held[pad] = note;
  local changed = {};
  if was then
    local n = (keys.sounding[was] or 1) - 1;
    keys.sounding[was] = n > 0 and n or nil;
    changed[was] = true;
  end
  if note then
    keys.sounding[note] = (keys.sounding[note] or 0) + 1;
    changed[note] = true;
  end
  if padMode ~= "keys" then return; end
  for i = 0, PADS - 1 do
    local n = keys.note(i);
    if n and changed[n] then padLed(PAD_BASE + i, keys.colour(i)); end
  end
end

-- Octave up or down, where the layout can go.
function keys.shift(delta)
  if not keys.canShift(delta) then return; end
  keys.apply(function() keys.octave = keys.octave + delta; end, "octave");
end

-- Open or close the scale page: the two display rows become its buttons.
function keys.setPage(open)
  keys.page = open;
  log("scale page: " .. (open and "open" or "closed"));
  if open then feedback(keys.label()); end
  updateModeButtons();
  updateTrackButtons();
  updateEncoderButtons();
end

-- A press on the scale page: row "upper" or "lower", col 0-7.
function keys.press(row, col)
  local root = keys.BUTTONS[row][col + 1];
  if root then
    if root ~= keys.root then keys.apply(function() keys.root = root; end, "root"); end
  elseif col == 6 and row == "upper" then
    keys.apply(keys.nextLayout, "layout");
  elseif col == 6 then
    if keys.layout ~= "piano" then keys.apply(keys.nextRows, "rows"); end
  else
    keys.apply(function() keys.stepScale(row == "upper" and -1 or 1); end, "scale");
  end
end

-- Drum layout: step the MPC's pad bank (0 = bank A), which the 4x4 plays.
local function changeBank(delta)
  try("CurrentBank", function()
    local bank = mpc.controlSurface.pads.CurrentBank;
    local from = bank.value;
    local to = math.max(0, from + delta);
    if to ~= from then bank.value = to; end
    local now = bank.value;
    log("pad bank: " .. tostring(from) .. " -> " .. tostring(now));
    local n = math.tointeger(now);
    if n and n >= 0 and n < 26 then feedback("pad bank " .. string.char(65 + n)); end
  end);
end

local function handlePad(note)
  if padMode == "keys" then   -- the helper's keyboard plays it, not the script, which lights it
    keys.pressed();
    keys.touch(note - PAD_BASE, true);
    return;
  end
  if padMode ~= "clip" then return; end   -- drum pads: a pad that still reaches the script is inert
  local col, row = padPosition(note);
  if actions.held then actions.deleteClip(col, row); return; end   -- Delete + pad: not a launch
  local a = aperture();
  a.SelectClip(col, row);          -- always, as the stock MPK script does, so edit views follow
  if not selectHeld then a.TriggerClip(col, row); end
end

-- A lower-row press: Shift = record arm, otherwise the active track mode.
local function handleTrackButton(col)
  local _, t = windowTrack(col);
  if shiftHeld then
    if t then try("SetRecArm", function() t.SetRecArm(not trackFlag(t, "RecArm")); end); end
  elseif trackMode == "select" then
    if t then aperture().SelectTrack(col); end
  elseif trackMode == "stop" then
    try("StopClipsOnTrack", function() aperture().StopClipsOnTrack(col); end);
  elseif t and trackMode == "mute" then
    try("SetMute", function() t.SetMute(not trackFlag(t, "Mute")); end);
  elseif t and trackMode == "solo" then
    try("SetSolo", function() t.SetSolo(not trackFlag(t, "Solo")); end);
  end
  updateTrackButtons();
end

-- Mute / Solo / Stop Clip choose what the lower row does; pressing the active one again goes
-- back to select.
local TRACK_MODE_LABEL = { select = "select", mute = "mute", solo = "solo", stop = "stop clips" };
local function toggleTrackMode(mode)
  trackMode = (trackMode == mode) and "select" or mode;
  log("track buttons: " .. trackMode);
  feedback("track buttons " .. TRACK_MODE_LABEL[trackMode]);
  updateModeButtons();
  updateTrackButtons();
end

local function setShift(held)
  if held == shiftHeld then return; end
  shiftHeld = held;
  if encoderMode == "qlink" then setQLinkFine(held); end
  updateTrackButtons();          -- the lower row shows record arm while Shift is held
end

local function toggle(label, property)
  try(label, function()
    local p = property();
    p.value = not truthy(p.value);
  end);
end

-----------------------------------------------------------------------------------------------
-- Settings and themes
-----------------------------------------------------------------------------------------------

-- (In a block of its own, as the Display section is: a Lua function can hold 200 local variables,
-- and this file is one function. Only these names are used outside.)
local loadSettings, stepTheme, scriptFolder;
do
  -- The folder the MPC loaded this script from, with its trailing slash; the installer's folder if
  -- the MPC doesn't say.
  function scriptFolder()
    local ok, source = pcall(function() return debug.getinfo(1, "S").source; end);
    local folder = ok and type(source) == "string" and source:match("^@(.*/)[^/]*$");
    return folder or "/nvme/MPC Documents/Devices/Push 2/";
  end

  local SETTINGS_NAME = "settings.txt";
  local PLAY_NAMED = { white = 0xFFFFFF, green = 0x00FF00 };
  local PLAY_HELP = 'white, green, clip, theme or "RRGGBB"';

  -- A playColour value as playSetting holds it, or nil if it isn't one.
  local function parsePlayColour(value)
    if type(value) ~= "string" then return nil; end
    local word = value:lower();
    if word == "theme" or word == "clip" then return word; end
    if PLAY_NAMED[word] then return PLAY_NAMED[word]; end
    local hex = value:match("^#?(%x%x%x%x%x%x)$");
    return hex and tonumber(hex, 16) or nil;
  end

  local function themeList()
    local ids = {};
    for i, t in ipairs(THEMES) do ids[i] = t.id; end
    return table.concat(ids, ", ");
  end

  -- Read settings.txt from the script's folder (the installer and the display helper write it; it
  -- can be edited by hand). It holds lines like
  --     theme = neon
  --     playColour = "FF8800"
  -- The MPC gives scripts no way to read a file except loadfile, so the file is read as Lua, in an
  -- environment of its own: it can't reach the MPC or this script, and a bare word stands for
  -- itself, so a name needs no quotes (a colour does when it starts with a digit). No file, a
  -- file that doesn't parse or a value that isn't known leave the default for that setting. Each
  -- distinct outcome is logged once.
  local settingsReported;
  -- What can be chosen on the Push, in the order it is set (the octave after the root it is
  -- measured from). The script can't write settings.txt: it asks the display helper to, with a
  -- line in the log. Until the file shows the helper has done so, the script keeps the choice
  -- itself: `chosen` is what was chosen since the file was last read, `fileSaid` what the file
  -- then held. At the next plug-in a choice wins over a file that still says what it did (it
  -- wasn't saved: it is asked for again), and the file wins once it says anything else (the
  -- helper saved the choice, or somebody edited the file). A choice the helper never saves
  -- lasts as long as the MPC software runs.
  local CHOSEN_HERE = { "theme", "root", "scale", "layout", "rows", "octave", "autoZone" };
  local chosen, fileSaid = {}, {};
  local function written(value) return value ~= nil and tostring(value):lower() or nil; end
  function saveSetting(key, value)
    chosen[key] = value;
    log("@display save " .. key .. "=" .. value);
  end
  function loadSettings()
    theme, playSetting, actions.showPlayback, actions.autoZone = THEMES[1], "theme", true, "sides";
    keys.reset();
    local notes = {};
    local fileSays = {};
    local settings = setmetatable({}, { __index = function(_, name) return name; end });
    -- loadfile returns the file as a function, or nil and a message (no file, or not valid Lua).
    local ok, chunk, err = pcall(loadfile, scriptFolder() .. SETTINGS_NAME, "t", settings);
    if not ok then
      notes[1] = "can't read " .. SETTINGS_NAME .. ": " .. tostring(chunk);
    elseif not chunk then
      if tostring(err):find("cannot open", 1, true) then notes[1] = "no " .. SETTINGS_NAME;
      else notes[1] = SETTINGS_NAME .. " not understood: " .. tostring(err); end
    else
      local ran, runError = pcall(chunk);
      if not ran then
        notes[1] = SETTINGS_NAME .. " not understood: " .. tostring(runError);
      else
        local wanted = rawget(settings, "theme");
        if wanted ~= nil then
          local i = type(wanted) == "string" and themeIndex[wanted:lower()];
          if i then theme = THEMES[i]; else notes[#notes + 1] = "theme must be one of " .. themeList(); end
        end
        local play = rawget(settings, "playColour");
        if play == nil then play = rawget(settings, "playColor"); end
        if play ~= nil then
          local parsed = parsePlayColour(play);
          if parsed then playSetting = parsed; else notes[#notes + 1] = "playColour must be " .. PLAY_HELP; end
        end
        for _, what in ipairs({ "root", "scale", "layout", "rows", "octave" }) do
          local value = rawget(settings, what);
          if value ~= nil and not keys.set(what, value) then
            notes[#notes + 1] = what .. " must be " .. keys.HELP[what];
          end
        end
        local auto = rawget(settings, "autoZone");
        if auto ~= nil then
          auto = type(auto) == "string" and auto:lower() or nil;
          if actions.AUTO_ZONE_LABEL[auto] then actions.autoZone = auto;
          else notes[#notes + 1] = "autoZone must be " .. table.concat(actions.AUTO_ZONES, ", "); end
        end
        for _, key in ipairs(CHOSEN_HERE) do fileSays[key] = written(rawget(settings, key)); end
        local lights = rawget(settings, "playbackLights");
        if type(lights) == "string" then lights = ({ on = true, off = false })[lights:lower()]; end
        if type(lights) == "boolean" then actions.showPlayback = lights;
        elseif rawget(settings, "playbackLights") ~= nil then notes[#notes + 1] = "playbackLights must be on or off"; end
      end
    end
    local kept = {};
    for _, key in ipairs(CHOSEN_HERE) do
      local mine = chosen[key];
      if mine ~= nil and fileSays[key] == fileSaid[key] and fileSays[key] ~= written(mine) then
        if key == "theme" then theme = THEMES[themeIndex[mine]];
        elseif key == "autoZone" then actions.autoZone = mine;
        else keys.set(key, mine); end
        log("@display save " .. key .. "=" .. mine);
        kept[#kept + 1] = key;
      else
        chosen[key] = nil;
      end
    end
    fileSaid = fileSays;
    if #kept > 0 then notes[#notes + 1] = "not saved yet, kept from the Push: " .. table.concat(kept, ", "); end
    resolveColours();
    local play = type(playSetting) == "number" and string.format("%06X", playSetting) or playSetting;
    local line = "settings: theme " .. theme.id .. ", play colour " .. play .. ", keys " .. keys.label() ..
                 (keys.octave ~= 0 and string.format(", octave %+d", keys.octave) or "") ..
                 (actions.showPlayback and "" or ", playback lights off") ..
                 (actions.autoZone ~= "sides" and ", auto-zone " .. actions.autoZone or "") ..
                 (#notes > 0 and (" (" .. table.concat(notes, "; ") .. ")") or "");
    if line ~= settingsReported then settingsReported = line; log(line); end
  end

  -- Setup steps through the themes. The lights change at once (only the fixed palette entries
  -- differ) and the display follows through its state. The choice is kept: see saveSetting.
  function stepTheme(delta)
    theme = THEMES[(themeIndex[theme.id] - 1 + delta) % #THEMES + 1];
    resolveColours();
    sendPalette(true);
    repaintAll();
    markDisplay("status");
    log("theme: " .. theme.id);
    saveSetting("theme", theme.id);
    feedback("theme " .. theme.label);
  end
end

-- What a button press does (CC -> function). Releases are ignored, except Shift, Select,
-- Delete and the keys that hold one of the MPC's buttons. The MPC keys add theirs below.
local PRESS = {
  [CC.setup] = function() actions.setup(); end,
  [CC.scale] = function() actions.setMenu(nil); keys.setPage(not keys.page); end,
  [CC.play] = function()
    try("play", function()
      if shiftHeld then mpc.sequencer.TogglePlayStart(); else mpc.sequencer.TogglePlay(); end
    end);
  end,
  [CC.record] = function()
    try("record", function()
      if shiftHeld then mpc.sequencer.Overdub(); else mpc.sequencer.Record(); end
    end);
  end,
  [CC.metronome] = function()
    if not shiftHeld then
      toggle("metronome", function() return mpc.sequencer.MetronomeEnabled; end);
      return;
    end
    -- Shift: the count-in before a recording. The MPC has functions for it but no property to
    -- listen to, so the key's light stays the metronome's and the MPC's screen says what it is now.
    try("count-in", function()
      local s = mpc.sequencer;
      s.SetCountInEnable(not truthy(s.GetCountInEnable()));
      local on = truthy(s.GetCountInEnable());
      log("count-in: " .. (on and "on" or "off"));
      feedback("count-in " .. (on and "on" or "off"));
    end);
  end,
  [CC.quantize] = function() toggle("quantize", function() return mpc.sequencer.quantiser.Enabled; end); end,
  [CC.doubleLoop] = function() toggle("loop", function() return mpc.sequencer.Loop; end); end,
  [CC.automate] = function()
    try("automation", function() mpc.project.AdvanceGlobalAutomationFilterType(); end);
  end,
  [CC.undo] = function()
    try("undo", function()
      if shiftHeld then mpc.commandManager.Redo(); else mpc.commandManager.Undo(); end
    end);
  end,
  [CC.left] = function() page("left"); end,
  [CC.right] = function() page("right"); end,
  [CC.up] = function() page("up"); end,
  [CC.down] = function() page("down"); end,
  [CC.pageLeft] = function() page("left", true); end,
  [CC.pageRight] = function() page("right", true); end,
  [CC.octaveUp] = function()
    if padMode == "clip" then page("up", true);
    elseif padMode == "drum" or padMode == "zones" then changeBank(1);
    elseif padMode == "keys" then keys.shift(1); end
  end,
  [CC.octaveDown] = function()
    if padMode == "clip" then page("down", true);
    elseif padMode == "drum" or padMode == "zones" then changeBank(-1);
    elseif padMode == "keys" then keys.shift(-1); end
  end,
  [CC.mute] = function() toggleTrackMode("mute"); end,
  [CC.solo] = function() toggleTrackMode("solo"); end,
  [CC.stopClip] = function()
    if shiftHeld then try("StopAllClips", function() mpc.clipMatrix.StopAllClips(); end);
    else toggleTrackMode("stop"); end
  end,
  [CC.session] = function() layoutOverride = nil; setPadMode("clip"); end,
  [CC.note] = function()
    if not shiftHeld then layoutOverride = nil; setPadMode(noteLayout()); return; end
    -- Shift: the display shows a keyboard with the keys that are played lit, and their chord,
    -- in place of the mixer (the display helper draws it, from the pads it hears: the page
    -- "piano" of the state). The buttons do what they did. Shift + Note again: the mixer.
    keys.board = not keys.board;
    log("display: " .. (keys.board and "keyboard" or "mixer"));
    feedback(keys.board and "keyboard on the display" or "mixer on the display");
    markDisplay("status");
  end,
  [CC.layout] = function()
    if padMode == "clip" then return; end
    layoutOverride = LAYOUT_NEXT[padMode];
    -- An MPC that can't map a note to one zone of a pad has no zones layout.
    if layoutOverride == "zones" and not actions.canZoneLayout then layoutOverride = LAYOUT_NEXT.zones; end
    setPadMode(layoutOverride);
  end,
};

-----------------------------------------------------------------------------------------------
-- MPC keys: keys that stand for something of the MPC's (a screen, a clip, a track, a button)
-----------------------------------------------------------------------------------------------

-- What these keys call is named in the MPC program's own help text, but Akai's scripts don't use
-- it and an MPC OS may not offer all of it. So everything is looked for each time the Push is
-- found: a key whose function is there is lit, a key without one stays dark, and the journal
-- says which ("push2: buttons: ...").
-- (A function of its own, run once, and everything it makes a field of `actions`: to Lua the
-- rest of this file is one function, which may have 200 local variables, and this section has
-- some thirty. Lua 5.4, which the MPC runs, counts them more strictly than Lua 5.5 does.)
local function defineActions()
  local said = {};      -- what was last logged under each heading, so a replug logs nothing new
  local function note(heading, text)
    if said[heading] ~= text then said[heading] = text; log("buttons: " .. heading .. " " .. text); end
  end

  -- mpc.a.b.c, or nil where a step is missing or raises.
  local function lookup(...)
    local names = { ... };
    local ok, value = pcall(function()
      local v = mpc;
      for _, name in ipairs(names) do
        v = v[name];
        if v == nil then return nil; end
      end
      return v;
    end);
    if ok then return value; end
    return nil;
  end
  local function fn(...)
    local f = lookup(...);
    return type(f) == "function" and f or nil;
  end

  -- The MPC's screens. RequestModeChange takes the MPC's own name for a screen, which is also
  -- what CurrentMode reads ("Main Mode"). The MPC gives a script no list of the names, so each
  -- screen has the names it might go by, likeliest first: a press asks for each in turn until
  -- the MPC shows it, and the name that worked is the only one asked for from then on.
  -- (MPC XL, OS 3.10.1: "Browser", "Main Mode", "Track Mixer" and "Track Edit" were taken;
  -- "Channel Mixer" was not.)
  local MODES = {
    browser = { "Browser" },
    mixer = { "Track Mixer", "Channel Mixer", "Mixer" },
    padMixer = { "Pad Mixer", "PadMixer" },
    matrix = { "Clip Matrix", "Matrix", "ClipMatrix" },
    grid = { "Grid View", "Grid" },
    trackEdit = { "Track Edit", "Program Edit" },
    main = { "Main Mode" },
  };
  local modeNames = {};   -- "mixer" -> the name the MPC was seen to show for it
  local function plain(s) return (tostring(s):lower():gsub("[^%w]", "")); end
  -- The name of the screen the MPC shows now, or nil if it doesn't say.
  local function currentMode()
    local ok, v = pcall(function() return mpc.engineMode.CurrentMode.value; end);
    if ok and v ~= nil then return tostring(v); end
    return nil;
  end
  -- Is `current` (a name from the MPC) this screen? If so, that is its name from now on.
  local function isMode(mode, current)
    if current == nil then return false; end
    for _, candidate in ipairs(MODES[mode]) do
      if plain(candidate) == plain(current) then modeNames[mode] = current; return true; end
    end
    return false;
  end
  local function showMode(mode, keyName)
    local request = fn("engineMode", "RequestModeChange");
    if not request then return; end
    for _, candidate in ipairs(modeNames[mode] and { modeNames[mode] } or MODES[mode]) do
      local ok, err = pcall(request, candidate);
      local now = currentMode();
      note(keyName .. ': asked for "' .. candidate .. '":',
           (ok and "" or "raised " .. tostring(err) .. "; ") .. "the MPC shows " .. tostring(now));
      if ok and isMode(mode, now) then return; end
    end
  end
  local function modeKey(cc, name, mode, shiftMode)
    return {
      cc = cc, name = name,
      ready = function() return fn("engineMode", "RequestModeChange") ~= nil; end,
      press = function()
        actions.setMenu(nil);            -- a menu belongs to the screen it was opened on
        showMode((shiftHeld and shiftMode) or mode, name);
      end,
      lit = function(current)
        return isMode(mode, current) or (shiftMode ~= nil and isMode(shiftMode, current));
      end,
    };
  end

  -- The clip slot selected on the MPC (matrix column and row), or nil.
  local function selectedSlot()
    local col, row = mpc.clipMatrix.GetSelectedClipColumn(), mpc.clipMatrix.GetSelectedClipRow();
    if type(col) ~= "number" or type(row) ~= "number" or col < 0 or row < 0 then return nil; end
    return col, row;
  end
  local function hasClip(col, row) return truthy(mpc.clipMatrix.HasClip(col, row)); end
  local function slotFunctions()
    return fn("clipMatrix", "GetSelectedClipColumn") and fn("clipMatrix", "GetSelectedClipRow")
       and fn("clipMatrix", "HasClip") and true or false;
  end

  -- A menu: a choice on the upper buttons, named on the display, while both rows of buttons are
  -- its own. actions.menu = { title =, hint =, items = { [1..8] = { label =, run = } } }, or nil.
  -- An item with stay = true leaves the menu open; one with on = true is bright (a switch that
  -- is on). A menu may also have:
  --   turn(steps)   the Swing encoder, the Up and Down arrows and the eight encoders step through
  --                 something of its own
  --   list()        the display shows these names as a list: returns them, and which is chosen
  --   side          lines for the display's right margin
  --   quiet         nothing is said on the MPC's screen when it opens
  --   back()        the Left arrow
  --   forward()     the Right arrow
  --   can(arrow)    whether "left", "right", "up" or "down" has somewhere to go, for the arrow's
  --                 light (see updateNavigation); without it Up and Down go by the list
  --   lower         items for the lower buttons, [1..8] as `items`: lit, bright while `on`, and
  --                 not named on the display (they are switches; the menu stays open)
  --   knob(i, steps) encoder i (1-8) by itself: a page of settings, one to an encoder
  --   values()      what the display writes under each item's name: the settings' values
  --   left()        called when the menu closes or another takes its place
  local SMOOTH = 8;       -- steps of one of the eight encoders (they have no clicks) to one step
  local turned = 0;       -- what those encoders have turned towards the next step
  local knobTurned = {};  -- the same for each encoder by itself, in a menu with knobs
  function actions.setMenu(menu)
    local old = actions.menu;
    if menu == old then return; end
    if menu and keys.page then keys.setPage(false); end
    actions.menu, turned, knobTurned = menu, 0, {};
    if old and old.left then old.left(); end
    if menu and not menu.quiet then feedback(menu.title .. ": the buttons above the display"); end
    updateTrackButtons();
    updateEncoderButtons();
    updateNavigation();
    actions.refresh();
  end
  function actions.choose(i)
    local item = actions.menu and actions.menu.items[i];
    if not item then return; end
    if not item.stay then actions.setMenu(nil); end
    item.run();
  end
  -- A lower button, while a menu is open: the menu's own switch there, if it has one.
  function actions.chooseLower(i)
    local item = actions.menu and actions.menu.lower and actions.menu.lower[i];
    if item then item.run(); end
  end
  -- An encoder or an arrow, while a menu with something to step through is open. `smooth`: one
  -- of the eight encoders. False if no such menu is open (the encoder then does what it does).
  function actions.turn(steps, smooth, knob)
    local menu = actions.menu;
    if menu and menu.knob and knob then      -- a menu with a setting to each encoder
      knobTurned[knob] = (knobTurned[knob] or 0) + steps;
      local t = knobTurned[knob];
      steps = t >= 0 and t // SMOOTH or -((-t) // SMOOTH);
      knobTurned[knob] = t - steps * SMOOTH;
      if steps ~= 0 then menu.knob(knob, steps); end
      return true;
    end
    if not (menu and menu.turn) then return false; end
    if smooth then
      turned = turned + steps;
      steps = turned >= 0 and turned // SMOOTH or -((-turned) // SMOOTH);
      turned = turned - steps * SMOOTH;
    end
    if steps ~= 0 then menu.turn(steps); end
    return true;
  end

  -- Choosing a plugin, then a preset, on pages of the Push's own. The MPC gives a script no list
  -- of its plugins. But each instrument is a folder of preset files on the MPC's disk
  -- (".../Synths/<maker> - MPC - <name>/Presets/*.xpl"), and mpc.project.Load(<a preset file>)
  -- puts that file's plugin on the current track (seen on the MPC Live III, OS 3.10.1,
  -- 2026-12-11: a plugin track's Fabric XL became Hype, with no window opened on the MPC). A
  -- script can't list a folder, so the display helper does, and leaves the list where a script
  -- can read it: PLUGINS_FILE, Lua that returns { { name =, maker =, path = }, ... }. Nothing is
  -- read off the MPC's screen, and none of the MPC's own windows is worked.
  -- The presets of the track's plugin the MPC gives by number, so those are a list as well.
  -- Their categories the MPC doesn't give a script, but they are in the names of the preset
  -- files ("0199-Bass Hard-House Bass.xpl" in Hype), and the helper's list gives each plugin's
  -- (helper/plugins.go): what each category is called, where its first preset is in the MPC's
  -- list (from 0), and that preset's file and name. The Left and Right arrows go to the first
  -- preset of the category before or after: by number (SetPluginPresetIndex), if the MPC names
  -- the preset there as the list does, else by loading its file, as a plugin is chosen.
  local NO_POPUP = "No Popup";
  local PLUGINS_FILE, MAX_PLUGINS, MAX_CATEGORIES = "/tmp/push2-plugins.lua", 500, 200;
  local PRESET_POLL_MS = 300;
  local SEEK_TRIES = 7;     -- looks for a new track's plugin, PRESET_POLL_MS apart (about 2 s)
  local JUMP_TICKS = 2;     -- how long a jump by number has to show, PRESET_POLL_MS apart
  local LIST_ROWS = 2;      -- rows shown above and below the chosen one
  local TURN_SIDE = { "Swing knob", "or arrows" };
  local chooser = nil;      -- { key =, step = "plugin" | "preset", menu =, plugins =, at =, shown =,
                            --   own = the track's plugin in the list, ownTries =, jump = }
  local lastPlugin = nil;   -- the name of the plugin chosen last: where the list opens next time

  local function popupName()
    local ok, v = pcall(function() return mpc.engineMode.CurrentPopup.value; end);
    if ok and v ~= nil then return tostring(v); end
    return nil;
  end
  -- The current track, if it is a plugin track.
  local function pluginTrack()
    local ok, track = pcall(function()
      local t = mpc.tracks.currentTrack;
      return tostring(t.Type.value) == "Plugin" and t or nil;
    end);
    return ok and track or nil;
  end
  local function trackName()
    local ok, name = pcall(function() return mpc.tracks.currentTrack.Name.value; end);
    return ok and type(name) == "string" and name or "";
  end

  -- The categories of a plugin's presets from its entry in the helper's list, or nil if it has
  -- none (or anything about them is not as the helper writes it). Each file is a name in the
  -- plugin's own folder of presets, nothing more.
  local function readCategories(entry)
    local presets, list = rawget(entry, "presets"), rawget(entry, "categories");
    presets = math.type(presets) == "integer" and presets or nil;
    if not presets or type(list) ~= "table" then return nil, presets; end
    local out = {};
    for i = 1, MAX_CATEGORIES do
      local c = rawget(list, i);
      if c == nil then break; end
      if type(c) ~= "table" then return nil, presets; end
      local name, at, file, first = rawget(c, "name"), rawget(c, "at"), rawget(c, "file"), rawget(c, "first");
      if type(name) ~= "string" or math.type(at) ~= "integer" or at < 0 or at >= presets
         or (#out > 0 and at <= out[#out].at) or type(first) ~= "string" or type(file) ~= "string"
         or file:find("/", 1, true) or file:sub(1, 1) == "." or file:sub(-4):lower() ~= ".xpl" then
        return nil, presets;
      end
      out[#out + 1] = { name = name, at = at, file = file, first = first };
    end
    return #out > 1 and out or nil, presets;
  end
  -- The instruments the helper found, or nil if there is no list. The file is read as data (it
  -- is given nothing to call), and of each entry only a name and the path of a preset file are
  -- taken (and the categories of its presets, by readCategories): nothing else is ever handed to
  -- the MPC to load, whatever the file says.
  local function pluginList()
    local ok, chunk = pcall(loadfile, PLUGINS_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return nil; end
    local read, list = pcall(chunk);
    if not read or type(list) ~= "table" then return nil; end
    local out = {};
    for i = 1, MAX_PLUGINS do
      local entry = rawget(list, i);
      if entry == nil then break; end
      if type(entry) == "table" then
        local name, path, maker = rawget(entry, "name"), rawget(entry, "path"), rawget(entry, "maker");
        if type(name) == "string" and name ~= "" and type(path) == "string"
           and path:sub(1, 1) == "/" and path:sub(-4):lower() == ".xpl" then
          local cats, presets = readCategories(entry);
          out[#out + 1] = { name = name, path = path, maker = type(maker) == "string" and maker or "",
                            cats = cats, presets = presets };
        end
      end
    end
    return #out > 0 and out or nil;
  end
  -- The names around the chosen plugin, "" past either end of the list.
  local function pluginRows()
    local c, out = chooser, {};
    if not (c and c.plugins) then return nil; end
    for i = c.at - LIST_ROWS, c.at + LIST_ROWS do
      out[#out + 1] = c.plugins[i] and c.plugins[i].name or "";
    end
    return out;
  end
  local function stepPlugin(steps)
    local c = chooser;
    if not (c and c.plugins) then return; end
    c.seek = nil;                      -- moved by hand: the list no longer looks for the track's
    local at = math.max(1, math.min(#c.plugins, c.at + steps));
    if at ~= c.at then c.at = at; updateNavigation(); end
  end
  -- Where in the list the current track's plugin is, or nil. The MPC names no track's plugin,
  -- but it names the plugin's presets, and the helper's list gives each plugin's first preset
  -- file, named after that preset ("0000-Awakening.xpl"). So the plugin whose first preset
  -- file is named like the track's preset 0 is the track's. If two plugins start alike, or
  -- the MPC has no preset names for the track yet, it is nil.
  local function firstPresetName(track)
    local ok, first = pcall(function() return tostring(track.GetPluginPresetNamePreview(0) or ""); end);
    return ok and first or "";
  end
  local function startsWith(plugin, first)
    local file = plugin.path:match("([^/]+)%.[xX][pP][lL]$") or "";
    return file:gsub("^%d+%-", "", 1) == first or (plugin.cats and plugin.cats[1].first == first) or false;
  end
  local function trackPluginAt(plugins)
    local track = pluginTrack();
    if not (track and plugins) then return nil; end
    local first = firstPresetName(track);
    if first == "" then return nil; end
    local found = nil;
    for i, plugin in ipairs(plugins) do
      if startsWith(plugin, first) then
        if found then return nil; end
        found = i;
      end
    end
    return found;
  end

  -- The names around the chosen preset, LIST_ROWS each side, "" where the list has no more.
  -- The MPC doesn't say how many presets there are: asked for a number past the end, it gives
  -- the last name again.
  local function presetRows()
    local track = pluginTrack();
    if not track then return nil; end
    local ok, rows = pcall(function()
      local index = math.tointeger(track.PluginPresetIndex.value);
      if not index then return nil; end
      local last = track.GetPluginPresetNamePreview(1000000);
      local out, ended = {}, false;
      for i = index - LIST_ROWS, index + LIST_ROWS do
        local name = "";
        if i >= 0 and not ended then
          name = tostring(track.GetPluginPresetNamePreview(i) or "");
          if i > index and name == last and out[#out] == last then name, ended = "", true; end
        end
        out[#out + 1] = name;
      end
      return out;
    end);
    return ok and rows or nil;
  end
  local function presetIndex(track)
    local ok, index = pcall(function() return math.tointeger(track.PluginPresetIndex.value); end);
    return ok and index or nil;
  end
  -- The categories of the track's plugin, and which of them the preset is in (0: before the
  -- first), or nil.
  local function categoryHere()
    local c, track = chooser, pluginTrack();
    local cats = c and c.own and c.own.cats;
    local index = cats and track and presetIndex(track);
    if not index then return nil; end
    local here = 0;
    for i, cat in ipairs(cats) do if cat.at <= index then here = i; end end
    return cats, here, index;
  end
  -- The right margin of the presets' page: the category and where in it the preset is.
  local function presetSide()
    local cats, i, index = categoryHere();
    if not cats or i == 0 then return TURN_SIDE; end
    local cat, after = cats[i], cats[i + 1];
    local count = (after and after.at or chooser.own.presets) - cat.at;
    return { cat.name == "" and "Other" or cat.name, (index - cat.at + 1) .. " of " .. count, "",
             "Left, Right:", "category" };
  end
  -- A category's first preset by loading its file (the way a plugin is chosen).
  local function loadCategory(cat, why)
    local c = chooser;
    local folder = c and c.own and c.own.path:match("^(.*/)[^/]+$");
    if not folder or not actions.canChoose then feedback(c and c.key .. ": no way to that category" or ""); return; end
    note("preset categories:", "a category's first preset is loaded from its file (" .. why .. ")");
    local popup = popupName();
    if popup and popup ~= NO_POPUP then feedback(c.key .. ": close the window on the MPC first"); return; end
    local loaded = false;
    try(c.key, function() loaded = mpc.project.Load(folder .. cat.file) ~= false; end);
    if not loaded then
      note("the preset category " .. cat.name .. ":", "the MPC did not load " .. folder .. cat.file);
      feedback(c.key .. ": " .. cat.first .. " did not load");
    end
    updateNavigation();
  end
  -- To the first preset of the category before (-1) or after (1) the preset's.
  local function stepCategory(delta)
    local cats, i = categoryHere();
    local cat = cats and cats[i + delta];
    local track = pluginTrack();
    if not (cat and track) then return; end
    local named = false;
    pcall(function()
      local name = tostring(track.GetPluginPresetNamePreview(cat.at) or "");
      named = name == cat.first or name == cat.name .. "-" .. cat.first;
    end);
    if not named then loadCategory(cat, "the MPC names its preset " .. cat.at .. " otherwise"); return; end
    if not pcall(function() track.SetPluginPresetIndex(cat.at); end) then
      loadCategory(cat, "SetPluginPresetIndex did not work");
      return;
    end
    chooser.jump = { cat = cat, ticks = JUMP_TICKS };
    updateNavigation();
  end
  local function stepPreset(steps)
    local track = pluginTrack();
    if not track or steps == 0 then return; end
    if chooser then chooser.jump = nil; end
    try("preset", function()
      local step = steps > 0 and track.NextPluginPreset or track.PrevPluginPreset;
      for _ = 1, math.min(math.abs(steps), 4) do step(); end
    end);
    updateNavigation();
  end

  local function endChooser()
    chooser = nil;
    actions.setMenu(nil);
  end
  -- Show a page of the chooser. Leaving it any other way than by its own buttons (Scale, the
  -- key again) ends the choosing.
  local function chooserPage(step, menu)
    menu.quiet = true;
    menu.left = function()
      if chooser and chooser.menu == menu then chooser = nil; end
    end;
    chooser.step, chooser.menu = step, menu;
    actions.setMenu(menu);
  end

  local showPlugins;
  -- The presets of the track's plugin. own: that plugin in the helper's list, if known (just
  -- chosen); else it is looked for, and for a while (chooserTick) if the MPC doesn't say yet.
  local function showPresets(own)
    local items = {
      [1] = { label = "Previous", stay = true, run = function() stepPreset(-1); end },
      [2] = { label = "Next", stay = true, run = function() stepPreset(1); end },
      [8] = { label = "Done", run = function() end },
    };
    local plugins = pluginList();
    if actions.canChoose and plugins then
      items[7] = { label = "Plugin", stay = true, run = function()
        if not showPlugins() then feedback(chooser.key .. ": no list of plugins"); end
      end };
    end
    if not own and plugins then
      local at = trackPluginAt(plugins);
      own = at and plugins[at];
    end
    chooser.own, chooser.ownTries, chooser.jump = own, (not own and plugins) and SEEK_TRIES or nil, nil;
    if own and own.cats then
      items[4] = { label = "< Category", stay = true, run = function() stepCategory(-1); end };
      items[5] = { label = "Category >", stay = true, run = function() stepCategory(1); end };
    end
    chooser.shown = nil;
    chooserPage("preset", { title = "Preset", hint = trackName(), side = presetSide,
      turn = stepPreset, items = items,
      back = function() stepCategory(-1); end, forward = function() stepCategory(1); end,
      can = function(arrow)
        if arrow ~= "left" and arrow ~= "right" then return nil; end
        local cats, i = categoryHere();
        return cats and cats[i + (arrow == "left" and -1 or 1)] ~= nil or false;
      end,
      list = function() return presetRows(), LIST_ROWS; end });
  end
  -- Select: the chosen plugin onto the current track, then on to its presets.
  local function selectPlugin()
    local c = chooser;
    local plugin = c and c.plugins and c.plugins[c.at];
    if not plugin then return; end
    if not pluginTrack() then feedback(c.key .. ": not a plugin track"); endChooser(); return; end
    local popup = popupName();
    if popup and popup ~= NO_POPUP then feedback(c.key .. ": close the window on the MPC first"); return; end
    local loaded = false;
    try(c.key, function() loaded = mpc.project.Load(plugin.path) ~= false; end);
    if not loaded then
      note("the plugin " .. plugin.name .. ":", "the MPC did not load " .. plugin.path);
      feedback(c.key .. ": " .. plugin.name .. " did not load");
      return;
    end
    lastPlugin = plugin.name;
    showPresets(plugin);
  end
  -- The list of plugins. False if there is none to show (no helper, or an MPC that can't load).
  showPlugins = function()
    local c = chooser;
    local plugins = actions.canChoose and pluginList() or nil;
    if not plugins then return false; end
    -- It opens at the track's own plugin (on a track just made, the MPC's default one), else
    -- at the plugin chosen last, else at the first. The MPC may not name a new track's presets
    -- at once: then the list keeps looking for a while (chooserTick), until it is moved.
    c.plugins, c.at, c.seek = plugins, 1, nil;
    for i, plugin in ipairs(plugins) do if plugin.name == lastPlugin then c.at = i; end end
    local own = trackPluginAt(plugins);
    if own then c.at = own; else c.seek = SEEK_TRIES; end
    chooserPage("plugin", { title = "Plugin", hint = trackName(), side = { "Swing knob", "or arrows" },
      turn = stepPlugin,
      list = function() return pluginRows(), LIST_ROWS; end,
      items = {
        [1] = { label = "Previous", stay = true, run = function() stepPlugin(-1); end },
        [2] = { label = "Next", stay = true, run = function() stepPlugin(1); end },
        [7] = { label = "Close", run = function() end },
        [8] = { label = "Select", stay = true, run = selectPlugin },
      } });
    return true;
  end
  -- For the current track: its plugin, then the preset (presetsOnly: the preset straight away).
  local function startChooser(key, presetsOnly)
    if not pluginTrack() then feedback(key .. ": not a plugin track"); return; end
    chooser = { key = key };
    if presetsOnly then showPresets(); return; end
    if not showPlugins() then
      note("the list of plugins:", "none to show (" .. (actions.canChoose and "the display helper has left none in " .. PLUGINS_FILE
                                                        or "this MPC has no mpc.project.Load") .. "): the presets only");
      showPresets();
    end
  end
  -- From HandleTimer while the presets are shown: follows what the MPC has. Returns how soon to
  -- look again, or nil.
  local function chooserTick()
    local c = chooser;
    if c and c.step == "plugin" and c.seek then
      local own = trackPluginAt(c.plugins);
      c.seek = c.seek - 1;
      if own then
        c.seek = nil;
        if own ~= c.at then c.at = own; updateNavigation(); end
      elseif c.seek <= 0 then
        c.seek = nil;
      end
      return c.seek and PRESET_POLL_MS or nil;
    end
    if not c or c.step ~= "preset" then return nil; end
    local rows = presetRows();
    if not rows then endChooser(); return nil; end
    local track = pluginTrack();
    -- The track's plugin: looked for until found, and let go of if the track has another.
    if c.own and not startsWith(c.own, firstPresetName(track)) then
      showPresets();
    elseif not c.own and c.ownTries then
      c.ownTries = c.ownTries > 1 and c.ownTries - 1 or nil;
      local plugins = pluginList();
      local at = plugins and trackPluginAt(plugins);
      if at then showPresets(plugins[at]); end
    end
    -- A jump by number that doesn't show: the category's file instead.
    local jump = chooser and chooser.jump;
    if jump then
      if presetIndex(track) == jump.cat.at then
        chooser.jump = nil;
      elseif jump.ticks > 1 then
        jump.ticks = jump.ticks - 1;
      else
        chooser.jump = nil;
        loadCategory(jump.cat, "the MPC did not go to preset " .. jump.cat.at);
      end
    end
    local shown = table.concat(rows, "\n");
    if shown ~= c.shown then c.shown = shown; updateNavigation(); end
    return PRESET_POLL_MS;
  end
  -- Browse: the folders of the MPC's drives, on a page of the Push's own. A script can load a
  -- file but can't list a folder, so the display helper lists them (helper/browse.go). While the
  -- page is open the display state names the folder wanted ("browse": an id and a path; the path
  -- "" asks for the places Browse starts from), and the helper leaves what is in that folder in
  -- BROWSE_FILE, as Lua that returns
  --   { id =, path =, name =, parent =, entries = { { name =, dir = true }, { name = }, ... } }
  -- with the id of the question it answers. Nothing is read off the MPC's screen, and the MPC's
  -- own Browser is not worked (Shift+Browse shows it, on the MPC).
  --
  -- A file is loaded with mpc.project.Load, and only a file of a kind in LOADS, whatever the
  -- helper's list says: a project file must never get there, because loading one replaces the
  -- project that is open. What Load does with each kind (MPC Live III, OS 3.10.1, 2026-12-11):
  --   a sample           on a drum track: goes onto the pad that was hit last, in place of what
  --                      was there ("Loaded <name> onto Pad A01" on the MPC's screen; 2026-12-12).
  --                      On a plugin track: joins the project's samples ("Loaded <name>")
  --   a track or program takes the place of the current track's instrument (a plugin track
  --                      became the drum kit in the file)
  --   a plugin preset    puts that plugin, with the preset, on the current plugin track
  -- (.wav, .xtd and .xpl were tried; the other endings are the ones the MPC's own Browser lists
  -- with them.)
  local BROWSE_FILE, MAX_ENTRIES = "/tmp/push2-browse.lua", 1000;
  local BROWSE_POLL_MS, BROWSE_WAIT_MS = 100, 2000;
  local LOADS = { wav = "sample", aif = "sample", aiff = "sample", mp3 = "sample", flac = "sample", ogg = "sample",
                  xpl = "preset",
                  xtd = "track", xty = "track", xtp = "track", xtk = "track", xtm = "track", xta = "track",
                  xtc = "track", xpm = "track" };
  local SELECT_LABEL = { folder = "Open", sample = "Load", preset = "Load", track = "Load to track" };
  -- { menu =, select = the last button's item, id =, asked = the folder asked for, waiting =,
  --   since =, came = the folder left for the one above, folder =, at = }
  local browsing = nil;
  local lastFolder = "";    -- where Browse opens next time: the folder it showed last

  local function kindOf(path)
    local ending = path:match("%.(%w+)$");
    return ending and LOADS[ending:lower()] or nil;
  end
  -- The helper's answer to question `id`, or nil if the file isn't that. The file is read as
  -- data (it is given nothing to call), and only names and paths are taken from it: a folder,
  -- or a file of a kind that can be loaded.
  local function folderAnswer(id)
    local ok, chunk = pcall(loadfile, BROWSE_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return nil; end
    local read, t = pcall(chunk);
    if not read or type(t) ~= "table" or rawget(t, "id") ~= id then return nil; end
    local function text(v) return type(v) == "string" and v or nil; end
    local folder = { path = text(rawget(t, "path")) or "", name = text(rawget(t, "name")) or "",
                     parent = text(rawget(t, "parent")), failed = text(rawget(t, "failed")),
                     more = rawget(t, "more") == true, entries = {} };
    local entries = rawget(t, "entries");
    for i = 1, type(entries) == "table" and MAX_ENTRIES or 0 do
      local e = rawget(entries, i);
      if e == nil then break; end
      local name = type(e) == "table" and text(rawget(e, "name")) or nil;
      if name and name ~= "" then
        local dir, path = rawget(e, "dir") == true, text(rawget(e, "path"));
        -- A place has its own path. Anything else is in this folder, by its name.
        if not (dir and path and path:sub(1, 1) == "/") then
          path = nil;
          if folder.path:sub(1, 1) == "/" and not name:find("/", 1, true) and name ~= "." and name ~= ".." then
            path = folder.path .. "/" .. name;
          end
        end
        local kind = dir and "folder" or (path and kindOf(path));
        if path and kind then folder.entries[#folder.entries + 1] = { name = name, path = path, kind = kind }; end
      end
    end
    return folder;
  end

  -- Preview: hearing a sample before it is loaded, with the MPC's own audition. The MPC gives a
  -- script nothing that plays a file, and the display helper can't play one either (the MPC
  -- software holds the one sound device). But the MPC's Browser plays the file chosen in it,
  -- straight from disk and without loading it, each time its ▶ switch goes on (MPC Live III,
  -- OS 3.10.1, 2026-12-13). So the MPC's Browser is parked in a folder of the display helper's on
  -- the internal drive ("User", folder "Push 2 Preview") that holds one file; the helper puts the
  -- sample to be heard into that file, and the script switches ▶ off and on. Nothing is loaded,
  -- no pad is touched, and nothing goes into the undo history (helper/audition.go).
  --   opening  as soon as Preview goes on, or Browse opens with it on (audOpen), and the Push
  --            waits meanwhile behind a box (actions.busy, actions.waiting), so that a preview
  --            later has only the quick part left:
  --            the MPC shows its Browser; the helper puts a silence in the folder, which makes
  --            the folder the newest on the drive; ▶ goes off if it was on; Places, User, up to
  --            the top of the drive, the first row (the folder, as the Browser sorts by date),
  --            open it, choose its file. The helper then reads off the MPC's screen that the
  --            row is chosen and ▶ is off.
  --   playing  the helper puts the sample there; ▶ off (if it is on), then on. The helper says
  --            when the MPC has read the file; if it hasn't within AUD_READ_MS, the Browser has
  --            been taken elsewhere, and it is opened again, once.
  --   leaving  ▶ goes back to how the user had it (after a silence is put in the file, so that
  --            nothing sounds), and the MPC's screen to what it showed.
  -- With Preview on, the sample the list rests on for AUD_REST_MS is played; the Right arrow
  -- plays the chosen sample whether Preview is on or not. Every press checks that the MPC shows
  -- its Browser with no window open.
  -- (Until 2026-12-13 a preview was loaded onto the pad hit last and taken back with Undo. It
  -- borrowed the pad, filled the undo history and was taken back by a load to a zone.)
  local AUD_FILE = "/tmp/push2-audition.lua";
  local AUD_REST_MS, AUD_STEP_MS, AUD_ANSWER_MS, AUD_READ_MS = 300, 300, 1500, 1500;
  local PLACES_TAB, USER_PLACE = { 89, 147 }, { 130, 224 };
  local zone = { at = 1 };      -- Load to zone's state: see there
  -- preview: on (the switch), item (its button), due (since when the chosen sample has waited
  -- to be played), said (what was last said about not playing).
  -- aud: state "closed" | "opening" | "ready"; step (what the timer does next), wait, waitFrom;
  -- id, asked (the path the helper was asked for), askedAt; playOn (▶ as the script left it);
  -- userPlay (▶ as the user had it); mode (what the MPC showed before); want (the sample to
  -- play), retried (the Browser was opened again for it already).
  local preview = { on = false };
  local aud = { state = "closed" };
  local function elapsed(from) return ((keys.clock() or 0) - from) & 0xFFFFFFFF; end
  local function padName(pad)
    local bank = (pad - 1) // 16 + 1;
    return ("ABCDEFGH"):sub(bank, bank) .. string.format("%02d", (pad - 1) % 16 + 1);
  end
  -- The names of the project's samples, in small letters, as a set. nil if they can't be read.
  local function projectSamples()
    local ok, set = pcall(function()
      local names, out = mpc.samples.GetSampleNames(), {};
      for i = 1, #names do out[tostring(names[i]):lower()] = tostring(names[i]); end
      return out;
    end);
    return ok and set or nil;
  end
  local browseShown;
  local function previewSays(why)
    if why == preview.said then return; end
    preview.said = why;
    if why then log("browse: no preview: " .. why); feedback("Preview: " .. why); end
  end
  local function onBrowser()
    local ok, yes = pcall(function()
      return tostring(mpc.engineMode.CurrentMode.value) == "Browser" and popupName() == NO_POPUP;
    end);
    return ok and yes or false;
  end
  local function press(id) mpc.controlSurface[id].Press(); end
  local function tap(at) mpc.tui.MouseDown(at[1], at[2]); mpc.tui.MouseUp(at[1], at[2]); end
  local function audAsk(path)
    aud.id = ((aud.id or keys.clock() or 0) + 1) & 0x7FFFFFFF;
    aud.asked, aud.askedAt = path, keys.clock() or 0;
    markDisplay("status");
  end
  -- The helper's answer to the question asked last, or nil if there is none yet. The file is
  -- read as data: it is given nothing to call.
  local function audAnswer()
    local ok, chunk = pcall(loadfile, AUD_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return nil; end
    local read, t = pcall(chunk);
    if not read or type(t) ~= "table" or rawget(t, "id") ~= aud.id then return nil; end
    local failed = rawget(t, "failed");
    return { ok = rawget(t, "ok") == true, failed = type(failed) == "string" and failed or nil,
             play = rawget(t, "play"), row = rawget(t, "row"), read = rawget(t, "read") == true };
  end
  -- For the display state: the question the helper is to answer.
  function actions.auditionAsked()
    if aud.asked then return aud.id, aud.asked; end
    return nil;
  end
  -- ▶ off: what plays stops.
  local function audStop()
    if aud.playOn and onBrowser() then try("Preview: stop", function() press("fKey2"); end); end
    aud.playOn = false;
  end
  -- Get the MPC's Browser ready (opening it), so that a preview later has only the quick part
  -- left. The Push waits meanwhile (see actions.busy).
  local function audOpen()
    -- Browse left and opened again at once: the leaving not yet done is called off.
    if aud.step == "leave" or aud.step == "leaving" or aud.step == "left" then aud.step, aud.wait = nil, nil; end
    if aud.state == "ready" or aud.state == "opening" then return; end
    aud.state, aud.step = "opening", "show";
    markDisplay("status");
    actions.wake();
  end
  -- Hear `path`: once the MPC's Browser is ready, opening it first if need be.
  local function audPlay(path)
    aud.want, aud.retried = path, false;
    if aud.state == "ready" then aud.step = "play";
    elseif aud.state ~= "opening" then aud.state, aud.step, aud.mode = "opening", "show", nil; markDisplay("status"); end
    actions.wake();
  end
  -- What the box says while the Browser is got ready.
  local AUD_DOING = { show = "Showing the MPC's Browser", touch = "Writing the preview folder", touched = "Writing the preview folder",
                      up = "Finding the Push 2 Preview folder", open = "Finding the Push 2 Preview folder",
                      choose = "Choosing its file", ask = "Choosing its file", looked = "Choosing its file" };
  function actions.auditionWaiting()
    if aud.state ~= "opening" then return nil; end
    return "Getting Preview ready", (AUD_DOING[aud.step] or "Working") .. " on the MPC · please wait";
  end
  -- Give up on opening the Browser, saying why.
  local function audFail(why)
    aud.state, aud.step, aud.want = "closed", nil, nil;
    previewSays(why);
    return nil;
  end
  -- From HandleTimer: the next step. Returns how soon to look again, or nil.
  local function audStep()
    local step = aud.step;
    local function after(ms, nextStep) aud.step, aud.wait, aud.waitFrom = nextStep, ms, keys.clock() or 0; return ms; end
    -- The helper's answer, once there: nil and how soon to look again while there is none,
    -- false when none came in time.
    local function answer()
      local a = audAnswer();
      if a then return a; end
      if elapsed(aud.askedAt or 0) > AUD_ANSWER_MS then return false; end
      return nil;
    end
    if step == "show" then
      if not onBrowser() then
        if popupName() ~= NO_POPUP then return audFail("close the window on the MPC first"); end
        aud.mode = aud.mode or tostring(mpc.engineMode.CurrentMode.value);
        mpc.engineMode.RequestModeChange("Browser");
      end
      aud.mode = aud.mode or "Browser";
      return after(AUD_STEP_MS, "touch");
    elseif step == "touch" then
      if not onBrowser() then return audFail("the MPC's screen can't show its Browser"); end
      audAsk("-");
      aud.step = "touched";
      return 50;
    elseif step == "touched" then
      local a = answer();
      if a == nil then return 50; end
      if a == false then return audFail("needs the display helper"); end
      if not a.ok then return audFail("the preview folder can't be written (" .. tostring(a.failed) .. ")"); end
      if not onBrowser() then return audFail("the MPC's screen left its Browser"); end
      if aud.userPlay == nil then aud.userPlay = a.play == true; end
      if a.play == true then press("fKey2"); end
      aud.playOn = false;
      tap(PLACES_TAB); tap(USER_PLACE);
      return after(AUD_STEP_MS, "up");
    elseif step == "up" then
      if not onBrowser() then return audFail("the MPC's screen left its Browser"); end
      for _ = 1, 8 do press("cursorLeft"); end
      return after(AUD_STEP_MS, "open");
    elseif step == "open" then
      if not onBrowser() then return audFail("the MPC's screen left its Browser"); end
      mpc.controlSurface.dataDial.Twist(-99);
      press("cursorRight");
      return after(AUD_STEP_MS + 100, "choose");
    elseif step == "choose" then
      if not onBrowser() then return audFail("the MPC's screen left its Browser"); end
      mpc.controlSurface.dataDial.Twist(1);
      return after(AUD_STEP_MS, "ask");
    elseif step == "ask" then
      audAsk("");
      aud.step = "looked";
      return 50;
    elseif step == "looked" then
      local a = answer();
      if a == nil then return 50; end
      if not (a and a.row == true and a.play == false) then
        return audFail("the MPC's Browser couldn't be put on its Push 2 Preview folder (it finds it by date: sort the Browser by Modified)");
      end
      aud.state = "ready";
      log("browse: the MPC's Browser is on its Push 2 Preview folder");
      aud.step = aud.want and "play" or nil;
      return aud.step and 10 or nil;
    elseif step == "play" then
      if not aud.want then aud.step = nil; return nil; end
      if not onBrowser() then aud.state, aud.step = "opening", "show"; return 10; end
      if aud.playOn then press("fKey2"); aud.playOn = false; end
      audAsk(aud.want);
      aud.step = "copied";
      return 30;
    elseif step == "copied" then
      local a = answer();
      if a == nil then return 30; end
      if a == false then aud.step = nil; previewSays("needs the display helper"); return nil; end
      if not a.ok then aud.step = nil; previewSays(tostring(a.failed)); return nil; end
      if not onBrowser() then aud.state, aud.step = "opening", "show"; return 10; end
      if a.row == false then             -- a new ending is a new name: the Browser chooses it again
        mpc.controlSurface.dataDial.Twist(1);
        return after(200, "on");
      end
      aud.step = "on";
      return 10;
    elseif step == "on" then
      if not onBrowser() then aud.state, aud.step = "opening", "show"; return 10; end
      press("fKey2");
      aud.playOn, aud.onAt, aud.step = true, keys.clock() or 0, "heard";
      return 50;
    elseif step == "heard" then
      local a = audAnswer();
      if a and a.read then
        aud.step = nil;
        preview.said = nil;
        log("browse: preview of " .. tostring(aud.want));
        return nil;
      end
      if elapsed(aud.onAt or 0) < AUD_READ_MS then return 50; end
      -- The MPC didn't read the file: its Browser has been taken elsewhere. Once more, from the top.
      aud.playOn = false;
      if not aud.retried then
        aud.retried, aud.state, aud.step = true, "opening", "show";
        return 10;
      end
      aud.state, aud.step = "closed", nil;
      previewSays("the MPC's Browser didn't play it. It finds its Push 2 Preview folder by date: sort the Browser by Modified");
      return nil;
    elseif step == "leave" then
      audStop();
      if aud.userPlay and aud.state == "ready" and onBrowser() then
        audAsk("-");                     -- a silence, so that ▶ going on again plays nothing
        aud.step = "leaving";
        return 30;
      end
      aud.step = "left";
      return 10;
    elseif step == "leaving" then
      local a = answer();
      if a == nil then return 30; end
      if a and a.ok and onBrowser() then press("fKey2"); end
      return after(100, "left");
    elseif step == "left" then
      if aud.mode and aud.mode ~= "Browser" and onBrowser() then mpc.engineMode.RequestModeChange(aud.mode); end
      aud = { state = "closed", id = aud.id };
      return nil;
    end
    aud.step = nil;
    return nil;
  end
  local function audTick()
    if not aud.step or zone.job then return nil; end
    if aud.wait then
      local left = aud.wait - elapsed(aud.waitFrom or 0);
      if left > 0 then return left; end
      aud.wait = nil;
    end
    local soonest, was = nil, aud.step;
    local ok = try("Preview", function() soonest = audStep(); end);
    if aud.step ~= was then markDisplay("status"); end
    if not ok then aud = { state = "closed", id = aud.id }; previewSays("the MPC raised an error"); return nil; end
    return soonest;
  end
  -- The list rests on another name, or on none: what plays stops, and with Preview on a sample
  -- waits its turn.
  local function previewMoved()
    preview.due = nil;
    if aud.state == "ready" and not aud.step then audStop(); end
    if not preview.on then return; end
    local b = browsing;
    local e = b and b.folder and b.folder.entries[b.at];
    if e and e.kind == "sample" then
      preview.due = keys.clock() or 0;
      actions.wake();
    end
  end
  -- From HandleTimer. Returns how soon to look again, or nil.
  local function previewTick()
    local soonest = audTick();
    if preview.due then
      local left = AUD_REST_MS - elapsed(preview.due);
      if left <= 0 then
        preview.due = nil;
        local e = browsing and browsing.folder and browsing.folder.entries[browsing.at];
        if preview.on and e and e.kind == "sample" then audPlay(e.path); soonest = 10; end
      else
        soonest = math.min(soonest or left, math.max(left, 10));
      end
    end
    return soonest;
  end
  -- Leaving the page, or Preview off: what plays stops, ▶ and the MPC's screen go back.
  local function previewEnd()
    preview.due = nil;
    aud.want = nil;
    if aud.state ~= "closed" or aud.step or aud.playOn then
      aud.step, aud.wait = "leave", nil;
      actions.wake();
    end
  end
  -- The Right arrow on a sample: play it, Preview on or off.
  local function previewAgain()
    local b = browsing;
    local e = b and b.folder and b.folder.entries[b.at];
    if not e or e.kind ~= "sample" or zone.job then return; end
    preview.due, preview.said = nil, nil;
    audPlay(e.path);
  end
  local zoneStop;
  -- The Push is unplugged: there is no time for steps. ▶ off, the MPC's screen back.
  function actions.endPreview()
    try("Preview: unplugged", function()
      audStop();
      if aud.mode and aud.mode ~= "Browser" and onBrowser() then mpc.engineMode.RequestModeChange(aud.mode); end
    end);
    aud = { state = "closed", id = aud.id };
    preview.due = nil;
    zoneStop();
  end
  local function togglePreview()
    preview.on, preview.said = not preview.on, nil;
    preview.item.label, preview.item.on = preview.on and "Preview on" or "Preview off", preview.on;
    log("browse: preview " .. (preview.on and "on" or "off"));
    if preview.on then
      feedback("preview on: the MPC's Browser plays each sample");
      audOpen();                     -- the MPC's Browser is got ready now, not at the first sample
      previewMoved();
    else
      feedback("preview off");
      previewEnd();
    end
    updateEncoderButtons();
    browseShown();
  end

  -- Setup: the settings, on a page of the display. Each has an encoder, and the upper button
  -- under its name (which steps it on; with Shift, back). What is chosen is kept as a theme
  -- always was (saveSetting).
  local setupMenu = nil;
  function actions.setup()
    if setupMenu and actions.menu == setupMenu then actions.setMenu(nil); return; end
    local function step(change) return function() change((shiftHeld and -1 or 1)); end end
    setupMenu = { title = "Setup", hint = "Turn the knob over a setting, or press its button", quiet = true,
      items = { [1] = { label = "Theme", stay = true, run = step(stepTheme) },
                [2] = { label = "Auto-zone", stay = true, run = step(actions.stepAutoZone) },
                [8] = { label = "Close", run = function() end } },
      values = function() return { theme.label, actions.AUTO_ZONE_LABEL[actions.autoZone] }; end,
      knob = function(i, steps)
        local d = steps > 0 and 1 or -1;
        for _ = 1, math.abs(steps) do
          if i == 1 then stepTheme(d); elseif i == 2 then actions.stepAutoZone(d); end
        end
      end,
      left = function() setupMenu = nil; end };
    actions.setMenu(setupMenu);
  end
  function actions.setupOpen() return setupMenu ~= nil and actions.menu == setupMenu; end
  -- Setup's second setting: how Load to zone lays out a pad's zones (see actions.zoneWant).
  function actions.stepAutoZone(delta)
    local list = actions.AUTO_ZONES;
    local at = 1;
    for i, v in ipairs(list) do if v == actions.autoZone then at = i; end end
    actions.autoZone = list[(at - 1 + delta) % #list + 1];
    log("auto-zone: " .. actions.autoZone);
    saveSetting("autoZone", actions.autoZone);
    feedback("auto-zone " .. actions.AUTO_ZONE_LABEL[actions.autoZone]:lower());
    markDisplay("status");
  end

  -- Load to zone: a sample into one layer of the pad hit last, and that layer on one zone of the
  -- pad. (The pads of an MPC Live III or MPC XL sense where they are hit: a drum pad can play
  -- another layer from each of its four zones.) No function of the MPC's names a layer, so this
  -- works the MPC's own Track Edit screen, and reads back every step it can (MPC Live III,
  -- OS 3.10.1, 2026-12-13; see "A pad's layers and zones" in docs/mpc-controller-scripts.md):
  --   1. samples.AddSample puts the file among the project's samples (a load would put it on
  --      layer 1).
  --   2. Track Edit is shown, on its Velocity page, whose Q-Links read each layer's sample by
  --      name. (A page is reached with F1, the Global tab, then F2 until the Q-Links are named
  --      as on that page: F2 steps waveform, Tune/Mix, Velocity, Random, and it has not been
  --      seen whether it goes round.) A tap on the layer's SAMPLE field puts the data dial on
  --      it, and the dial moves it through "None" and the project's samples in their order, by
  --      as many places as lie between what the layer has and the sample. The Q-Link says
  --      whether it arrived.
  --   3. The Q-Links say which layers have a sample now, and that says which zones play which
  --      layer (actions.zoneWant, after Setup's auto-zone).
  --   4. The Tune/Mix page. There each layer has an icon of four corners, a corner for each
  --      zone that plays the layer; a tap on a corner switches it. The MPC tells a script
  --      nothing about them, so the display helper reads the sixteen corners off the MPC's
  --      screen (ZONES_FILE; the state asks with "zones": an id). The corners that are not as
  --      wanted are tapped, and the helper is asked again.
  --   5. The MPC's screen goes back to where it was, and says what was done. (Not before: a
  --      message on the MPC's screen swallows the taps under it.)
  -- It stops, puts back what it can and says why, when the pad, the track or the screen
  -- changes under it, when a window opens, or when a step doesn't read back as it should.
  -- Without the display helper the zones are left as they are, and the message says so.
  local ZONES_FILE, PAD_FILE = "/tmp/push2-zones.lua", "/tmp/push2-pad.lua";
  local ZONE_TICK_MS, ZONE_SETTLE_MS, ZONE_ANSWER_MS, ZONE_LIMIT_MS, ZONE_SAY_MS = 120, 350, 1500, 12000, 1400;
  local ZONE_TUNE_MIX, ZONE_VELOCITY = "Layer 1 Semi Tune", "Layer 1 Sample";
  -- On the upright 1280 x 800 screen: a layer's SAMPLE field, and the middle of its icon; the
  -- rows are ZONE_ROW apart; a corner is tapped ZONE_CORNER_X across and ZONE_CORNER_Y up or
  -- down from the icon's middle.
  local ZONE_FIELD_X, ZONE_FIELD_Y, ZONE_ICON_X, ZONE_ICON_Y, ZONE_ROW = 170, 243, 416, 228, 145;
  local ZONE_CORNER_X, ZONE_CORNER_Y = 26, 24;
  -- (zone, declared above the preview, which keeps out of a load's way: at is the zone chosen,
  -- 1-4. item, lower: the page's buttons. hits: the helper's count of pad hits when the zone
  -- last followed one. asking: the id the helper is asked with. job: a load in progress,
  -- { path =, file =, name =, added =, zone =, pad =, track =, mode =, step =, ... }.)
  local function zoneLabel() return "To zone " .. zone.at; end
  local function zoneShown()
    if zone.item then zone.item.label = zoneLabel(); end
    for n, item in ipairs(zone.lower or {}) do item.on = n == zone.at; end
    if browsing then updateTrackButtons(); markDisplay("status"); end
  end
  -- The zone follows the zone that was hit last in the zones layout. The script is told
  -- nothing about a pad it has handed to the MPC; the display helper hears the Push's pads,
  -- and leaves the last one and how many it has heard in PAD_FILE.
  local function zoneFollow()
    local ok, chunk = pcall(loadfile, PAD_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return; end
    local read, pad, hits = pcall(chunk);
    pad, hits = read and math.tointeger(pad) or nil, read and math.tointeger(hits) or nil;
    if not pad or not hits or hits == zone.hits then return; end
    zone.hits = hits;
    if padMode == "zones" and pad >= 0 and pad < PADS then zone.at = actions.zoneOf(pad) + 1; end
  end
  local function qlinkName(i) return tostring(mpc.controlSurface.qlinks[i].TargetName.value); end
  local function layerSample(layer) return tostring(mpc.controlSurface.qlinks[16 - 4 * layer].ValueString.value); end
  -- The helper's answer to the question `id`: the layers' corners, or nil and why not ("" for
  -- no answer yet).
  local function zonesAnswer(id)
    local ok, chunk = pcall(loadfile, ZONES_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return nil, ""; end
    local read, t = pcall(chunk);
    if not read or type(t) ~= "table" or rawget(t, "id") ~= id then return nil, ""; end
    local layers = rawget(t, "layers");
    if type(layers) ~= "table" then return nil, tostring(rawget(t, "failed") or "no layers in the answer"); end
    local out = {};
    for layer = 1, 4 do
      local row = rawget(layers, layer);
      out[layer] = {};
      for corner = 1, 4 do
        local lit = type(row) == "table" and rawget(row, corner);
        if type(lit) ~= "boolean" then return nil, "the answer is not sixteen corners"; end
        out[layer][corner] = lit;
      end
    end
    return out;
  end
  local function zoneAsk(job)
    zone.asking = ((zone.asking or keys.clock() or 0) + 1) & 0x7FFFFFFF;
    job.id, job.askedAt, job.step = zone.asking, keys.clock() or 0, "answer";
    markDisplay("status");
  end
  -- While a load works the MPC's screen, the Push waits: its display shows a box that says so
  -- (the state's "wait"), and presses, encoder turns and pad hits are ignored (see
  -- HandleMIDICC). A pad hit would change the pad hit last under the load, and a press could
  -- move the list or the MPC's screen. Drum pads go straight to the MPC, so for the time of the
  -- load they are taken back to the script (zoneHold), and the helper's keyboard is told to
  -- play nothing.
  function actions.busy()
    local job = zone.job;
    return (job ~= nil and job.step ~= "say") or actions.auditionWaiting() ~= nil;
  end
  local function zoneHold(on)
    if on and (padMode == "drum" or padMode == "zones") then
      zone.held = padMode;
      routePads(padMode, false);
    elseif not on and zone.held then
      if zone.held == padMode then routePads(padMode, true); end
      zone.held = nil;
    end
    markDisplay("status");
  end
  local ZONE_DOING = { velocity = "Opening Track Edit", field = "Putting in the sample", dial = "Putting in the sample",
                       check = "Checking the layer", layers = "Reading the layers", tunemix = "Opening the zones",
                       answer = "Setting the pad's zones", finish = "Done" };
  -- Track Edit's page whose Q-Link 12 is named `name`: true once it shows, false while a press
  -- is on its way, or nil and why not.
  local function zonePage(job, name, what)
    if qlinkName(12) == name then job.paged = nil; return true; end
    job.paged = (job.paged or 0) + 1;
    if job.paged > 6 then return nil, "Track Edit doesn't show its " .. what .. " page"; end
    if job.paged == 1 then mpc.controlSurface.fKey1.Press(); else mpc.controlSurface.fKey2.Press(); end
    job.wait = ZONE_SETTLE_MS;      -- the page must be there before the next look, or a press too many skips it
    return false;
  end
  -- For the display: the box's title and line while the Push waits, or nil.
  function actions.waiting()
    local job = zone.job;
    if not (job and job.step ~= "say") then return actions.auditionWaiting(); end
    return "Loading to zone " .. tostring(job.zone),
           (ZONE_DOING[job.step] or "Working") .. " · pad " .. padName(job.pad) .. " · please wait";
  end
  local function zoneEnd(job)
    zoneHold(false);
    zone.job, zone.asking = nil, nil;
    try("Load to zone: back", function()
      if job.mode and tostring(mpc.engineMode.CurrentMode.value) ~= job.mode then mpc.engineMode.RequestModeChange(job.mode); end
    end);
    markDisplay("status");
  end
  -- Stop, and say why. A sample that was added for this and is in no layer is taken out again.
  local function zoneFail(why, quiet)
    local job = zone.job;
    if not job then return; end
    zoneEnd(job);
    if job.added and not job.placed then pcall(function() mpc.samples.RemoveSample(job.name); end); end
    log("browse: to zone " .. tostring(job.zone) .. ": " .. tostring(job.path) .. " not loaded: " .. why);
    if not quiet then feedback("Load to zone: " .. why); end
  end
  -- One step of the load. Returns why it can't go on, or nil.
  local function zoneStep(job)
    local pads, tui = mpc.controlSurface.pads, mpc.tui;
    if job.step == "say" then
      feedback("Loaded " .. job.name .. " to Pad " .. padName(job.pad) .. " Zone " .. job.zone
               .. (job.unread and " (zones not set: no display helper)" or ""));
      zone.job = nil;
      return nil;
    end
    if tostring(mpc.tracks.currentTrack.Name.value) ~= job.track then return "the current track changed"; end
    if math.tointeger(pads.LastHitPad()) ~= job.pad then return "another pad was hit"; end
    if popupName() ~= NO_POPUP then return "a window opened on the MPC"; end
    if tostring(mpc.engineMode.CurrentMode.value) ~= "Track Edit" then return "the MPC left its Track Edit screen"; end

    if job.step == "velocity" then
      local there, why = zonePage(job, ZONE_VELOCITY, "Velocity");
      if there == nil then return why; end
      if there then job.step = "field"; end
    elseif job.step == "layers" then
      if qlinkName(12) ~= ZONE_VELOCITY then return "the MPC left the Velocity page"; end
      local full = {};
      for layer = 1, 4 do
        local has = layerSample(layer);
        if has ~= "None" and has ~= "" then full[#full + 1] = layer; end
      end
      job.want, job.layout = actions.zoneWant(full, actions.autoZone);
      job.step = "tunemix";
    elseif job.step == "tunemix" then
      local there, why = zonePage(job, ZONE_TUNE_MIX, "Tune/Mix");
      if there == nil then return why; end
      if there then job.asks = 0; zoneAsk(job); end
    elseif job.step == "answer" then
      if qlinkName(12) ~= ZONE_TUNE_MIX then return "the MPC left the Tune/Mix page"; end
      local layers, failed = zonesAnswer(job.id);
      if not layers and failed == "" then
        if elapsed(job.askedAt) < ZONE_ANSWER_MS then return nil; end
        job.unread, job.step = true, "finish";         -- no helper: the zones stay as they are
        return nil;
      end
      if not layers then            -- the screen may not have been drawn yet, or a message covers it
        job.asks = job.asks + 1;
        if job.asks > 5 then return "the pad's zones can't be read (" .. failed .. ")"; end
        job.wait = ZONE_SETTLE_MS;
        zoneAsk(job);
        return nil;
      end
      local taps = {};
      for layer = 1, 4 do
        for z = 1, 4 do
          local corner = actions.ZONE_CORNER[z];
          if layers[layer][corner] ~= job.want[layer][z] then
            taps[#taps + 1] = { ZONE_ICON_X + (corner % 2 == 1 and -ZONE_CORNER_X or ZONE_CORNER_X),
                                ZONE_ICON_Y + (layer - 1) * ZONE_ROW + (corner <= 2 and -ZONE_CORNER_Y or ZONE_CORNER_Y) };
          end
        end
      end
      if #taps == 0 then job.step = "finish"; return nil; end
      job.tapped = (job.tapped or 0) + 1;
      if job.tapped > 4 then return "the pad's zones could not be set"; end
      job.changed = true;
      for _, at in ipairs(taps) do tui.MouseDown(at[1], at[2]); tui.MouseUp(at[1], at[2]); end
      job.wait = ZONE_SETTLE_MS;
      zoneAsk(job);                 -- and look again: nothing is taken on trust
    elseif job.step == "field" then
      if qlinkName(12) ~= ZONE_VELOCITY then return "the MPC left the Velocity page"; end
      local has = layerSample(job.zone);
      if has == job.name then job.placed, job.step = true, "layers"; return nil; end
      -- Where the layer's sample and the wanted one are in the dial's list.
      local names, from, to = mpc.samples.GetSampleNames(), has == "None" and 0 or nil, nil;
      for i = 1, #names do
        local name = tostring(names[i]);
        if name == has then from = i; end
        if name == job.name then to = i; end
      end
      if not (from and to) then return "the sample is not in the MPC's list"; end
      job.has, job.delta = has, to - from;
      local y = ZONE_FIELD_Y + (job.zone - 1) * ZONE_ROW;
      tui.MouseDown(ZONE_FIELD_X, y); tui.MouseUp(ZONE_FIELD_X, y);
      job.step, job.wait = "dial", ZONE_SETTLE_MS // 2;
    elseif job.step == "dial" then
      if qlinkName(12) ~= ZONE_VELOCITY then return "the MPC left the Velocity page"; end
      mpc.controlSurface.dataDial.Twist(job.delta);
      job.step, job.looks, job.wait = "check", 0, ZONE_SETTLE_MS;
    elseif job.step == "check" then
      if qlinkName(12) ~= ZONE_VELOCITY then return "the MPC left the Velocity page"; end
      local has = layerSample(job.zone);
      if has == job.name then job.placed, job.step = true, "layers"; return nil; end
      job.looks = job.looks + 1;
      if has == job.has then
        if job.looks < 3 then job.wait = ZONE_SETTLE_MS; return nil; end   -- it may not show yet
        -- The dial went somewhere else, or nowhere: put that back, and try the field once more.
        mpc.controlSurface.dataDial.Twist(-job.delta);
        job.tries = (job.tries or 0) + 1;
        if job.tries > 1 then return "layer " .. job.zone .. "'s sample field did not take the dial"; end
        job.step, job.wait = "field", 2 * ZONE_SETTLE_MS;
        return nil;
      end
      job.moves = (job.moves or 0) + 1;       -- on the field, but not there yet: once more from here
      if job.moves > 2 then return "layer " .. job.zone .. " reads " .. has; end
      job.step = "field";
    elseif job.step == "finish" then
      log("browse: loaded " .. job.path .. " to pad " .. padName(job.pad) .. " zone " .. job.zone
          .. (job.changed and (", and made the pad " .. (job.layout or "multizone")) or "") .. (job.unread and ", zones not read" or ""));
      zoneEnd(job);
      zone.job = job;               -- only the messages are left
      zone.at = math.min(4, job.zone + 1);
      zoneShown();
      job.step = "say";
      if job.changed then
        feedback("Pad " .. padName(job.pad) .. ": " .. (job.layout or "changed to multizone"));
        job.wait = ZONE_SAY_MS;
      end
    end
    return nil;
  end
  -- From HandleTimer. Returns how soon to look again, or nil.
  local function zoneTick()
    local job = zone.job;
    if not job then return nil; end
    if elapsed(job.started) > ZONE_LIMIT_MS then zoneFail("it took too long (" .. tostring(job.step) .. ")"); return nil; end
    -- Track Edit has just been asked for: it is given a moment before the first look.
    if job.step == "velocity" and not job.paged and elapsed(job.started) < ZONE_SETTLE_MS then
      return ZONE_SETTLE_MS - elapsed(job.started);
    end
    local why = "the MPC raised an error";
    local was = job.step;
    local ok = try("Load to zone", function() why = zoneStep(job); end);
    if job.step ~= was then markDisplay("status"); end
    if not ok or why then zoneFail(why); return nil; end
    if not zone.job then return nil; end
    local wait = job.wait or ZONE_TICK_MS;
    job.wait = nil;
    return wait;
  end
  local function zoneStart(e)
    if zone.job or not (kindOf(e.path) == "sample" and e.path:sub(1, 1) == "/") then return; end
    zoneFollow();
    zoneShown();
    preview.due = nil;
    local job = { path = e.path, file = e.name, zone = zone.at, started = keys.clock() or 0, step = "velocity" };
    local why = "the MPC raised an error";
    try("Load to zone", function()
      local s = mpc.sequencer;
      if tostring(mpc.tracks.currentTrack.Type.value) ~= "Drum" then why = "needs a drum track"; return; end
      if popupName() ~= NO_POPUP then why = "close the window on the MPC first"; return; end
      if s.RecordState.value ~= 0 or s.OverdubState.value ~= 0 then why = "not while recording"; return; end
      local pad = math.tointeger(mpc.controlSurface.pads.LastHitPad());
      if not pad or pad < 1 or pad > 128 then why = "hit a pad first"; return; end
      job.pad, job.track = pad, tostring(mpc.tracks.currentTrack.Name.value);
      local before = projectSamples();
      if not before then why = "the project's samples can't be read"; return; end
      local name = e.name:gsub("%.%w+$", "");
      if before[name:lower()] then
        job.name = before[name:lower()];
      else
        mpc.samples.AddSample(e.path);
        local after, added, count = projectSamples() or {}, nil, 0;
        for key, called in pairs(after) do
          if not before[key] then added, count = called, count + 1; end
        end
        if count ~= 1 then why = e.name .. " did not load"; return; end
        job.name, job.added = added, true;
      end
      job.mode = tostring(mpc.engineMode.CurrentMode.value);
      mpc.engineMode.RequestModeChange("Track Edit");
      why = nil;
    end);
    zone.job = job;
    if why then zoneFail(why); return; end
    zoneHold(true);
    log("browse: to zone " .. job.zone .. " of pad " .. padName(job.pad) .. ": " .. job.path);
    actions.wake();
  end
  function zoneStop() zoneFail("the Push was unplugged", true); end
  -- For the display state: the question the helper is to answer, while a load waits for it.
  function actions.zonesAsked()
    return zone.job and zone.job.step == "answer" and zone.asking or nil;
  end

  -- Where a sample goes: the pad hit last, named in the page's right margin under how to move
  -- through the list ("Loads to" / "pad A03"), on a drum track. The MPC doesn't say when
  -- another pad is hit, so while the page is open on a drum track it is asked every
  -- TARGET_MS (pads.LastHitPad: one call, about 3 ms) and the margin is redrawn when the pad
  -- has changed.
  local TARGET_MS = 500;
  local SIDE = { "Swing knob", "or arrows" };
  local function targetPad()
    local ok, pad = pcall(function()
      if tostring(mpc.tracks.currentTrack.Type.value) ~= "Drum" then return nil; end
      return math.tointeger(mpc.controlSurface.pads.LastHitPad());
    end);
    return ok and pad and pad >= 1 and pad <= 128 and pad or nil, ok;
  end
  local function targetShown()
    local b = browsing;
    if not b then return; end
    local pad = targetPad();
    local changed = pad ~= b.target;
    b.target, b.lookedAt = pad, keys.clock() or 0;
    if changed then updateNavigation(); end   -- the Right arrow plays a sample only where there is a pad
    local side = { SIDE[1], SIDE[2] };
    if pad then side[3], side[4], side[5] = "", "Loads to", "pad " .. padName(pad); end
    if table.concat(side, "\n") ~= table.concat(b.menu.side or {}, "\n") then
      b.menu.side = side;
      markDisplay("status");
    end
  end
  -- From HandleTimer while the page is open on a drum track. Returns how soon to look again.
  local function targetTick()
    local b = browsing;
    if not b or not actions.canTarget then return nil; end
    local ok, drum = pcall(function() return tostring(mpc.tracks.currentTrack.Type.value) == "Drum"; end);
    if not (ok and drum) then
      if b.target then targetShown(); end
      return nil;
    end
    local left = TARGET_MS - elapsed(b.lookedAt or 0);
    if left > 0 then return left; end
    targetShown();
    return TARGET_MS;
  end

  -- What the page says now: the folder's name beside the list, and what the last button does
  -- with the chosen name.
  function browseShown()
    local b = browsing;
    if not b then return; end
    local f = b.folder;
    local e = f and f.entries[b.at];
    b.menu.hint = f and f.name or "";
    local item = e and b.select or nil;      -- the last button is there while it has something to do
    if item then
      item.label = SELECT_LABEL[e.kind];
    end
    if actions.canTarget then targetShown(); end
    local toZone = (e and e.kind == "sample") and zone.item or nil;   -- on a sample: the button before Close
    if toZone then zoneFollow(); zoneShown(); end
    if b.menu.items[8] ~= item or b.menu.items[6] ~= toZone then
      b.menu.items[8], b.menu.items[6] = item, toZone;
      updateEncoderButtons();
    end
    updateNavigation();
  end
  local function askFolder(path, came)
    local b = browsing;
    b.id = (b.id + 1) & 0xFFFFFFFF;
    b.asked, b.came, b.waiting, b.since = path, came, true, keys.clock() or 0;
    markDisplay("status");
  end
  -- The names around the chosen one; a line in the middle where there are none.
  local function browseRows()
    local b, out = browsing, {};
    if not b then return nil; end
    local f = b.folder;
    local line = (not f and "Reading the folder") or f.failed or (#f.entries == 0 and "Nothing here to load") or nil;
    for i = -LIST_ROWS, LIST_ROWS do
      local text = "";
      if line then
        if i == 0 then text = line; end
      else
        local e = f.entries[b.at + i];
        if e then text = e.name .. (e.kind == "folder" and "/" or "");
        elseif f.more and b.at + i == #f.entries + 1 then text = "(there are more: only the first " .. #f.entries .. " are listed)"; end
      end
      out[#out + 1] = text;
    end
    return out;
  end
  local function stepBrowse(steps)
    local b = browsing;
    local f = b and b.folder;
    if not f or #f.entries == 0 then return; end
    local at = math.max(1, math.min(#f.entries, b.at + steps));
    if at ~= b.at then b.at = at; previewMoved(); browseShown(); end
  end
  local function browseUp()
    local f = browsing and browsing.folder;
    if f and f.parent then askFolder(f.parent, f.name); end   -- the places have nothing above them
  end
  local function loadFile(e)
    local kind = kindOf(e.path);
    if not (kind and e.path:sub(1, 1) == "/") or zone.job then return; end
    local popup = popupName();
    if popup and popup ~= NO_POPUP then feedback("Browse: close the window on the MPC first"); return; end
    if kind == "preset" and not pluginTrack() then feedback("Browse: a preset needs a plugin track"); return; end
    preview.due = nil;
    local loaded = false;
    try("Browse", function() loaded = mpc.project.Load(e.path) ~= false; end);
    if loaded then
      log("browse: loaded " .. e.path);
      -- The MPC names a sample it has loaded itself; for the others, say what happened.
      if kind == "track" then feedback(e.name .. ": on " .. trackName());
      elseif kind == "preset" then feedback(e.name); end
    else
      note("Browse:", "the MPC did not load " .. e.path);
      feedback("Browse: " .. e.name .. " did not load");
    end
  end
  local function browseSelect(foldersOnly)
    local b = browsing;
    local e = b and b.folder and b.folder.entries[b.at];
    if not e then return; end
    if e.kind == "folder" then askFolder(e.path);
    elseif not foldersOnly then loadFile(e); end
  end
  local function showBrowser()
    local menu;
    menu = { title = "Browse", hint = "", quiet = true, side = { SIDE[1], SIDE[2] },
      turn = stepBrowse,
      back = browseUp,                                       -- the Left arrow
      forward = function()                                   -- the Right arrow: into a folder, or play a sample
        local e = browsing and browsing.folder and browsing.folder.entries[browsing.at];
        if e and e.kind == "sample" then
          if actions.canAudition then previewAgain(); end
        else
          browseSelect(true);
        end
      end,
      can = function(arrow)
        local f = browsing and browsing.folder;
        if not f then return false; end
        if arrow == "left" then return f.parent ~= nil; end
        if arrow == "right" then
          local e = f.entries[browsing.at];
          if not e then return false; end
          if e.kind == "folder" then return true; end
          return e.kind == "sample" and actions.canAudition and true or false;
        end
        if arrow == "up" then return browsing.at > 1; end
        return browsing.at < #f.entries;
      end,
      list = function() return browseRows(), LIST_ROWS; end,
      items = {
        [1] = { label = "Folder up", stay = true, run = browseUp },
        [2] = { label = "Previous", stay = true, run = function() stepBrowse(-1); end },
        [3] = { label = "Next", stay = true, run = function() stepBrowse(1); end },
        [7] = { label = "Close", run = function() end },
      },
      left = function()
        previewEnd();
        if browsing and browsing.menu == menu then browsing = nil; end
      end };
    if actions.canAudition then
      preview.item = { label = preview.on and "Preview on" or "Preview off", on = preview.on, stay = true, run = togglePreview };
      menu.items[5] = preview.item;
    end
    zone.item, zone.lower = nil, nil;
    if actions.canZone then
      zone.item = { label = zoneLabel(), stay = true, run = function()
        local e = browsing and browsing.folder and browsing.folder.entries[browsing.at];
        if e then zoneStart(e); end
      end };
      zone.lower = {};
      for n = 1, 4 do
        zone.lower[n] = { label = "Zone " .. n, on = n == zone.at, stay = true, run = function()
          zone.at = n;
          zoneShown();
        end };
      end
      menu.lower = zone.lower;
    end
    browsing = { menu = menu, id = keys.clock() or 0, at = 1,
                 select = { label = "Open", stay = true, run = function() browseSelect(false); end } };
    actions.setMenu(menu);
    askFolder(lastFolder);
    if preview.on and actions.canAudition then audOpen(); end   -- Preview was left on: get ready now
  end
  -- From HandleTimer while an answer is waited for. Returns how soon to look again, or nil.
  -- Without an answer (no display helper, so no display either) the MPC's own Browser is shown.
  local function browserTick()
    local b = browsing;
    if not (b and b.waiting) then return nil; end
    local folder = folderAnswer(b.id);
    if folder then
      b.folder, b.at, b.waiting = folder, 1, false;
      for i, e in ipairs(folder.entries) do if e.name == b.came then b.at = i; end end
      lastFolder = folder.path;
      previewMoved();
      browseShown();
      return nil;
    end
    if ((keys.clock() or 0) - b.since) & 0xFFFFFFFF < BROWSE_WAIT_MS then return BROWSE_POLL_MS; end
    b.waiting = false;
    note("Browse:", "no answer from the display helper in " .. BROWSE_FILE);
    if b.folder then feedback("Browse: the display helper doesn't answer"); return nil; end
    actions.setMenu(nil);
    showMode("browser", "Browse");
    return nil;
  end
  -- For the display state: the question the helper is to answer, while the page is open.
  function actions.browseAsked()
    local b = browsing;
    if b and b.asked then return b.id, b.asked; end
    return nil;
  end

  function actions.reset()
    chooser, browsing, actions.menu, turned = nil, nil, nil, 0;
    preview = { on = false };
    zone = { at = 1 };
    actions.forgetPlayed();
  end

  -- Add Track: the kinds of track this MPC can make, in the MPC's own order.
  local TRACK_TYPES = { { "Drum", "CreateDrumTrack" }, { "Keygroup", "CreateKeygroupTrack" },
                        { "Plugin", "CreatePluginTrack" }, { "MIDI", "CreateMidiTrack" },
                        { "Audio", "CreateAudioTrack" }, { "CV", "CreateCVTrack" } };
  local function trackMenu()
    local items, any = {}, false;
    for i, kind in ipairs(TRACK_TYPES) do
      local create = fn("clipMatrix", kind[2]);
      if create then
        any = true;
        items[i] = { label = kind[1], run = function()
          if not try("Add Track", function() create(); end) then return; end
          -- A plugin track: on to its plugin and preset (nothing over the MPC's screen first).
          if kind[1] == "Plugin" and pluginTrack() then startChooser("Add Track");
          else feedback("new " .. kind[1] .. " track"); end
        end };
      end
    end
    return any and { title = "Add track", hint = "Add Track again to leave", items = items } or nil;
  end

  local KEYS = {
    -- Browse: the page of the Push's own; with Shift, or on an MPC that can't load a file for
    -- a script, the MPC's own Browser on the MPC's screen.
    { cc = CC.browse, name = "Browse",
      ready = function() return actions.canChoose or fn("engineMode", "RequestModeChange") ~= nil; end,
      press = function()
        if actions.menu then actions.setMenu(nil);       -- its own page, or another one first
        elseif shiftHeld or not actions.canChoose then showMode("browser", "Browse");
        else showBrowser(); end
      end,
      lit = function(current) return browsing ~= nil or isMode("browser", current); end },
    modeKey(CC.mix, "Mix", "mixer", "padMixer"),
    modeKey(CC.clip, "Clip", "matrix", "grid"),
    modeKey(CC.device, "Device", "trackEdit"),
    -- Master is home: the MPC's Main screen, and on the Push everything back to where it starts.
    -- Any page of its own is closed (a menu, the scale page, the keyboard on the display), and
    -- the pads are the clip launcher again.
    (function()
      local key = modeKey(CC.master, "Master", "main");
      local show = key.press;
      key.press = function()
        show();                          -- closes a menu, and asks the MPC for its Main screen
        if keys.page then keys.setPage(false); end
        if keys.board then keys.board = false; log("display: mixer"); markDisplay("status"); end
        layoutOverride = nil;
        setPadMode("clip");
      end
      return key;
    end)(),
    { cc = CC.addTrack, name = "Add Track",
      ready = function() actions.trackMenu = trackMenu(); return actions.trackMenu ~= nil; end,
      press = function() actions.setMenu(actions.menu == nil and actions.trackMenu or nil); end,
      lit = function()
        return actions.menu ~= nil and (actions.menu == actions.trackMenu or (chooser ~= nil and chooser.key == "Add Track"));
      end },
    { cc = CC.addDevice, name = "Add Device",
      ready = function() return actions.canChoose or fn("controlSurface", "sounds", "Press") ~= nil; end,
      press = function()
        if actions.menu then actions.setMenu(nil);
        elseif pluginTrack() then startChooser("Add Device", shiftHeld);
        else
          local sounds = fn("controlSurface", "sounds", "Press");
          if sounds then try("Add Device", sounds); else feedback("Add Device: not a plugin track"); end
        end
      end,
      lit = function() return chooser ~= nil and chooser.key == "Add Device"; end },
    { cc = CC.new, name = "New",
      ready = function() return slotFunctions() and fn("clipMatrix", "CreateClip") ~= nil; end,
      press = function()
        try("New", function()
          local col, row = selectedSlot();
          if shiftHeld then
            -- A scene that captures what is playing. The help text names no parameters; if the
            -- MPC wants a row, it gets the selected one.
            local insert = fn("clipMatrix", "InsertRowAndCapture");
            if insert and not pcall(insert) then insert(row or 0); end
            return;
          end
          if not col then feedback("New: select an empty slot first"); return; end
          if hasClip(col, row) then feedback("New: that slot has a clip"); return; end
          mpc.clipMatrix.CreateClip(col, row);
        end);
      end },
    { cc = CC.duplicate, name = "Duplicate",
      ready = function() return slotFunctions() and fn("clipMatrix", "CopyClip") ~= nil; end,
      press = function()
        try("Duplicate", function()
          local col, row = selectedSlot();
          if not col or not hasClip(col, row) then feedback("Duplicate: select a clip first"); return; end
          -- To the first empty slot below, in the same track.
          local ok, total = pcall(function() return aperture().GetGlobalRows(); end);
          local last = (ok and type(total) == "number") and total - 1 or row + 1;
          for to = row + 1, last do
            if not hasClip(col, to) then mpc.clipMatrix.CopyClip(col, row, col, to); return; end
          end
          feedback("Duplicate: no empty slot below");
        end);
      end },
    { cc = CC.fixedLength, name = "Fixed Length",
      ready = function() return actions.fixed ~= nil; end,
      press = function() toggle("Fixed Length", function() return actions.fixed; end); end,
      lit = function() return truthy(actions.fixed.value); end },
  };

  -- Keys that are one of the MPC's own buttons. Two ways, the first that this MPC has:
  --   a control name   the CC is mapped straight to the MPC's control of that name, as Tap Tempo
  --                    is. The MPC then handles the key itself, held or tapped, and the script
  --                    never sees it. (IsControlMapped is true for a name the MPC knows once a
  --                    CC is mapped to it, false for a name it doesn't know.)
  --   a button object  mpc.controlSurface.<id>, with Hold() and Release(). The key stays the
  --                    script's, which holds the MPC's button for as long as the key is down.
  local CONTROLS = {
    { cc = CC.repeatKey, name = "Repeat", button = "noteRepeat", controls = {} },
    { cc = CC.user, name = "User", button = "sixteenLevel", controls = { "Sixteen Level" } },
    -- Delete is the MPC's Erase in Note mode only. In Session it is the script's (setHeld).
    { cc = CC.delete, name = "Delete in Note mode", button = "erase", controls = { "Erase" } },
  };
  local DELETE = CONTROLS[#CONTROLS];
  local byCC = {};
  actions.ccs = {};                      -- the CCs routed here, for OnUnload
  for _, k in ipairs(CONTROLS) do byCC[k.cc] = k; actions.ccs[#actions.ccs + 1] = k.cc; end

  local routed = {};   -- CC -> "script" | "control"
  local function unroute(cc)
    if routed[cc] == "control" then
      try("RemoveCCToControl", function() push2.mappings.controlSurface.RemoveCCToControl(0, cc); end);
    elseif routed[cc] == "script" then
      push2.mappings.script.RemoveCCToScript(0, cc);
    end
    routed[cc] = nil;
  end
  local function toScript(cc)
    push2.mappings.script.AddCCToScript(0, cc);
    routed[cc] = "script";
  end
  -- Maps the CC to the first of the names that the MPC then reports as mapped; returns it, or nil.
  local function toControl(cc, candidates)
    local surface = push2.mappings.controlSurface;
    for _, name in ipairs(candidates) do
      if pcall(surface.AddCCToControl, 0, cc, name) then
        local asked, mapped = pcall(function() return surface.IsControlMapped(name); end);
        if asked and truthy(mapped) then routed[cc] = "control"; return name; end
        pcall(surface.RemoveCCToControl, 0, cc);
      end
    end
    return nil;
  end

  local function letGo(k)
    if k.down then k.down = false; try(k.name, k.object.release); end
  end
  local function unassign(k)
    letGo(k);
    unroute(k.cc);
    k.how, k.object = nil, nil;
  end
  -- Hand the key to the MPC: k.how is "control" or "object", or nil for a key that stays dark.
  local function assign(k)
    unassign(k);
    local name = toControl(k.cc, k.controls);
    if name then
      k.how = "control";
      note(k.name, "is the MPC's " .. name .. " (the MPC handles the key)");
      return;
    end
    toScript(k.cc);                      -- the script's, so that it can't reach a track
    local hold, release = fn("controlSurface", k.button, "Hold"), fn("controlSurface", k.button, "Release");
    if hold and release then
      k.how, k.object = "object", { hold = hold, release = release };
      note(k.name, "is the MPC's " .. k.button .. " button (the script holds it)");
    else
      note(k.name, "stays dark: this MPC has no control and no button for it");
    end
  end
  local function keyLed(k)
    buttonLed(k.cc, (k.down and C.white) or (k.how and C.grey) or C.off);
  end
  local function deleteLed()
    if padMode ~= "clip" then keyLed(DELETE);
    elseif actions.canDelete then buttonLed(CC.delete, actions.held and C.red or C.grey);
    else buttonLed(CC.delete, C.off); end
  end
  -- Delete: in Session the script's (hold it and press a pad); in Note mode the MPC's Erase.
  local function routeDelete()
    actions.held = false;
    if padMode == "clip" then unassign(DELETE); toScript(CC.delete);
    else assign(DELETE); end
  end

  -- What this MPC offers. Before the keys are routed and lit.
  function actions.resolve()
    actions.fixed = lookup("sequencer", "recorderProperties", "FixedLengthRecording");
    actions.getSwing = fn("sequencer", "quantiser", "GetSwing");
    actions.setSwing = fn("sequencer", "quantiser", "SetSwing");
    actions.canDelete = fn("clipMatrix", "DeleteClip") ~= nil;
    -- What puts a plugin on a track (see "Choosing a plugin") and loads a file (see Browse).
    actions.canChoose = fn("project", "Load") ~= nil;
    -- What a preview needs (see "Preview"): without any of it the Browse page has no such button.
    -- What Load to zone needs (see "Load to zone"), and the zones layout.
    actions.canZone = actions.canChoose and fn("samples", "AddSample") and fn("samples", "GetSampleNames")
      and fn("engineMode", "RequestModeChange") and fn("controlSurface", "fKey2", "Press")
      and fn("controlSurface", "dataDial", "Twist") and fn("tui", "MouseDown") and fn("tui", "MouseUp")
      and fn("controlSurface", "pads", "LastHitPad") and lookup("controlSurface", "qlinks", 12, "TargetName")
      and true or false;
    -- (Anything but nil counts: what the MPC hands a script for one of its functions need not
    -- be a Lua function. If mapping then fails, routePads takes the pads back.)
    local okZones, mapZone = pcall(function() return push2.mappings.pads.AddNoteToMpcPadQuadrant; end);
    actions.canZoneLayout = okZones and mapZone ~= nil;
    log("pad zones layout: " .. (actions.canZoneLayout and "there" or "not on this MPC") .. " (the MPC's mapping is a " .. type(mapZone) .. ")");
    -- The pad a sample goes to, named on the Browse page; and what Preview works (see there).
    actions.canTarget = fn("controlSurface", "pads", "LastHitPad") ~= nil;
    actions.canAudition = fn("engineMode", "RequestModeChange") and fn("controlSurface", "fKey2", "Press")
      and fn("controlSurface", "dataDial", "Twist") and fn("controlSurface", "cursorLeft", "Press")
      and fn("controlSurface", "cursorRight", "Press") and fn("tui", "MouseDown") and fn("tui", "MouseUp")
      and true or false;
    local dark = {};
    for _, k in ipairs(KEYS) do
      k.ok = k.ready() and true or false;
      if not k.ok then dark[#dark + 1] = k.name; end
    end
    if not actions.canDelete then dark[#dark + 1] = "Delete"; end
    if not (actions.getSwing and actions.setSwing) then dark[#dark + 1] = "the Swing encoder"; end
    note("without a function on this MPC:", #dark > 0 and table.concat(dark, ", ") or "none");
  end

  function actions.route(on)
    for _, k in ipairs(CONTROLS) do
      if not on then unassign(k);
      elseif k == DELETE then routeDelete();
      else assign(k); end
    end
    if not on then actions.held = false; end
  end

  function actions.padModeChanged()
    if not loaded then return; end
    routeDelete();
    deleteLed();
  end

  function actions.refresh()
    local current = currentMode();
    for _, k in ipairs(KEYS) do
      local colour = C.off;
      if k.ok then
        local ok, on = true, false;
        if k.lit then ok, on = pcall(k.lit, current); end
        colour = (ok and on == true) and C.white or C.grey;
      end
      buttonLed(k.cc, colour);
    end
    for _, k in ipairs(CONTROLS) do if k ~= DELETE then keyLed(k); end end
    deleteLed();
    buttonLed(CC.convert, C.off);
    buttonLed(CC.accent, C.off);
    buttonLed(CC.setup, actions.setupOpen() and C.white or C.grey);
  end

  function actions.listen()
    if lookup("engineMode", "CurrentMode") ~= nil then
      listen("CurrentMode", function() return mpc.engineMode.CurrentMode; end, actions.refresh);
    end
    if actions.fixed ~= nil then
      listen("FixedLengthRecording", function() return actions.fixed; end, actions.refresh);
    end
  end

  -- A key that holds one of the MPC's buttons went down or up. False if the CC isn't one.
  function actions.button(cc, down)
    local k = byCC[cc];
    if not k or k.how ~= "object" then return false; end
    if not down then letGo(k);
    elseif not k.down then k.down = true; try(k.name, k.object.hold); end
    keyLed(k);
    return true;
  end

  -- Delete held (Session): the next pad deletes its clip instead of launching it.
  function actions.setHeld(on)
    actions.held = (on and padMode == "clip" and actions.canDelete) and true or false;
    deleteLed();
  end
  function actions.deleteClip(col, row)
    try("Delete", function()
      local a = aperture();
      local globalCol = a.ToGlobalColumn(col);
      local ok, globalRow = pcall(function() return a.ToGlobalRow(row); end);
      if not ok or type(globalRow) ~= "number" then globalRow = a.OriginY.value + row; end
      local has = fn("clipMatrix", "HasClip");
      if has and not truthy(has(globalCol, globalRow)) then return; end
      mpc.clipMatrix.DeleteClip(globalCol, globalRow);
    end);
  end

  -- The Swing encoder, outside the scale page: the MPC's swing, a step a click. The MPC shows
  -- swing as 50-75 %; if the value turns out to be a share of 1, a step is a hundredth.
  function actions.swing(steps)
    local get, set = actions.getSwing, actions.setSwing;
    if not (get and set) or steps == 0 then return; end
    try("Swing", function()
      local v = get();
      if type(v) ~= "number" then return; end
      local percent = v > 1;
      v = v + (steps > 0 and 1 or -1) * (percent and 1 or 0.01);
      if percent then v = math.max(50, math.min(75, v)); else v = math.max(0, math.min(1, v)); end
      set(v);
      v = get();
      feedback(percent and string.format("swing %d%%", math.floor(v + 0.5)) or string.format("swing %.2f", v));
    end);
  end

  for _, k in ipairs(KEYS) do
    PRESS[k.cc] = function() if k.ok then k.press(); end end
  end

  -- Pads a sequence plays ---------------------------------------------------------------------
  --
  -- In the drum layout a pad is green while the playing sequence sounds it. The MPC tells a
  -- script nothing about the notes it plays. What a script can ask is how brightly the MPC
  -- lights one of its own pads (pads.LightBrightness, pads 1-64), and the MPC lights a pad
  -- brighter for as long as it sounds: 35 to 100 ms for a drum hit. Each question takes 2 to
  -- 3 ms, and the MPC's own screen waits meanwhile (a script runs on the thread that draws it).
  -- So only PLAYED_CALLS are asked every PLAYED_MS: up to PLAYED_HOT of them about the pads that
  -- lit in the last PLAYED_KEEP_MS, in turn, and the rest about the other pads, in turn (a pad
  -- that rests below PLAYED_SOUND has no sound: one of those is asked about every eighth time).
  -- Measured on the MPC Live III (2026-12-11), on a pattern of six pads: about five hits in six
  -- were seen once a pad's first hit had been, and the MPC's timers ran a third slower. So it
  -- runs only while the MPC plays and the drum layout shows, and `playbackLights = off` in
  -- settings.txt leaves it out.
  --
  -- A pad is "lit" when it is PLAYED_RISE brighter than the darkest it has been seen. A pad that
  -- stays lit for PLAYED_STUCK_MS wasn't hit: its resting light changed (a sound was put on it).
  local PLAYED_MS, PLAYED_CALLS, PLAYED_HOT = 25, 4, 3;
  local PLAYED_KEEP_MS, PLAYED_STUCK_MS, PLAYED_RISE, PLAYED_SOUND = 30000, 1500, 0.04, 0.1;
  local LIGHT_PADS = 64;
  local played = { base = {}, seen = {}, since = {}, hotAt = 0, coldAt = 0, silentAt = 0, turn = 0 };
  local function since(from, now) return (now - from) & 0xFFFFFFFF; end   -- timer.Now() wraps

  -- Nothing is known about the pads any more (another bank or track, or the looking stopped).
  function actions.forgetPlayed()
    for i in pairs(actions.sounding) do
      actions.sounding[i] = nil;
      if loaded and padMode == "drum" then updateDrumPad(i); end
    end
    played.base, played.seen, played.since, played.bank = {}, {}, {}, nil;
    played.hotAt, played.coldAt, played.silentAt = 0, 0, 0;
  end

  local function canLook()
    if played.can == nil then
      local ok, ask = pcall(function() return mpc.controlSurface.pads.LightBrightness; end);
      played.can = ok and ask ~= nil;
      if not played.can then log("pads: this MPC doesn't say how its pads are lit: the pads a sequence plays are not shown"); end
    end
    return played.can;
  end

  local function lookAt(i, bank, now)
    local ok, light = try("pads.LightBrightness", function()
      return mpc.controlSurface.pads.LightBrightness(bank * DRUM_PADS + i + 1);
    end);
    if not ok or type(light) ~= "number" then return; end
    if not played.base[i] or light < played.base[i] then played.base[i] = light; end
    local lit = light > played.base[i] + PLAYED_RISE;
    if not lit then
      played.since[i] = nil;
    else
      played.seen[i] = now;
      played.since[i] = played.since[i] or now;
      if since(played.since[i], now) > PLAYED_STUCK_MS then
        played.base[i], played.since[i], lit = light, nil, false;
      end
    end
    if lit ~= (actions.sounding[i] or false) then
      actions.sounding[i] = lit or nil;
      updateDrumPad(i);
    end
  end

  local function playedTick()
    local bank = nil;
    if actions.showPlayback and padMode == "drum" and canLook()
       and truthy(read("Playing", function() return mpc.sequencer.Playing.value; end)) then
      bank = math.tointeger(read("CurrentBank", function() return mpc.controlSurface.pads.CurrentBank.value; end) or -1);
      if bank and (bank < 0 or (bank + 1) * DRUM_PADS > LIGHT_PADS) then bank = nil; end
    end
    if bank ~= played.bank then actions.forgetPlayed(); played.bank = bank; end
    if not bank then return nil; end
    local now = push2.timer.Now();
    played.turn = played.turn + 1;
    local hot, cold, silent = {}, {}, {};
    for i = 0, DRUM_PADS - 1 do
      local base = played.base[i];
      if played.seen[i] and since(played.seen[i], now) < PLAYED_KEEP_MS then hot[#hot + 1] = i;
      elseif not base or base >= PLAYED_SOUND then cold[#cold + 1] = i;
      else silent[#silent + 1] = i; end
    end
    local calls = math.min(PLAYED_HOT, #hot);
    for _ = 1, calls do
      played.hotAt = played.hotAt % #hot + 1;
      lookAt(hot[played.hotAt], bank, now);
    end
    if #silent > 0 and played.turn % 8 == 0 then
      played.silentAt = played.silentAt % #silent + 1;
      lookAt(silent[played.silentAt], bank, now);
      calls = calls + 1;
    end
    for _ = 1, math.min(PLAYED_CALLS - calls, #cold) do
      played.coldAt = played.coldAt % #cold + 1;
      lookAt(cold[played.coldAt], bank, now);
    end
    return PLAYED_MS;
  end

  -- From HandleTimer: what is waiting on the timer here. Returns how soon to run again, or nil.
  function actions.tick()
    local soonest = nil;
    for _, ms in pairs({ chooserTick(), browserTick(), previewTick(), zoneTick(), targetTick(), playedTick() }) do
      soonest = soonest and math.min(soonest, ms) or ms;
    end
    return soonest;
  end
end
defineActions();

-----------------------------------------------------------------------------------------------
-- MPC entry points
-----------------------------------------------------------------------------------------------

function push2.HandleMIDINoteOn(channel, note, velocity)
  if not loaded then return; end
  if note < PAD_BASE or note >= PAD_BASE + PADS then return; end   -- an encoder's or the strip's touch
  if velocity == 0 then keys.touch(note - PAD_BASE, false); return; end   -- a release, as some send it
  if actions.busy() then return; end                                 -- please wait (see Load to zone)
  handlePad(note);
end

function push2.HandleMIDINoteOff(channel, note, velocity)
  if loaded and note >= PAD_BASE and note < PAD_BASE + PADS then keys.touch(note - PAD_BASE, false); end
end

function push2.HandleMIDICC(channel, cc, value)
  if not loaded then return; end
  -- Please wait (see Load to zone): only Shift and Select are followed, and releases.
  if value ~= 0 and cc ~= CC.shift and cc ~= CC.select and actions.busy() then return; end
  if cc >= CC.encoder and cc < CC.encoder + cols then
    local steps = encoderDelta(value);
    if not actions.turn(steps, true, cc - CC.encoder + 1) then handleEncoder(cc - CC.encoder, steps); end
  elseif cc == CC.masterEncoder then handleMasterEncoder(encoderDelta(value));
  elseif cc == CC.tempo then handleTempo(encoderDelta(value));
  elseif cc == CC.swing then
    -- The Swing encoder clicks, which suits a list: with the scale page open, a click is a scale.
    -- So does a menu's own list (a plugin, a preset). Otherwise it is the MPC's swing.
    local steps = encoderDelta(value);
    if actions.turn(steps) then
    elseif not keys.page then actions.swing(steps);
    elseif steps ~= 0 then
      keys.apply(function() keys.stepScale(steps > 0 and 1 or -1); end, "scale");
    end
  elseif cc == CC.shift then setShift(value > 0);
  elseif cc == CC.select then selectHeld = value > 0;
  elseif actions.button(cc, value > 0) then   -- a key that holds one of the MPC's buttons
  elseif cc == CC.delete then actions.setHeld(value > 0);
  elseif value == 0 then return;             -- a button release
  elseif actions.menu and cc >= CC.lower and cc < CC.lower + cols then actions.chooseLower(cc - CC.lower + 1);
  elseif actions.menu and cc >= CC.upper and cc < CC.upper + cols then actions.choose(cc - CC.upper + 1);
  elseif (cc == CC.up or cc == CC.down) and actions.turn(cc == CC.down and 1 or -1) then   -- its list
  elseif cc == CC.left and actions.menu and actions.menu.back then actions.menu.back();
  elseif cc == CC.right and actions.menu and actions.menu.forward then actions.menu.forward();
  elseif keys.page and cc >= CC.lower and cc < CC.lower + cols then keys.press("lower", cc - CC.lower);
  elseif keys.page and cc >= CC.upper and cc < CC.upper + cols then keys.press("upper", cc - CC.upper);
  elseif cc >= CC.lower and cc < CC.lower + cols then handleTrackButton(cc - CC.lower);
  elseif cc >= CC.scene and cc < CC.scene + rows then aperture().TriggerRow(rows - 1 - (cc - CC.scene));
  elseif cc >= CC.upper and cc < CC.upper + 7 then setEncoderMode(ENCODER_MODES[cc - CC.upper]);
  elseif PRESS[cc] then PRESS[cc]();
  end
end

-- Shortly after load: the first messages after a USB MIDI port opens can be lost, so the palette
-- and the real state are sent once the port has settled (the start-up flash shows until then).
-- The one timer a script has also paces the display: whichever of the two is waiting runs when
-- it fires.
local settleDelayMs = 1000;
local settlePending, timerArmed = false, false;

local function stopTimer()
  timerArmed = false;
  try("timer.Stop", function() push2.timer.Stop(); end);
end

-- Run HandleTimer in a moment: something that goes by the timer may have become due
-- (actions.tick finds out what, and keeps the timer going for as long as it is).
function actions.wake()
  if timerArmed or not loaded then return; end
  if try("timer.Start", function() push2.timer.Start(25); end) then timerArmed = true; end
end

-----------------------------------------------------------------------------------------------
-- Display
-----------------------------------------------------------------------------------------------

-- The Push's display is a USB device of its own, which a script can't reach. A helper program
-- on the MPC draws on it (controllers/push-2/helper). The script's part is to say what there is
-- to show, as JSON in three parts (tracks, values, status), a moment after anything changes.
-- Without the helper nobody reads it.
--
-- It goes out one of two ways, chosen at load:
--   a file   in the MPC's memory-only /tmp, holding the whole state, if mpc.filesystem can
--            write one. That object resolves names from the script's folder, which is on the
--            MPC's drive, so the file is addressed in /tmp both ways a path can leave that
--            folder. Nothing is ever written beside the script: that would wear the drive.
--   the log  otherwise: each changed part as a line "push2: @display <part> <json>", which
--            the helper follows in the journal.
--
-- The helper runs as a service of its own, started by push2-helper.sh beside this file. Nothing
-- on the MPC starts it when the MPC is switched on, so the script asks for it each time it
-- finds the Push (startHelper); the start script does nothing if the helper is running.
local backlight, flushDisplay, openDisplay, closeDisplay, startHelper;
do
  -- (Starting the helper has a block of its own, for the limit of 200 local variables again.)
  do
  local HELPER_START = "push2-helper.sh";
  local HELPER_LIB = "push2-helper.so";
  local helperSaid;                -- what was last logged about starting the helper
  local starter;                   -- the library's function, once it is loaded

  -- A script is given no os and no io library. The only other place they could be is
  -- package.loaded, the list of what the MPC software has loaded. On MPC OS 3.10.1 they are
  -- not there (seen on the MPC XL), so by itself a script can't run a program. An MPC OS that
  -- does offer them would be used as it is.
  local function loadedLibrary(name)
    local ok, lib = pcall(function() return package.loaded[name]; end);
    return ok and type(lib) == "table" and lib or nil;
  end
  local function shellQuote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'"; end

  -- What a script can do is load a library. push2-helper.so, beside this file, is ours
  -- (helper/starter/starter.c): its one function runs the start script beside it and does
  -- nothing else. It is loaded into the MPC software, once. Without the file (delete it to
  -- switch this off) the helper is started from a computer: the installer does that.
  -- Returns the function, or nil and why not.
  local function loadStarter()
    if starter then return starter; end
    local ok, fn, err = pcall(function() return package.loadlib(scriptFolder() .. HELPER_LIB, "push2_start"); end);
    if ok and type(fn) == "function" then starter = fn; return fn; end
    return nil, tostring(ok and err or fn);
  end

  -- Ask for the helper. The command returns at once (the "&"): the MPC software never waits
  -- for it, and what it starts is a service of systemd's, not a child of the MPC software.
  function startHelper()
    local command = "sh " .. shellQuote(scriptFolder() .. HELPER_START) .. " start >/dev/null 2>&1 &";
    local osLib, ioLib = loadedLibrary("os"), loadedLibrary("io");
    local said;
    if osLib and type(osLib.execute) == "function" then
      local ok, err = pcall(osLib.execute, command);
      said = ok and "asked for, through os.execute" or "not started: os.execute failed: " .. tostring(err);
    elseif ioLib and type(ioLib.popen) == "function" then
      local ok, pipe = pcall(ioLib.popen, command);
      if ok and pipe then pcall(function() pipe:close(); end); end
      said = (ok and pipe) and "asked for, through io.popen" or "not started: io.popen failed: " .. tostring(pipe);
    else
      local start, why = loadStarter();
      if start then
        local ok, err = pcall(start);
        said = ok and "asked for, through " .. HELPER_LIB or "not started: " .. HELPER_LIB .. " failed: " .. tostring(err);
      else
        local names = {};
        pcall(function() for k in pairs(package.loaded) do names[#names + 1] = tostring(k); end end);
        table.sort(names);
        said = "not started: this MPC gives a script no way to run a program (package.loaded has: " ..
          (#names > 0 and table.concat(names, " ") or "nothing") .. "; " .. HELPER_LIB .. ": " .. why ..
          "). The installer starts it";
      end
    end
    if said ~= helperSaid then helperSaid = said; log("display: helper " .. said); end
  end
  end

  local DISPLAY_FILES = { "/tmp/push2-display.json", "../../../../tmp/push2-display.json" };
  local DISPLAY_LOG = "the log";
  local DISPLAY_WRITERS = { "Write", "write", "WriteFile", "writeFile" };
  local DISPLAY_DELAY_MS = 40;
  local DISPLAY_OFF = '{"v":1,"alive":false}';
  local DISPLAY_PARTS = { "status", "tracks", "values" };
  local displayDirty = { tracks = true, values = true, status = true };
  local displayPart = {};          -- part -> its JSON as last built
  local displaySaid = {};          -- part -> its JSON as last sent to the log
  local displayWritten;            -- the file's contents as last written
  local displayWriter;             -- mpc.filesystem's write function, if it has one

  local function jsonString(s)
    s = tostring(s):gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()); end);
    return '"' .. s .. '"';
  end
  local function jsonNumber(x)
    if type(x) ~= "number" or x ~= x then return "null"; end
    return string.format("%.4f", x);
  end
  local function jsonBool(b) return b and "true" or "false"; end

  local function writeDisplayFile(path, text)
    local ok, result = pcall(displayWriter, path, text, "w");
    if not ok then return false, tostring(result); end
    if result == false then return false, "refused"; end
    return true;
  end

  -- What mpc.filesystem is on this MPC, for the journal: it exists, but on MPC OS 3.10.1 it has
  -- no member called Write, so this lists what it does have.
  local function describeFilesystem()
    local say = function(text) log("display: mpc.filesystem " .. text); end
    local ok, fs = pcall(function() return mpc.filesystem; end);
    if not ok then say("can't be read: " .. tostring(fs)); return; end
    say("is a " .. type(fs) .. ": " .. tostring(fs));
    local function list(label, t)
      if type(t) ~= "table" then return; end
      local names = {};
      pcall(function() for k, v in pairs(t) do names[#names + 1] = tostring(k) .. "=" .. type(v); end end);
      table.sort(names);
      say(label .. ": " .. (#names > 0 and table.concat(names, " ") or "(nothing)"));
    end
    list("members", fs);
    local _, meta = pcall(getmetatable, fs);
    list("metatable", meta);
    if type(meta) == "table" then list("metatable.__index", rawget(meta, "__index")); end
    local found = {};
    for _, name in ipairs({ "Write", "write", "WriteFile", "Read", "read", "Remove", "FileSizeMB", "Help", "help", "GetState" }) do
      local got, value = pcall(function() return fs[name]; end);
      found[#found + 1] = name .. "=" .. (got and type(value) or "(raises)");
    end
    say("by name: " .. table.concat(found, " "));
  end

  -- The Push keeps the display's backlight off until told: brightness 0-255 as 7 bits + 1 bit.
  function backlight(on)
    local level = on and 255 or 0;
    try("backlight", function()
      push2.midiOut.SendMIDISysex(string.char(0x00, 0x21, 0x1D, 0x01, 0x01, 0x08, level & 0x7F, level >> 7), port);
    end);
  end

  local function displayTracks()
    local current = currentTrackColumn();
    local out = {};
    for col = 0, cols - 1 do
      local ok, global, t = pcall(windowTrack, col);
      if ok and t then
        local _, name = pcall(function() return t.Name.value; end);
        local _, colour = pcall(function() return math.tointeger(t.Colour.value); end);
        out[#out + 1] = string.format('{"index":%d,"name":%s,"colour":"%06X","current":%s,"mute":%s,"solo":%s,"arm":%s}',
          global, jsonString(type(name) == "string" and name or ""), (math.type(colour) == "integer" and colour or 0) & 0xFFFFFF,
          jsonBool(col == current), jsonBool(trackFlag(t, "Mute")), jsonBool(trackFlag(t, "Solo")), jsonBool(trackFlag(t, "RecArm")));
      else
        out[#out + 1] = "null";
      end
    end
    return "[" .. table.concat(out, ",") .. "]";
  end

  -- What the eight encoders are on: knob positions 0-1 for a track parameter, or the Q-Links'
  -- own names and value texts.
  local function displayValues()
    local out = {};
    local shown = ENCODER_PROPERTY[encoderMode];
    for col = 0, cols - 1 do
      local item = "null";
      if shown then
        local ok, _, t = pcall(windowTrack, col);
        if ok and t then
          local read, position = pcall(readPosition, t[shown], shown == "Volume");
          if read then item = jsonNumber(position); end
        end
      else
        local ok, name, text = pcall(function()
          local q = mpc.controlSurface.qlinks[col];
          return q.TargetName.value, q.ValueString.value;
        end);
        if ok then item = '{"name":' .. jsonString(name or "") .. ',"text":' .. jsonString(text or "") .. "}"; end
      end
      out[#out + 1] = item;
    end
    return "[" .. table.concat(out, ",") .. "]";
  end

  -- The open menu, for the end of the status: what each upper button chooses.
  local function displayMenu()
    local menu = actions.menu;
    if not menu then return ""; end
    local items = {};
    for i = 1, cols do items[i] = menu.items[i] and jsonString(menu.items[i].label) or "null"; end
    local function strings(list)
      local out = {};
      for i, text in ipairs(list) do out[i] = jsonString(text); end
      return "[" .. table.concat(out, ",") .. "]";
    end
    local more = "";
    if menu.values then
      local ok, values = pcall(menu.values);
      if ok and type(values) == "table" then
        local out = {};
        for i = 1, cols do out[i] = values[i] and jsonString(values[i]) or "null"; end
        more = more .. ',"values":[' .. table.concat(out, ",") .. "]";
      end
    end
    local side = menu.side;
    if type(side) == "function" then
      local ok, lines = pcall(side);
      side = ok and type(lines) == "table" and lines or nil;
    end
    if side then more = more .. ',"side":' .. strings(side); end
    if menu.list then
      local ok, rows, at = pcall(menu.list);
      if ok and rows then more = more .. ',"list":{"rows":' .. strings(rows) .. ',"at":' .. math.tointeger(at) .. "}"; end
    end
    return ',"menu":{"title":' .. jsonString(menu.title) .. ',"hint":' .. jsonString(menu.hint)
        .. ',"items":[' .. table.concat(items, ",") .. "]" .. more .. "}";
  end
  local function displayStatus()
    local function get(fn) local ok, v = pcall(fn); if ok then return v; end return nil; end
    local scale, notes, before, after = keys.scaleInfo();
    -- For the helper's keyboard: the note of each pad from the bottom left (-1: none).
    local play = "";
    if padMode == "keys" and keys.route == "keyboard" and not actions.busy() then
      local list = {};
      for i = 0, PADS - 1 do list[i + 1] = keys.note(i) or -1; end
      play = ',"play":{"notes":[' .. table.concat(list, ",") .. "]}";
    end
    -- For the helper's naming of a drum pad that is hit: the MPC's pad bank (0 = A).
    if padMode == "drum" then
      local bank = math.tointeger(get(function() return mpc.controlSurface.pads.CurrentBank.value; end));
      if bank then play = play .. ',"bank":' .. bank; end
    end
    -- For the helper's list of a folder (see Browse): the folder asked for.
    local asked, folder = actions.browseAsked();
    if asked then play = play .. ',"browse":{"id":' .. math.tointeger(asked) .. ',"path":' .. jsonString(folder) .. "}"; end
    -- For the helper's reading of a pad's zones off the MPC's screen (see "Load to zone").
    local zones = actions.zonesAsked();
    if zones then play = play .. ',"zones":{"id":' .. math.tointeger(zones) .. "}"; end
    -- For the helper's part of Preview: a sample to put where the MPC's Browser plays it.
    local heard, path = actions.auditionAsked();
    if heard then play = play .. ',"audition":{"id":' .. math.tointeger(heard) .. ',"path":' .. jsonString(path) .. "}"; end
    -- Please wait: a box over the display while a load works the MPC's screen.
    local title, line = actions.waiting();
    if title then play = play .. ',"wait":{"title":' .. jsonString(title) .. ',"text":' .. jsonString(line) .. "}"; end
    return string.format('"theme":"%s","page":"%s","pads":"%s","row":"%s","encoders":"%s","keyBase":%d,"root":%d,' ..
                         '"layout":"%s","rows":"%s","scale":{"name":%s,"notes":[%s],"prev":%s,"next":%s},' ..
                         '"bpm":%s,"playing":%s,"recording":%s,"overdub":%s',
      theme.id, (actions.menu and "menu") or (keys.page and "scale") or (keys.board and "piano") or "mix", padMode, trackMode,
      encoderMode, keys.base(), keys.root,
      keys.layout, keys.rows, jsonString(scale), notes, jsonString(before), jsonString(after),
      jsonNumber(get(function() return mpc.project.BPM.value; end)),
      jsonBool(truthy(get(function() return mpc.sequencer.Playing.value; end))),
      jsonBool(truthy(get(function() return mpc.sequencer.RecordState.value; end))),
      jsonBool(truthy(get(function() return mpc.sequencer.OverdubState.value; end)))) .. play .. displayMenu();
  end

  local DISPLAY_BUILD = { tracks = displayTracks, values = displayValues, status = displayStatus };
  function flushDisplay()
    if not (displayFile and loaded) then return; end
    for _, part in ipairs(DISPLAY_PARTS) do
      if displayDirty[part] or not displayPart[part] then
        displayDirty[part] = false;
        local ok, text = try("display " .. part, DISPLAY_BUILD[part]);
        if ok then displayPart[part] = text; end
      end
    end
    if displayFile == DISPLAY_LOG then
      for _, part in ipairs(DISPLAY_PARTS) do
        local text = displayPart[part];
        if text and text ~= displaySaid[part] then
          displaySaid[part] = text;
          log("@display " .. part .. " " .. text);
        end
      end
      return;
    end
    local text = '{"v":1,"alive":true,' .. (displayPart.status or "") .. ',"tracks":' .. (displayPart.tracks or "[]") ..
                 ',"values":' .. (displayPart.values or "[]") .. "}";
    if text == displayWritten then return; end
    local ok, why = writeDisplayFile(displayFile, text);
    report("display write", ok, why);
    if ok then displayWritten = text; end
  end

  -- Something on the display changed: write it out shortly, so that a burst of changes (a window
  -- move, an encoder being turned) costs one write.
  markDisplay = function(part)
    if not displayFile then return; end
    displayDirty[part] = true;
    if timerArmed or not loaded then return; end
    if try("timer.Start", function() push2.timer.Start(DISPLAY_DELAY_MS); end) then timerArmed = true; end
  end

  -- At load: choose how the state goes out.
  function openDisplay()
    displayFile, displayWritten, displayWriter = nil, nil, nil;
    displayPart, displaySaid = {}, {};
    displayDirty = { tracks = true, values = true, status = true };
    local why = "mpc.filesystem has no write function";
    for _, name in ipairs(DISPLAY_WRITERS) do
      local ok, writer = pcall(function() return mpc.filesystem[name]; end);
      if ok and writer ~= nil then displayWriter = writer; break; end
    end
    if displayWriter then
      for _, path in ipairs(DISPLAY_FILES) do
        local ok, reason = writeDisplayFile(path, DISPLAY_OFF);
        if ok then displayFile = path; break; end
        why = reason;
      end
    end
    if displayFile then
      log("display: state goes to " .. displayFile);
    else
      displayFile = DISPLAY_LOG;
      log("display: state goes to the log (" .. why .. ")");
      describeFilesystem();
    end
  end

  function closeDisplay()
    if not displayFile then return; end
    if displayFile == DISPLAY_LOG then log("@display off");
    else writeDisplayFile(displayFile, DISPLAY_OFF); end
    backlight(false);
    displayFile, displayWritten = nil, nil;
  end
end

function push2.HandleTimer()
  stopTimer();
  if not loaded then return; end
  if settlePending then
    settlePending = false;
    sendPalette();
    if displayFile then backlight(true); end
    repaintAll();
  end
  local again = actions.tick();      -- before the display: what it changes is drawn at once
  flushDisplay();
  if again and not timerArmed then try("timer.Start", function() push2.timer.Start(again); end); end
end

-- Undo what OnLoad set up after the clip-workflow check. Only runs if that set-up happened.
local function teardown()
  if not loaded then return; end
  actions.endPreview();                                -- a sample being previewed goes off its pad
  closeDisplay();
  loaded = false;
  shownOrigin = nil;
  clearListeners();
  clearMixerListeners();
  leavePadMode();                                      -- pads back on the script before unrouting
  if encoderMode == "qlink" then setQLinkFine(false); routeEncoders(false); end
  routeSurface(false);
  try("clipMatrixAperture.Hide", function() aperture().Hide(); end);
end

function push2.OnLoad()
  -- Loading again without an unload in between starts from scratch.
  stopTimer();
  teardown();

  -- Start-up signal: all pads white for settleDelayMs, then the real state (HandleTimer).
  fillPads(DEFAULT_WHITE);

  local ok, clipWorkflow = try("mpc.features.UseClipWorkflow", function() return mpc.features.UseClipWorkflow.value; end);
  if not ok or not clipWorkflow then
    fillPads(DEFAULT_RED);   -- red pads = loaded, but no clip matrix to show
    if ok then log("clip workflow not available on this MPC"); end
    return;
  end

  shiftHeld, selectHeld = false, false;
  padMode, layoutOverride, trackMode, encoderMode = "clip", nil, "select", "volume";
  keys.page, keys.board = false, false;
  actions.reset();
  keys.route, keys.routeSaid = nil, nil;
  loadSettings();   -- again at every plug-in: an edited settings.txt applies without a restart
  loaded = true;

  local a = aperture();
  a.SetColumns(cols);
  a.SetRows(rows);
  a.SetFollowsTUI(false);
  a.SetFollowsTUIActiveMatrix(false);
  a.ActiveMatrix.value = "Normal";
  a.SetLabel("Push 2");
  a.MoveToColumn(0);
  a.MoveToRow(0);
  try("clipMatrixAperture.Show", function() a.Show(); end);

  actions.resolve();
  routeSurface(true);
  openDisplay();
  startHelper();
  registerListeners();
  registerMixerListeners();
  -- The first real paint happens in HandleTimer. If the timer cannot be started, paint now.
  settlePending = true;
  if try("timer.Start", function() push2.timer.Start(settleDelayMs); end) then
    timerArmed = true;
  else
    settlePending = false;
    sendPalette();
    if displayFile then backlight(true); end
    repaintAll();
    flushDisplay();
  end
  log("ready");
end

function push2.OnUnload()
  stopTimer();
  local wasLoaded = loaded;
  teardown();      -- listeners first, so nothing repaints after the LEDs go dark
  -- Dark: the script's own black once its palette is on the Push, else palette entry 0.
  local black = paletteSent and C.off or 0;
  fillPads(black);
  if wasLoaded then
    ccCache = {};
    for _, cc in ipairs(surfaceCCs) do push2.midiOut.SendMIDICC(0, cc, black, port); end
    for _, cc in ipairs(actions.ccs) do push2.midiOut.SendMIDICC(0, cc, black, port); end
    push2.midiOut.SendMIDICC(0, CC.tapTempo, black, port);
  end
end

-- Runs when the MPC reads this file, before any Push is attached: proves the file was found and
-- accepted (folder location and checksum are right), independently of the port-name match.
log("script file loaded");
loadSettings();
