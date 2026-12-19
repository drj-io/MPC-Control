-----------------------------------------------------------------------------------------------
-- niJam.lua: Native Instruments Maschine JAM on the MPC.
--
-- The JAM is not a MIDI device by itself. Its helper (jam-helper, beside this file, started by
-- jam-helper.so) talks to it over USB and is its MIDI port: "Maschine JAM Control" brings the
-- JAM's buttons, strips and encoder here, "Maschine JAM Lights" takes this script's lights back
-- as sysex, and "JAM Keys" is a keyboard the helper plays itself (scales, strummed chords). The
-- MIDI is described in docs/protocol-ni-jam.md and controllers/ni-jam/helper/midimap.go.
--
--   8x8 pads          the clip launcher (or drum pads, keys, LOCK's snapshots)
--   scene 1-8         launch a row (keys / NOTES: the scale; LOCK: how long a morph takes)
--   group A-H         select a track; with MUTE / SOLO held: mute / solo it
--   SELECT/DUPLICATE/CLEAR held + pad   select / copy (pad to pad) / delete a clip
--   arrows            move the 8x8 window (Shift: by 8); keys and NOTES: octave and root;
--                     on the MPC's Browser: its cursor. Page ◀ ▶ move the window by 8 columns
--   PAD MODE          drum pads; Shift + PAD MODE: keys in a scale
--   strips            LEVEL volume, Shift+LEVEL pan, AUX sends, CONTROL Q-Links, MACRO the
--                     current track, PERFORM the MPC's touch strip, NOTES strummed chords
--   LOCK              64 mixer snapshots: Shift + pad keeps one, a pad recalls it (morphing over
--                     the time the scene buttons choose), a held pad + strip 1 morphs by hand
--   encoder           the MPC's data dial; with TEMPO / SWING / MST / GRP held: tempo / swing /
--                     master volume / track volume. A press is the dial's press
--   transport         PLAY, Shift+PLAY from the start, REC, Shift+REC overdub, Shift+◀ metronome,
--                     Shift+▶ loop, TEMPO alone taps the tempo, GRID quantise, AUTO automation
--   SONG / STEP / BROWSE   the MPC's Clip Matrix / Step Sequencer / Browser screens
-----------------------------------------------------------------------------------------------

local deviceName = "niJam";   -- must match the file name; the MPC exposes the table niJam
local VERSION = "1.0";
local LIGHTS = 0;             -- the output= line of niJam.ini, counted from 0
local COLS, ROWS = 8, 8;

-- What the helper sends (helper/midimap.go). Channel 0 unless said.
local M = {
  PAD = 22,                    -- pads: notes 22-85, from the top left, row by row
  SCENE = 0, GROUP = 8,        -- channel 1: scene buttons notes 0-7, group buttons 8-15
  ENCODER = 86,                -- relative: 1-63 clockwise, 65-127 anticlockwise
  STRIP = 8, STRIP2 = 16,      -- a finger's place on strip 1-8, 0-127 from the bottom
  TOUCH = 50, TOUCH2 = 70,     -- 127 when a finger lands, 0 when it lifts
};
local CC = {
  SONG = 30, STEP = 31, PADMODE = 32, NOTEREPEAT = 33, UP = 40, DOWN = 41, LEFT = 42, RIGHT = 43,
  BROWSE = 44, PERFORM = 45, NOTES = 46, LOCK = 47, TUNE = 48, SWING = 49, MST = 60, GRP = 61,
  SELECT = 80, SHIFT = 81, ENCPUSH = 87, MACRO = 90, LEVEL = 91, AUX = 92, CLEAR = 95,
  DUPLICATE = 96, CONTROL = 97, AUTO = 98, PAGERIGHT = 104, PAGELEFT = 107, PLAY = 108, REC = 109,
  TEMPO = 110, SOLO = 111, MUTE = 112, GRID = 113,
};
local BUTTON = {};             -- CC -> name
for name, cc in pairs(CC) do BUTTON[cc] = name; end

-- The single-colour lights (report 0x80) and the colour lights (report 0x81).
local MONO = {
  SONG = 0, STEP = 1, PADMODE = 2, CLEAR = 3, DUPLICATE = 4, UP = 5, LEFT = 6, RIGHT = 7, DOWN = 8,
  NOTEREPEAT = 9, MST = 10, GRP = 11, BROWSE = 16, MACRO = 17, LEVEL = 18, AUX = 19, CONTROL = 20,
  AUTO = 21, PERFORM = 22, NOTES = 23, LOCK = 24, TUNE = 25, SWING = 26, SHIFT = 27, PLAY = 28,
  REC = 29, PAGELEFT = 30, PAGERIGHT = 31, TEMPO = 32, GRID = 33, SOLO = 34, MUTE = 35, SELECT = 36,
};
local RGB_SCENE, RGB_PAD, RGB_GROUP, RGB_COUNT, MONO_COUNT, STRIP_LEDS = 0, 8, 72, 80, 53, 11;

-- The helper's sysex (midimap.go): 7D 4A 4D <command> <data>.
local SYSEX = string.char(0x7D, 0x4A, 0x4D);
local CMD = { RGB = 1, STRIP = 2, MONO = 3, ANIM = 4, PART = 5, TEMPO = 6, VELOCITY = 0x10,
              KEYS = 0x11, STRUM = 0x12, FOLLOW = 0x13, SAVE = 0x20, FORGET = 0x21, HELLO = 0x30, METER = 0x31 };
local ANIM = { solid = 0, pulse = 1, blink = 2, flash = 3, breath = 4 };
local FOLLOW = { none = 0, bar = 1, dot = 2, centre = 3 };
local NO_NOTE = 127;

-- The JAM's colours: hue << 2 | level (level 0 dim, 1 darker, 2 full, 3 full and paler).
local HUE = { red = 1, orange = 2, lightOrange = 3, warmYellow = 4, yellow = 5, lime = 6, green = 7,
              mint = 8, cyan = 9, turquoise = 10, blue = 11, plum = 12, violet = 13, purple = 14,
              magenta = 15, fuchsia = 16, white = 17 };
local function colour(hue, level) return (hue << 2) | (level or 2); end
local function dimmed(c, level) if c < 4 then return 0; end return (c & ~3) | level; end
-- How each hue looks at full (cabl's table), to pick the nearest for an MPC colour.
local HUE_RGB = { 0xFF0000, 0xFF2000, 0xFF6000, 0xFFE000, 0x60FF00, 0x48FF00, 0x00FF00, 0x00FF30,
                  0x00FFE2, 0x0060FF, 0x0000FF, 0x2800FF, 0x6800FF, 0xFF0080, 0xFF0040, 0xFF0010 };

-- Clip states (as the APC mini mk2 script has them).
local S = { NoSlot = 0, Empty = 1, Ready = 2, WillPlay = 3, Playing = 4, WillStopPlaying = 5,
            WillRecord = 6, Recording = 7, WillStopRecording = 8,
            WillOverdub = 9, Overdubbing = 10, WillStopOverdubbing = 11 };

local SCALES = {
  { name = "Major", notes = { 0, 2, 4, 5, 7, 9, 11 } },
  { name = "Minor", notes = { 0, 2, 3, 5, 7, 8, 10 } },
  { name = "Dorian", notes = { 0, 2, 3, 5, 7, 9, 10 } },
  { name = "Mixolydian", notes = { 0, 2, 4, 5, 7, 9, 10 } },
  { name = "Harmonic minor", notes = { 0, 2, 3, 5, 7, 8, 11 } },
  { name = "Major pentatonic", notes = { 0, 2, 4, 7, 9 } },
  { name = "Minor pentatonic", notes = { 0, 3, 5, 7, 10 } },
  { name = "Chromatic", notes = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } },
};
local ROOTS = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
-- LOCK: how long a recall takes, by scene button: 0 at once, else beats.
local MORPH_BEATS = { 0, 1, 4, 8, 16, 32, 0, 0 };

-- Everything that changes. One table, so the main chunk keeps few local variables (Lua 5.4
-- allows 200, and the MPC refuses a script with more).
local st = {
  loaded = false,
  held = {},                 -- button name -> true while down
  turned = false,            -- the encoder turned while TEMPO was down (so it wasn't a tap)
  padMode = "clip",          -- "clip" | "drum" | "keys" | "lock"
  lastPadMode = "clip",      -- what LOCK goes back to
  stripMode = "volume",      -- "volume" | "pan" | "send" | "control" | "macro" | "perform" | "notes"
  sendIndex = 1,
  qlinkBank = 0,
  velocity = 100,
  root = 0, scale = 1, octave = 0,
  heldPads = {},             -- pad -> true while down (keys: lit white)
  duplicateFrom = nil,       -- DUPLICATE: the first pad
  touch = {},                -- strip -> { pos, start, value } of the first finger
  fine = {},                 -- strip -> true while a second finger is down
  snaps = {},                -- slot -> { { track =, volume =, pan =, sends = {}, mute =, solo = }, ... }
  lockPad = nil,             -- LOCK: the pad held, { slot, from, used }
  morph = nil,               -- a morph under way: { from, to, start, ms }
  morphBeats = 0,
  recalled = nil,            -- the slot last recalled
  playStart = nil,           -- timer.Now() when playing began, for the meters
  meter = { -1, -1 },
  lights = { rgb = {}, anim = {}, strip = {}, mono = {} },
  dirty = {},                -- "rgb" / "anim" / "strip" / "mono" -> true when to be sent
  sent = {},                 -- the same, as last sent (strings)
  stripTakeover = "jump",
  buttonOn = 127, buttonDim = 12,
};

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

local function log(msg) pcall(function() print(deviceName .. ": " .. tostring(msg)); end); end

local failuresLogged = {};
local function report(label, ok, ...)
  if not ok and not failuresLogged[label] then
    failuresLogged[label] = true;
    log(label .. " failed: " .. tostring((...)));
  end
  return ok, ...;
end
local function try(label, fn) return report(label, pcall(fn)); end

local function scriptFolder()
  local ok, source = pcall(function() return debug.getinfo(1, "S").source; end);
  local folder = ok and type(source) == "string" and source:match("^@(.*/)[^/]*$");
  return folder or "/nvme/MPC Documents/Devices/Maschine JAM/";
end

-- A property's value as a boolean: the MPC's are sometimes numbers, where 0 means off.
local function truthy(v) return v ~= nil and v ~= false and v ~= 0; end
local function clamp01(x) return math.max(0, math.min(1, x)); end

-- settings.txt, beside this file, read as Lua (see the APC mini mk2 script): lines like
--     stripTakeover = relative
--     buttonDim = 20
local function loadSettings()
  local env = setmetatable({}, { __index = function(_, name) return name; end });
  local ok, chunk, err = pcall(loadfile, scriptFolder() .. "settings.txt", "t", env);
  local note;
  if ok and chunk then
    local ran, runError = pcall(chunk);
    if not ran then note = "settings.txt not understood: " .. tostring(runError); end
  elseif ok and not tostring(err):find("cannot open", 1, true) then
    note = "settings.txt not understood: " .. tostring(err);
  end
  local takeover = rawget(env, "stripTakeover");
  st.stripTakeover = (takeover == "relative") and "relative" or "jump";
  local function level(name, default)
    local v = tonumber(rawget(env, name));
    return v and math.max(0, math.min(127, math.floor(v))) or default;
  end
  st.buttonOn, st.buttonDim = level("buttonOn", 127), level("buttonDim", 12);
  log("settings: strips " .. st.stripTakeover .. ", buttons " .. st.buttonDim .. "/" .. st.buttonOn ..
      (note and (" (" .. note .. ")") or ""));
end

-- The nearest JAM hue to an MPC colour (0xAARRGGBB). No colour: white.
local hueCache = {};
local function hueOf(argb)
  local rgb = (argb or 0) & 0xFFFFFF;
  if rgb == 0 then return HUE.white; end
  if hueCache[rgb] then return hueCache[rgb]; end
  local r, g, b = (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF;
  local top, low = math.max(r, g, b), math.min(r, g, b);
  local best = HUE.white;
  if top - low > 40 then                   -- grey and white stay white
    r, g, b = r * 255 // top, g * 255 // top, b * 255 // top;
    local bestDistance;
    for hue, p in ipairs(HUE_RGB) do
      local d = 2 * (r - ((p >> 16) & 0xFF)) ^ 2 + 4 * (g - ((p >> 8) & 0xFF)) ^ 2 + 3 * (b - (p & 0xFF)) ^ 2;
      if not bestDistance or d < bestDistance then best, bestDistance = hue, d; end
    end
  end
  hueCache[rgb] = best;
  return best;
end

-----------------------------------------------------------------------------------------------
-- The lights: kept here, sent to the helper as whole frames, at most one of each kind a tick
-----------------------------------------------------------------------------------------------

local function sysex(cmd, data)
  niJam.midiOut.SendMIDISysex(SYSEX .. string.char(cmd) .. (data or ""), LIGHTS);
end

local function bytes(list, n)
  local t = {};
  for i = 0, n - 1 do t[i + 1] = math.max(0, math.min(127, math.floor(list[i] or 0))); end
  return string.char(table.unpack(t));
end

local function setRgb(i, value, anim)
  local L = st.lights;
  if L.rgb[i] ~= value then L.rgb[i] = value; st.dirty.rgb = true; end
  anim = anim or ANIM.solid;
  if (L.anim[i] or 0) ~= anim then L.anim[i] = anim; st.dirty.anim = true; end
end
local function setStrip(i, value)
  if st.lights.strip[i] ~= value then st.lights.strip[i] = value; st.dirty.strip = true; end
end
local function setMono(name, on)
  local i, v = MONO[name], 0;
  if on == true then v = st.buttonOn; elseif on == "dim" then v = st.buttonDim; end
  if i and st.lights.mono[i] ~= v then st.lights.mono[i] = v; st.dirty.mono = true; end
end

local function flush()
  local L = st.lights;
  for _, part in ipairs({ { "anim", CMD.ANIM, L.anim, RGB_COUNT }, { "rgb", CMD.RGB, L.rgb, RGB_COUNT },
                          { "strip", CMD.STRIP, L.strip, 8 * STRIP_LEDS }, { "mono", CMD.MONO, L.mono, MONO_COUNT } }) do
    local key, cmd, list, n = part[1], part[2], part[3], part[4];
    if st.dirty[key] then
      st.dirty[key] = false;
      local data = bytes(list, n);
      if st.sent[key] ~= data then st.sent[key] = data; sysex(cmd, data); end
    end
  end
end

-----------------------------------------------------------------------------------------------
-- The MPC
-----------------------------------------------------------------------------------------------

local function aperture() return niJam.clipMatrixAperture; end
local function clip(col, row) return aperture().clipProperties[col][row]; end
local function trackCount()
  local ok, n = pcall(function() return mpc.tracks.normalTracks.Count.value; end);
  return ok and n or 0;
end
-- The global index and object of the track under window column 0-7, or nil.
local function windowTrack(col)
  local global = aperture().ToGlobalColumn(col);
  if global == nil or global < 0 or global >= trackCount() then return nil; end
  return global, mpc.tracks.normalTracks[global];
end
local function trackByIndex(i)
  if i == nil or i < 0 or i >= trackCount() then return nil; end
  return mpc.tracks.normalTracks[i];
end
local function currentTrackColumn()
  local ok, col = try("currentTrack.Index", function()
    local index = mpc.tracks.currentTrack.Index.value;
    if index >= trackCount() then return nil; end
    return aperture().ToLocalColumn(index);
  end);
  if ok and col and col >= 0 then return col; end
  return nil;
end
-- The current track as a track object (with Volume, Pan, Send1-4), or nil.
local function currentTrackObject()
  local ok, index = pcall(function() return mpc.tracks.currentTrack.Index.value; end);
  if not ok then return nil; end
  return trackByIndex(index);
end
local function master() return mpc.tracks.masterTracks[0]; end
local function bpm()
  local ok, v = pcall(function() return mpc.project.BPM.value; end);
  return (ok and type(v) == "number" and v > 0) and v or 120;
end
local function now() return niJam.timer.Now(); end
local function since(t) return (now() - t) & 0xFFFFFFFF; end

-- A track's mixer value as a strip position 0..1: volume is the position squared (the MPC's
-- fader law, as the APC mini mk2 script found); pan and sends are the position itself.
local function readPosition(track, name)
  local ok, v = pcall(function() return track[name].value; end);
  if not ok or type(v) ~= "number" then return nil; end
  if name == "Volume" then v = math.sqrt(math.max(0, v)); end
  return clamp01(v);
end
local function writePosition(track, name, p)
  p = clamp01(p);
  try("write " .. name, function() track[name].value = (name == "Volume") and p * p or p; end);
end

-----------------------------------------------------------------------------------------------
-- Pads
-----------------------------------------------------------------------------------------------

local function padIndex(col, row) return row * COLS + col; end          -- 0-63, top left first
local function padPlace(i) return i % COLS, i // COLS; end

-- Drum mode: MPC pad k (0-15) is in the JAM's bottom-left 4x4, pad 1 at the bottom left.
local function drumPad(k) return (ROWS - 1 - k // 4) * COLS + k % 4; end
local DRUM_OF = {};
for k = 0, 15 do DRUM_OF[drumPad(k)] = k; end
-- The velocity picker is the top-right 4x4, softest at its bottom left.
local function velocityAt(i)
  local col, row = padPlace(i);
  if col < 4 or row > 3 then return nil; end
  local step = (3 - row) * 4 + (col - 4);
  return math.floor(8 + step * 119 / 15 + 0.5);
end
-- Pad banks A-H in the top-left 4x4's lower two rows.
local function bankAt(i)
  local col, row = padPlace(i);
  if col > 3 then return nil; end
  if row == 3 then return col; elseif row == 2 then return 4 + col; end
  return nil;
end

local function clipLight(state, argb)
  local hue = hueOf(argb);
  if state == S.NoSlot or state == S.Empty or state == nil then return 0, ANIM.solid;
  elseif state == S.Ready then return colour(hue, 1), ANIM.solid;
  elseif state == S.WillPlay then return colour(hue, 2), ANIM.blink;
  elseif state == S.Playing then return colour(hue, 2), ANIM.pulse;
  elseif state == S.WillStopPlaying then return colour(hue, 2), ANIM.flash;
  elseif state == S.WillRecord then return colour(HUE.red, 2), ANIM.blink;
  elseif state == S.Recording then return colour(HUE.red, 2), ANIM.pulse;
  elseif state == S.WillStopRecording then return colour(HUE.red, 2), ANIM.flash;
  elseif state == S.WillOverdub then return colour(HUE.orange, 2), ANIM.blink;
  elseif state == S.Overdubbing then return colour(HUE.orange, 2), ANIM.pulse;
  elseif state == S.WillStopOverdubbing then return colour(HUE.orange, 2), ANIM.flash;
  end
  return 0, ANIM.solid;
end

local function paintClip(col, row)
  if st.padMode ~= "clip" then return; end
  local c = clip(col, row);
  local i = padIndex(col, row);
  if st.duplicateFrom == i then setRgb(RGB_PAD + i, colour(HUE.white, 3), ANIM.blink); return; end
  setRgb(RGB_PAD + i, clipLight(c.State.value, c.Colour.value));
end

local function currentHue()
  local ok, argb = pcall(function() return mpc.tracks.currentTrack.Colour.value; end);
  return hueOf(ok and argb or 0);
end

local function scaleNotes() return SCALES[st.scale].notes; end
-- The note of a step through the scale (0 the root of the keys' lowest octave).
local function scaleNote(step)
  local notes = scaleNotes();
  return 36 + st.root + 12 * st.octave + 12 * (step // #notes) + notes[step % #notes + 1];
end
-- Keys: the bottom row starts on the root; each row up is a fourth (three steps of a
-- seven-note scale; five semitones for chromatic).
local function keyNote(i)
  local col, row = padPlace(i);
  local up = ROWS - 1 - row;
  local notes = scaleNotes();
  local rowStep = (#notes == 12) and 5 or 3;
  local n = scaleNote(up * rowStep + col);
  return (n >= 0 and n <= 126) and n or nil;
end

local function paintPad(i)
  local col, row = padPlace(i);
  local mode = st.padMode;
  if mode == "clip" then paintClip(col, row); return; end
  if mode == "drum" then
    local k = DRUM_OF[i];
    if k then
      local ok, argb = try("pad.Colour", function() return mpc.controlSurface.pads[k].Colour.value; end);
      local rgb = ok and ((argb or 0) & 0xFFFFFF) or 0;
      local c = rgb == 0 and colour(HUE.white, 0) or colour(hueOf(argb), 2);
      if st.heldPads[i] then c = colour(HUE.white, 3); end
      setRgb(RGB_PAD + i, c);
      return;
    end
    local v = velocityAt(i);
    if v then
      local chosen = math.abs(v - st.velocity) < 4;
      setRgb(RGB_PAD + i, chosen and colour(HUE.white, 3) or colour(HUE.lightOrange, v > st.velocity and 0 or 1));
      return;
    end
    local bank = bankAt(i);
    if bank then
      local ok, current = pcall(function() return mpc.controlSurface.pads.CurrentBank.value; end);
      setRgb(RGB_PAD + i, (ok and current == bank) and colour(HUE.blue, 3) or colour(HUE.blue, 0));
      return;
    end
    setRgb(RGB_PAD + i, 0);
    return;
  end
  if mode == "keys" then
    local n = keyNote(i);
    local c = 0;
    if n then c = ((n - st.root) % 12 == 0) and colour(currentHue(), 2) or colour(HUE.white, 0); end
    if st.heldPads[i] and n then c = colour(HUE.white, 3); end
    setRgb(RGB_PAD + i, c);
    return;
  end
  if mode == "lock" then
    local slot = i;
    local c = 0;
    if st.snaps[slot] then c = colour(HUE.white, 1); end
    if st.recalled == slot then c = colour(HUE.white, 3); end
    if st.lockPad and st.lockPad.slot == slot then c = colour(HUE.yellow, 2); end
    setRgb(RGB_PAD + i, c, (st.morph and st.morph.slot == slot) and ANIM.blink or ANIM.solid);
  end
end

local function paintPads() for i = 0, 63 do paintPad(i); end end

-----------------------------------------------------------------------------------------------
-- Scene buttons, group buttons, strips, buttons, meters
-----------------------------------------------------------------------------------------------

local function paintScene(row)
  local mode = st.padMode;
  -- LOCK's morph times come first: the strips can be in NOTES while the pads are in LOCK.
  if mode == "lock" then
    local beats = MORPH_BEATS[row + 1];
    local chosen = st.morphBeats == beats and (row < 6);
    setRgb(RGB_SCENE + row, row < 6 and (chosen and colour(HUE.yellow, 3) or colour(HUE.yellow, 0)) or 0);
    return;
  end
  if mode == "keys" or st.stripMode == "notes" then
    setRgb(RGB_SCENE + row, (st.scale == row + 1) and colour(HUE.white, 3) or colour(HUE.white, 0));
    return;
  end
  local ok, s = try("sceneProperties.State", function() return aperture().sceneProperties[row].State.value; end);
  if not ok or s == nil or s <= S.Empty then setRgb(RGB_SCENE + row, 0); return; end
  if s == S.Playing then setRgb(RGB_SCENE + row, colour(HUE.green, 2), ANIM.pulse);
  elseif s == S.WillPlay or s == S.WillStopPlaying then setRgb(RGB_SCENE + row, colour(HUE.green, 2), ANIM.blink);
  else setRgb(RGB_SCENE + row, colour(HUE.white, 0)); end
end
local function paintScenes() for row = 0, ROWS - 1 do paintScene(row); end end

local function paintGroups()
  local current = currentTrackColumn();
  for col = 0, COLS - 1 do
    local _, t = windowTrack(col);
    local c, anim = 0, ANIM.solid;
    if t then
      local hue = hueOf(t.Colour and t.Colour.value);
      local mute, solo = truthy(t.Mute and t.Mute.value), truthy(t.Solo and t.Solo.value);
      if st.held.SOLO then c = solo and colour(HUE.yellow, 3) or colour(hue, 0);
      elseif st.held.MUTE then c = mute and colour(hue, 0) or colour(hue, 2);
      else
        c = colour(hue, mute and 0 or 2);
        if col == current then c = colour(hue, 3); end
        if solo then anim = ANIM.breath; end
      end
    end
    setRgb(RGB_GROUP + col, c, anim);
  end
end

-- What strip s does in a mode drawn by this script: the track, the property, how to draw it.
local function stripTarget(s)
  local mode = st.stripMode;
  if mode == "volume" or mode == "pan" or mode == "send" then
    local _, t = windowTrack(s);
    if not t then return nil; end
    local name = (mode == "volume" and "Volume") or (mode == "pan" and "Pan") or ("Send" .. st.sendIndex);
    return t, name, hueOf(t.Colour and t.Colour.value);
  end
  if mode == "macro" then
    local current = currentTrackObject();
    if not current then return nil; end
    if s == 0 then return current, "Volume", HUE.white;
    elseif s == 1 then return current, "Pan", HUE.white;
    elseif s <= 5 then return current, "Send" .. (s - 1), HUE.cyan;
    elseif s == 6 then return master(), "Volume", HUE.orange;
    else return "swing", "Swing", HUE.lime; end
  end
  return nil;
end

local function swingPosition()
  local ok, v = pcall(function() return mpc.sequencer.quantiser.GetSwing(); end);
  if not ok or type(v) ~= "number" then return nil; end
  return clamp01((v - 50) / 25);
end

local function paintStrip(s)
  local mode = st.stripMode;
  if mode == "control" or mode == "perform" or mode == "notes" then
    for k = 0, STRIP_LEDS - 1 do setStrip(s * STRIP_LEDS + k, 0); end   -- the helper draws these
    return;
  end
  local track, name, hue = stripTarget(s);
  local p;
  if track == "swing" then p = swingPosition(); elseif track then p = readPosition(track, name); end
  local centred = name == "Pan";
  local lit = p and math.floor(p * STRIP_LEDS + 0.5) or -1;
  local mid = (STRIP_LEDS - 1) // 2;
  local at = p and math.min(STRIP_LEDS - 1, math.floor(p * (STRIP_LEDS - 1) + 0.5)) or -1;
  for k = 0, STRIP_LEDS - 1 do
    local c = 0;
    if p then
      c = colour(hue, 0);
      if centred then
        if (k >= at and k <= mid) or (k <= at and k >= mid) then c = colour(hue, 2); end
      elseif k < lit then
        c = colour(hue, 2);
      end
    end
    setStrip(s * STRIP_LEDS + k, c);
  end
end
local function paintStrips() for s = 0, 7 do paintStrip(s); end end

local function paintButtons()
  local mode, held = st.stripMode, st.held;
  setMono("SHIFT", held.SHIFT == true);
  for _, name in ipairs({ "SELECT", "SOLO", "MUTE", "DUPLICATE", "CLEAR", "NOTEREPEAT", "TEMPO", "SWING", "MST", "GRP" }) do
    setMono(name, held[name] == true or "dim");
  end
  setMono("LEVEL", (mode == "volume" or mode == "pan") or "dim");
  setMono("AUX", mode == "send" or "dim");
  setMono("CONTROL", mode == "control" or "dim");
  setMono("MACRO", mode == "macro" or "dim");
  setMono("PERFORM", mode == "perform" or "dim");
  setMono("NOTES", mode == "notes" or "dim");
  setMono("LOCK", st.padMode == "lock" or "dim");
  setMono("PADMODE", (st.padMode == "drum" or st.padMode == "keys") or "dim");
  local seq = mpc.sequencer;
  local playing = truthy(select(2, pcall(function() return seq.Playing.value; end)));
  local rec = truthy(select(2, pcall(function() return seq.RecordState.value; end)))
           or truthy(select(2, pcall(function() return seq.OverdubState.value; end)));
  setMono("PLAY", playing or "dim");
  setMono("REC", rec or "dim");
  if held.SHIFT then
    setMono("PAGELEFT", truthy(select(2, pcall(function() return seq.MetronomeEnabled.value; end))) or "dim");
    setMono("PAGERIGHT", truthy(select(2, pcall(function() return seq.Loop.value; end))) or "dim");
  elseif mode == "control" then
    setMono("PAGELEFT", st.qlinkBank == 0 or "dim");
    setMono("PAGERIGHT", st.qlinkBank == 1 or "dim");
  else
    local a = aperture();
    setMono("PAGELEFT", truthy(select(2, pcall(function() return a.CanMoveLeft.value; end))) and "dim" or false);
    setMono("PAGERIGHT", truthy(select(2, pcall(function() return a.CanMoveRight.value; end))) and "dim" or false);
  end
  local a = aperture();
  if st.padMode == "keys" then
    for _, name in ipairs({ "UP", "DOWN", "LEFT", "RIGHT" }) do setMono(name, "dim"); end
  else
    for name, prop in pairs({ UP = "CanMoveUp", DOWN = "CanMoveDown", LEFT = "CanMoveLeft", RIGHT = "CanMoveRight" }) do
      setMono(name, truthy(select(2, pcall(function() return a[prop].value; end))) and "dim" or false);
    end
  end
  local okMode, screen = pcall(function() return mpc.engineMode.CurrentMode.value; end);
  screen = okMode and screen or "";
  setMono("BROWSE", screen == "Browser" or "dim");
  setMono("SONG", screen == "Clip Matrix" or "dim");
  setMono("STEP", screen == "Step Sequencer" or "dim");
  local okAuto, automation = pcall(function() return mpc.project.GlobalAutomationFilterType.value; end);
  setMono("AUTO", (okAuto and automation ~= "Off") or "dim");
  local okQ, q = pcall(function() return mpc.sequencer.quantiser.Enabled.value; end);
  setMono("GRID", (okQ and truthy(q)) or "dim");
  setMono("TUNE", "dim");
end

local function sendMeters(left, right)
  left, right = math.max(0, math.min(8, left)), math.max(0, math.min(8, right));
  if st.meter[1] ~= left or st.meter[2] ~= right then
    st.meter = { left, right };
    sysex(CMD.METER, string.char(left, right));
  end
end

-- The meters: the beat and the bar while playing, a morph's progress, or the current track's
-- and the master's volume.
local function paintMeters()
  if st.morph then
    local p = math.min(1, since(st.morph.start) / math.max(1, st.morph.ms));
    sendMeters(math.floor(p * 8 + 0.5), math.floor(p * 8 + 0.5));
    return;
  end
  if st.playStart then
    local beats = since(st.playStart) * bpm() / 60000;
    sendMeters(2 * (math.floor(beats) % 4) + 2, math.floor(beats / 4) % 8 + 1);
    return;
  end
  local current = currentTrackObject();
  local cur = current and readPosition(current, "Volume") or 0;
  local main = readPosition(master(), "Volume") or 0;
  sendMeters(math.floor(cur * 8 + 0.5), math.floor(main * 8 + 0.5));
end

-----------------------------------------------------------------------------------------------
-- What the helper plays and follows: keys, strum strips, strips it lights itself
-----------------------------------------------------------------------------------------------

local function sendKeys()
  if st.padMode ~= "keys" then sysex(CMD.KEYS, string.char(0)); return; end
  local notes = {};
  for i = 0, 63 do notes[i] = keyNote(i) or NO_NOTE; end
  sysex(CMD.KEYS, string.char(1, 0) .. bytes(notes, 64));
end

local function sendStrum()
  if st.stripMode ~= "notes" then sysex(CMD.STRUM, string.char(0)); return; end
  local notes, at = {}, 0;
  for s = 0, 7 do
    for _, step in ipairs({ 0, 2, 4, 7, 9, 11 }) do
      local n = scaleNote(s + step);
      notes[at] = (n >= 0 and n <= 126) and n or NO_NOTE;
      at = at + 1;
    end
  end
  sysex(CMD.STRUM, string.char(1, 0, st.velocity, colour(currentHue(), 2)) .. bytes(notes, 48));
end

-- A Q-Link's value, 0-127, or nil when the MPC doesn't say.
local function qlinkLevel(i)
  local ok, v = pcall(function() return mpc.controlSurface.qlinks[i].GetValue(); end);
  if ok and type(v) == "number" then return math.floor(clamp01(v) * 127 + 0.5); end
  return nil;
end

-- The strips the helper lights itself, from the finger (it's quicker): CONTROL's bars, and
-- PERFORM's dot on strip 1. 4 bytes a strip: style, colour, level known (0/1), level.
local function sendFollow()
  local out = {};
  local mode = st.stripMode;
  for s = 0, 7 do
    local style, c, level = FOLLOW.none, 0, nil;
    if mode == "control" then
      style, c, level = FOLLOW.bar, colour(HUE.cyan, 2), qlinkLevel(st.qlinkBank * 8 + s);
    elseif mode == "perform" and s == 0 then
      style, c = FOLLOW.dot, colour(HUE.magenta, 2);
    end
    out[#out + 1] = string.char(style, c, level and 1 or 0, level or 0);
  end
  sysex(CMD.FOLLOW, table.concat(out));
end

-----------------------------------------------------------------------------------------------
-- Routing: which notes and CCs come to the script, which go straight to the MPC
-----------------------------------------------------------------------------------------------

local function mapScript(kind, channel, number, on)
  local m = niJam.mappings.script;
  try("route " .. kind, function()
    if kind == "note" then
      if on then m.AddNoteToScript(channel, number); else m.RemoveNoteToScript(channel, number); end
    else
      if on then m.AddCCToScript(channel, number); else m.RemoveCCToScript(channel, number); end
    end
  end);
end

local function routeSurface(on)
  for i = 0, 63 do mapScript("note", 0, M.PAD + i, on); end
  for i = 0, 7 do
    mapScript("note", 1, M.SCENE + i, on);
    mapScript("note", 1, M.GROUP + i, on);
    mapScript("cc", 0, M.STRIP + i, on);
    mapScript("cc", 0, M.STRIP2 + i, on);
    mapScript("cc", 0, M.TOUCH + i, on);
    mapScript("cc", 0, M.TOUCH2 + i, on);
  end
  for _, cc in pairs(CC) do mapScript("cc", 0, cc, on); end
  mapScript("cc", 0, M.ENCODER, on);
end

-- CONTROL: the strips' places go straight to the Q-Links (smooth, and the MPC shows them).
local qlinksMapped = false;
local function routeQLinks(on)
  local q = niJam.mappings.controlSurface and niJam.mappings.controlSurface.qlinks;
  if not q then return; end
  if qlinksMapped then
    for s = 0, 7 do
      try("RemoveAbsoluteCCToQLink", function() q.RemoveAbsoluteCCToQLink(0, M.STRIP + s); end);
      mapScript("cc", 0, M.STRIP + s, true);
    end
    qlinksMapped = false;
  end
  if on then
    for s = 0, 7 do
      mapScript("cc", 0, M.STRIP + s, false);
      try("AddAbsoluteCCToQLink", function() q.AddAbsoluteCCToQLink(0, M.STRIP + s, st.qlinkBank * 8 + s); end);
    end
    qlinksMapped = true;
  end
end

-- Drum mode: the 16 pads go straight to the MPC's pads.
local drumsMapped = false;
local function routeDrums(on)
  local m = niJam.mappings;
  if on == drumsMapped then return; end
  for k = 0, 15 do
    local note = M.PAD + drumPad(k);
    if on then
      mapScript("note", 0, note, false);
      try("AddNoteToMpcPad", function() m.pads.AddNoteToMpcPad(0, note, k); end);
    else
      try("RemoveNoteToMpcPad", function() m.pads.RemoveNoteToMpcPad(0, note); end);
      mapScript("note", 0, note, true);
    end
  end
  drumsMapped = on;
end

-----------------------------------------------------------------------------------------------
-- Listeners
-----------------------------------------------------------------------------------------------

local KEY = deviceName;
local MIX_KEY = deviceName .. "/mix";
local DRUM_KEY = deviceName .. "/drum";
local listened = {};          -- { property, key } to stop listening to at unload
local function listen(label, get, fn, key)
  key = key or KEY;
  local ok, p = pcall(get);
  if not ok or p == nil then return; end
  if (try(label .. ":listen", function() p:listen(fn, key); end)) then listened[#listened + 1] = { p, key }; end
end
local function stopListening(key)
  local keep = {};
  for _, l in ipairs(listened) do
    if l[2] == key then pcall(function() l[1]:stopListening(key); end); else keep[#keep + 1] = l; end
  end
  listened = keep;
end

local function repaintAll()
  st.sent = {};
  st.dirty = { rgb = true, anim = true, strip = true, mono = true };
  paintPads(); paintScenes(); paintGroups(); paintStrips(); paintButtons();
end

local registerMixer;
local function windowMoved()
  registerMixer();
  paintPads(); paintGroups(); paintStrips(); paintButtons();
end

-- The eight tracks under the window: their colour, mute, solo and mixer values.
function registerMixer()
  stopListening(MIX_KEY);
  for col = 0, COLS - 1 do
    local _, t = windowTrack(col);
    if t then
      local function changed() paintGroups(); paintStrip(col); end
      for _, name in ipairs({ "Colour", "Mute", "Solo", "Volume", "Pan", "Send1", "Send2", "Send3", "Send4" }) do
        listen("track." .. name, function() return t[name]; end, changed, MIX_KEY);
      end
    end
  end
end

local function registerListeners()
  for col = 0, COLS - 1 do
    for row = 0, ROWS - 1 do
      local c = clip(col, row);
      local function changed() paintClip(col, row); end
      listen("clip.State", function() return c.State; end, changed);
      listen("clip.Colour", function() return c.Colour; end, changed);
    end
  end
  for row = 0, ROWS - 1 do
    listen("scene.State", function() return aperture().sceneProperties[row].State; end, function() paintScene(row); end);
  end
  local function trackChanged()
    paintGroups();
    if st.padMode == "keys" then paintPads(); end
    if st.stripMode == "macro" then paintStrips(); end
    if st.stripMode == "notes" then sendStrum(); end
  end
  listen("currentTrack.Name", function() return mpc.tracks.currentTrack.Name; end, trackChanged);
  listen("currentTrack.Index", function() return mpc.tracks.currentTrack.Index; end, trackChanged);
  listen("normalTracks.Count", function() return mpc.tracks.normalTracks.Count; end, windowMoved);
  listen("OriginX", function() return aperture().OriginX; end, windowMoved);
  listen("OriginY", function() return aperture().OriginY; end, windowMoved);
  local seq = mpc.sequencer;
  listen("Playing", function() return seq.Playing; end, function()
    st.playStart = truthy(seq.Playing.value) and now() or nil;
    paintButtons();
  end);
  for _, name in ipairs({ "RecordState", "OverdubState", "MetronomeEnabled", "Loop" }) do
    listen(name, function() return seq[name]; end, paintButtons);
  end
  listen("quantiser.Enabled", function() return seq.quantiser.Enabled; end, paintButtons);
  listen("BPM", function() return mpc.project.BPM; end, function()
    local tempo = math.floor(bpm() * 100 + 0.5);
    sysex(CMD.TEMPO, string.char((tempo >> 14) & 0x7F, (tempo >> 7) & 0x7F, tempo & 0x7F));
  end);
  listen("GlobalAutomationFilterType", function() return mpc.project.GlobalAutomationFilterType; end, paintButtons);
  listen("CurrentMode", function() return mpc.engineMode.CurrentMode; end, paintButtons);
end

local function registerDrumListeners(on)
  stopListening(DRUM_KEY);
  if not on then return; end
  for k = 0, 15 do
    listen("pad.Colour", function() return mpc.controlSurface.pads[k].Colour; end, function() paintPad(drumPad(k)); end, DRUM_KEY);
  end
  listen("pads.CurrentBank", function() return mpc.controlSurface.pads.CurrentBank; end, paintPads, DRUM_KEY);
end

-----------------------------------------------------------------------------------------------
-- Modes
-----------------------------------------------------------------------------------------------

local function setPadMode(mode)
  if mode == st.padMode then return; end
  local was = st.padMode;
  if was ~= "lock" then st.lastPadMode = was; end
  st.padMode = mode;
  st.heldPads, st.duplicateFrom, st.lockPad = {}, nil, nil;
  routeDrums(mode == "drum");
  registerDrumListeners(mode == "drum");
  if mode == "keys" or was == "keys" then sendKeys(); end
  log("pads: " .. mode .. (mode == "keys" and (" (" .. ROOTS[st.root + 1] .. " " .. SCALES[st.scale].name .. ")") or ""));
  paintPads(); paintScenes(); paintButtons();
end

local function setStripMode(mode)
  local was = st.stripMode;
  st.stripMode = mode;
  st.touch, st.fine = {}, {};
  routeQLinks(mode == "control");
  if mode == "notes" or was == "notes" then sendStrum(); end
  sendFollow();
  log("strips: " .. mode .. (mode == "send" and (" " .. st.sendIndex) or "")
      .. (mode == "control" and (" (Q-Links " .. (st.qlinkBank * 8 + 1) .. "-" .. (st.qlinkBank * 8 + 8) .. ")") or ""));
  paintStrips(); paintScenes(); paintButtons();
end

local function setScale(scale, root, octave)
  st.scale, st.root, st.octave = scale or st.scale, root or st.root, math.max(-2, math.min(4, octave or st.octave));
  try("ShowTUIFeedback", function()
    mpc.ui.ShowTUIFeedback("JAM: " .. ROOTS[st.root + 1] .. " " .. SCALES[st.scale].name .. ", octave " .. (st.octave + 1));
  end);
  if st.padMode == "keys" then sendKeys(); paintPads(); end
  if st.stripMode == "notes" then sendStrum(); end
  paintScenes();
end

-----------------------------------------------------------------------------------------------
-- LOCK: snapshots of the mix, and morphing between them
-----------------------------------------------------------------------------------------------

local SENDS = { "Send1", "Send2", "Send3", "Send4" };

-- The mix of the eight tracks under the window.
local function capture()
  local snap = {};
  for col = 0, COLS - 1 do
    local global, t = windowTrack(col);
    if t then
      local entry = { track = global, volume = readPosition(t, "Volume") or 0, pan = readPosition(t, "Pan") or 0.5,
                      sends = {}, mute = truthy(t.Mute.value), solo = truthy(t.Solo.value) };
      for i, name in ipairs(SENDS) do entry.sends[i] = readPosition(t, name) or 0; end
      snap[#snap + 1] = entry;
    end
  end
  return snap;
end

local function fourteen(x)
  local v = math.floor(clamp01(x) * 16383 + 0.5);
  return string.char((v >> 7) & 0x7F, v & 0x7F);
end

local function saveSnapshot(slot, snap)
  local parts = { string.char(slot) };
  for _, e in ipairs(snap) do
    parts[#parts + 1] = string.char((e.track >> 7) & 0x7F, e.track & 0x7F) .. fourteen(e.volume) .. fourteen(e.pan)
      .. fourteen(e.sends[1]) .. fourteen(e.sends[2]) .. fourteen(e.sends[3]) .. fourteen(e.sends[4])
      .. string.char((e.mute and 1 or 0) | (e.solo and 2 or 0));
  end
  sysex(CMD.SAVE, table.concat(parts));
end

local function loadSnapshots()
  st.snaps = {};
  local ok, chunk = pcall(loadfile, scriptFolder() .. "snapshots.txt", "t", {});
  if not ok or not chunk then return; end
  local ran, snaps = pcall(chunk);
  if not ran or type(snaps) ~= "table" then log("snapshots.txt not understood"); return; end
  local n = 0;
  for slot, snap in pairs(snaps) do
    if math.type(slot) == "integer" and slot >= 0 and slot < 64 and type(snap) == "table" then
      local clean = {};
      for _, e in ipairs(snap) do
        if type(e) == "table" and math.type(e.track) == "integer" then
          local sends = type(e.sends) == "table" and e.sends or {};
          clean[#clean + 1] = { track = e.track, volume = tonumber(e.volume) or 0, pan = tonumber(e.pan) or 0.5,
                                sends = { tonumber(sends[1]) or 0, tonumber(sends[2]) or 0, tonumber(sends[3]) or 0, tonumber(sends[4]) or 0 },
                                mute = e.mute == true, solo = e.solo == true };
        end
      end
      if #clean > 0 then st.snaps[slot] = clean; n = n + 1; end
    end
  end
  log("LOCK: " .. n .. " snapshot(s) from snapshots.txt");
end

-- Set the tracks a part of the way (0..1) from one mix to another. Mute and solo change at the
-- end; a track in only one of the two is left alone.
local function blend(from, to, amount)
  local start = {};
  for _, e in ipairs(from) do start[e.track] = e; end
  for _, e in ipairs(to) do
    local t, a = trackByIndex(e.track), start[e.track];
    if t and a then
      local function mix(x, y) return x + (y - x) * amount; end
      writePosition(t, "Volume", mix(a.volume, e.volume));
      writePosition(t, "Pan", mix(a.pan, e.pan));
      for i, name in ipairs(SENDS) do writePosition(t, name, mix(a.sends[i], e.sends[i])); end
      if amount >= 1 then
        if truthy(t.Mute.value) ~= e.mute then try("SetMute", function() t.SetMute(e.mute); end); end
        if truthy(t.Solo.value) ~= e.solo then try("SetSolo", function() t.SetSolo(e.solo); end); end
      end
    end
  end
end

-- The mix as it is now, of the tracks a snapshot has.
local function mixNow(snap)
  local now = {};
  for _, e in ipairs(snap) do
    local t = trackByIndex(e.track);
    if t then
      local entry = { track = e.track, volume = readPosition(t, "Volume") or 0, pan = readPosition(t, "Pan") or 0.5, sends = {} };
      for i, name in ipairs(SENDS) do entry.sends[i] = readPosition(t, name) or 0; end
      now[#now + 1] = entry;
    end
  end
  return now;
end

local function recall(slot)
  local to = st.snaps[slot];
  if not to then return; end
  local beats = st.morphBeats;
  local from = mixNow(to);
  st.recalled = slot;
  if beats == 0 then
    blend(from, to, 1);
    st.morph = nil;
  else
    st.morph = { from = from, to = to, start = now(), ms = beats * 60000 / bpm(), slot = slot };
  end
  log("LOCK: recall " .. (slot + 1) .. (beats > 0 and (" over " .. beats .. " beats") or ""));
  paintPads();
end

local function stepMorph()
  local m = st.morph;
  if not m then return; end
  local p = math.min(1, since(m.start) / math.max(1, m.ms));
  blend(m.from, m.to, p);
  if p >= 1 then st.morph = nil; paintPads(); end
end

local function lockPad(i, down)
  if down then
    if st.held.SHIFT then
      st.snaps[i] = capture();
      saveSnapshot(i, st.snaps[i]);
      st.recalled = i;
      log("LOCK: kept snapshot " .. (i + 1) .. " (" .. #st.snaps[i] .. " tracks)");
    elseif st.held.CLEAR then
      if st.snaps[i] then st.snaps[i] = nil; sysex(CMD.FORGET, string.char(i)); log("LOCK: forgot " .. (i + 1)); end
    elseif st.snaps[i] then
      st.morph = nil;
      st.lockPad = { slot = i, from = mixNow(st.snaps[i]), used = false };
    end
  elseif st.lockPad and st.lockPad.slot == i then
    local used = st.lockPad.used;
    st.lockPad = nil;
    if not used then recall(i); end
  end
  paintPads();
end

-----------------------------------------------------------------------------------------------
-- Handlers
-----------------------------------------------------------------------------------------------

local function moveWindow(dx, dy)
  local a = aperture();
  if dx < 0 then a.MoveLeft(-dx); elseif dx > 0 then a.MoveRight(dx); end
  if dy < 0 then a.MoveUp(-dy); elseif dy > 0 then a.MoveDown(dy); end
  windowMoved();
end

local function clipPad(i)
  local col, row = padPlace(i);
  local a, held = aperture(), st.held;
  if held.CLEAR then
    try("DeleteClip", function() mpc.clipMatrix.DeleteClip(a.ToGlobalColumn(col), a.ToGlobalRow(row)); end);
  elseif held.DUPLICATE then
    if not st.duplicateFrom then
      st.duplicateFrom = i;
    else
      local fc, fr = padPlace(st.duplicateFrom);
      try("CopyClip", function()
        mpc.clipMatrix.CopyClip(a.ToGlobalColumn(fc), a.ToGlobalRow(fr), a.ToGlobalColumn(col), a.ToGlobalRow(row));
      end);
      local from = st.duplicateFrom;
      st.duplicateFrom = nil;
      paintPad(from);
    end
    paintPad(i);
  elseif held.MUTE or held.SOLO then
    local _, t = windowTrack(col);
    if t then
      if held.MUTE then try("SetMute", function() t.SetMute(not truthy(t.Mute.value)); end);
      else try("SetSolo", function() t.SetSolo(not truthy(t.Solo.value)); end); end
    end
  else
    a.SelectClip(col, row);
    if not (held.SELECT or held.SHIFT) then a.TriggerClip(col, row); end
  end
end

local function handlePad(i, down)
  local mode = st.padMode;
  if mode == "lock" then lockPad(i, down); return; end
  if mode == "keys" then
    st.heldPads[i] = down or nil;
    paintPad(i);
    return;
  end
  if mode == "drum" then
    if not down then return; end
    local v = velocityAt(i);
    if v then
      st.velocity = v;
      sysex(CMD.VELOCITY, string.char(v));
      if st.stripMode == "notes" then sendStrum(); end
      paintPads();
      return;
    end
    local bank = bankAt(i);
    if bank then try("CurrentBank", function() mpc.controlSurface.pads.CurrentBank.value = bank; end); paintPads(); end
    return;
  end
  if down then clipPad(i); end
end

local function handleScene(row)
  if st.padMode == "lock" then                  -- before NOTES: as paintScene
    if row < 6 then st.morphBeats = MORPH_BEATS[row + 1]; paintScenes(); end
    return;
  end
  if st.padMode == "keys" or st.stripMode == "notes" then setScale(row + 1); return; end
  if st.held.SHIFT then
    if row == ROWS - 1 then try("StopAllClips", function() mpc.clipMatrix.StopAllClips(); end);
    else try("SelectRow", function() mpc.clipMatrix.SelectRow(aperture().ToGlobalRow(row)); end); end
    return;
  end
  aperture().TriggerRow(row);
end

local function handleGroup(col)
  local held = st.held;
  local _, t = windowTrack(col);
  if held.MUTE then
    if t then try("SetMute", function() t.SetMute(not truthy(t.Mute.value)); end); end
  elseif held.SOLO then
    if t then try("SetSolo", function() t.SetSolo(not truthy(t.Solo.value)); end); end
  elseif held.SHIFT or held.CLEAR then
    try("StopClipsOnTrack", function() aperture().StopClipsOnTrack(col); end);
  else
    aperture().SelectTrack(col);
  end
  paintGroups();
end

-- A finger on a strip, in a mode this script draws: the value follows the finger (stripTakeover
-- jump), or moves by as much as the finger does (relative); with a second finger down, by an
-- eighth as much, for fine changes.
local function stripMoved(s, value)
  local pos = value / 127;
  if st.padMode == "lock" and st.lockPad and s == 0 then
    st.lockPad.used = true;
    blend(st.lockPad.from, st.snaps[st.lockPad.slot], pos);
    if pos >= 1 then st.recalled = st.lockPad.slot; end
    return;
  end
  if st.stripMode == "perform" then
    if s == 0 then try("touchStrip.Move", function() mpc.controlSurface.touchStrip.Move(pos); end); end
    return;
  end
  local track, name = stripTarget(s);
  if not track then return; end
  local touch = st.touch[s];
  local current;
  if track == "swing" then current = swingPosition(); else current = readPosition(track, name); end
  if current == nil then return; end
  local target = pos;
  if touch and (st.fine[s] or st.stripTakeover == "relative") then
    if touch.pos == nil then touch.pos, touch.value = pos, current; end
    local scale = st.fine[s] and 0.125 or 1;
    target = touch.value + (pos - touch.pos) * scale;
  end
  if track == "swing" then
    try("SetSwing", function() mpc.sequencer.quantiser.SetSwing(math.floor(50 + clamp01(target) * 25 + 0.5)); end);
  else
    writePosition(track, name, target);
  end
  paintStrip(s);
end

local function stripTouched(s, on, second)
  if second then
    st.fine[s] = on or nil;
    if st.touch[s] then st.touch[s].pos = nil; end   -- start fine (or coarse) from here
    return;
  end
  if on then st.touch[s] = {}; else st.touch[s] = nil; end
  if st.stripMode == "perform" and s == 0 then
    try("touchStrip." .. (on and "Hold" or "Release"), function()
      if on then mpc.controlSurface.touchStrip.Hold(); else mpc.controlSurface.touchStrip.Release(); end
    end);
  end
end

local function turnEncoder(delta)
  local held = st.held;
  if held.TEMPO then
    st.turned = true;
    local tempo = bpm() + delta * (held.SHIFT and 0.1 or 1);
    try("BPM", function() mpc.project.BPM.value = math.max(30, math.min(300, tempo)); end);
  elseif held.SWING then
    local ok, v = pcall(function() return mpc.sequencer.quantiser.GetSwing(); end);
    if ok and type(v) == "number" then
      try("SetSwing", function() mpc.sequencer.quantiser.SetSwing(math.max(50, math.min(75, math.floor(v + delta)))); end);
    end
  elseif held.MST or held.GRP then
    local t = held.MST and master() or currentTrackObject();
    local p = t and readPosition(t, "Volume");
    if p then writePosition(t, "Volume", p + delta * (held.SHIFT and 0.002 or 0.01)); end
    paintStrips();
  else
    try("dataDial.Twist", function() mpc.controlSurface.dataDial.Twist(delta); end);
  end
end

local function screen()
  local ok, s = pcall(function() return mpc.engineMode.CurrentMode.value; end);
  return ok and s or "";
end
local function toggleScreen(name)
  local target = (screen() == name) and "Main Mode" or name;
  try("RequestModeChange", function() mpc.engineMode.RequestModeChange(target); end);
  paintButtons();
end

local function arrow(name)
  local step = st.held.SHIFT and 8 or 1;
  if screen() == "Browser" then
    local id = ({ UP = "cursorUp", DOWN = "cursorDown", LEFT = "cursorLeft", RIGHT = "cursorRight" })[name];
    try(id .. ".Press", function() mpc.controlSurface[id].Press(); end);
  elseif st.padMode == "keys" or st.stripMode == "notes" then
    if name == "UP" then setScale(nil, nil, st.octave + 1);
    elseif name == "DOWN" then setScale(nil, nil, st.octave - 1);
    elseif name == "LEFT" then setScale(nil, (st.root + 11) % 12);
    else setScale(nil, (st.root + 1) % 12); end
  else
    local dx = (name == "LEFT" and -step) or (name == "RIGHT" and step) or 0;
    local dy = (name == "UP" and -step) or (name == "DOWN" and step) or 0;
    moveWindow(dx, dy);
  end
end

-- A button went down.
local PRESS = {
  PLAY = function() if st.held.SHIFT then mpc.sequencer.TogglePlayStart(); else mpc.sequencer.TogglePlay(); end end,
  REC = function() if st.held.SHIFT then mpc.sequencer.Overdub(); else mpc.sequencer.Record(); end end,
  PAGELEFT = function()
    if st.held.SHIFT then
      try("metronome", function() mpc.sequencer.MetronomeEnabled.value = not truthy(mpc.sequencer.MetronomeEnabled.value); end);
    elseif st.stripMode == "control" then st.qlinkBank = 0; setStripMode("control");
    else moveWindow(-8, 0); end
  end,
  PAGERIGHT = function()
    if st.held.SHIFT then
      try("loop", function() mpc.sequencer.Loop.value = not truthy(mpc.sequencer.Loop.value); end);
    elseif st.stripMode == "control" then st.qlinkBank = 1; setStripMode("control");
    else moveWindow(8, 0); end
  end,
  UP = function() arrow("UP"); end, DOWN = function() arrow("DOWN"); end,
  LEFT = function() arrow("LEFT"); end, RIGHT = function() arrow("RIGHT"); end,
  PADMODE = function()
    if st.held.SHIFT then setPadMode(st.padMode == "keys" and "clip" or "keys");
    else setPadMode(st.padMode == "drum" and "clip" or "drum"); end
  end,
  LOCK = function() setPadMode(st.padMode == "lock" and st.lastPadMode or "lock"); end,
  LEVEL = function() setStripMode(st.held.SHIFT and "pan" or "volume"); end,
  AUX = function()
    if st.held.SHIFT then st.sendIndex = 2;
    elseif st.stripMode == "send" then st.sendIndex = st.sendIndex % 4 + 1;
    else st.sendIndex = 1; end
    setStripMode("send");
  end,
  CONTROL = function() setStripMode("control"); end,
  MACRO = function() setStripMode("macro"); end,
  PERFORM = function() setStripMode("perform"); end,
  NOTES = function() setStripMode(st.stripMode == "notes" and "volume" or "notes"); end,
  NOTEREPEAT = function() try("noteRepeat.Hold", function() mpc.controlSurface.noteRepeat.Hold(); end); end,
  TEMPO = function() st.turned = false; end,
  AUTO = function() try("automation", function() mpc.project.AdvanceGlobalAutomationFilterType(); end); end,
  GRID = function()
    try("quantise", function() local q = mpc.sequencer.quantiser; q.Enabled.value = not truthy(q.Enabled.value); end);
  end,
  TUNE = function() try("tune.Press", function() mpc.controlSurface.tune.Press(); end); end,
  SONG = function() toggleScreen("Clip Matrix"); end,
  STEP = function() toggleScreen("Step Sequencer"); end,
  BROWSE = function() toggleScreen("Browser"); end,
  ENCPUSH = function() try("dataDial.Press", function() mpc.controlSurface.dataDial.Press(); end); end,
  MUTE = function() paintGroups(); end, SOLO = function() paintGroups(); end,
  DUPLICATE = function() st.duplicateFrom = nil; end,
};
-- A button came up.
local RELEASE = {
  NOTEREPEAT = function() try("noteRepeat.Release", function() mpc.controlSurface.noteRepeat.Release(); end); end,
  TEMPO = function()
    if not st.turned then try("tapTempo.Press", function() mpc.controlSurface.tapTempo.Press(); end); end
  end,
  MUTE = function() paintGroups(); end, SOLO = function() paintGroups(); end,
  DUPLICATE = function()
    local from = st.duplicateFrom;
    st.duplicateFrom = nil;
    if from then paintPad(from); end
  end,
};

local function button(name, down)
  st.held[name] = down or nil;
  local fn = (down and PRESS or RELEASE)[name];
  if fn then try(name, fn); end
  paintButtons();
end

-----------------------------------------------------------------------------------------------
-- MPC entry points
-----------------------------------------------------------------------------------------------

function niJam.HandleMIDINoteOn(channel, note, velocity)
  if not st.loaded then return; end
  if velocity == 0 then return niJam.HandleMIDINoteOff(channel, note, velocity); end
  if channel == 0 and note >= M.PAD and note < M.PAD + 64 then handlePad(note - M.PAD, true);
  elseif channel == 1 and note >= M.SCENE and note < M.SCENE + 8 then handleScene(note - M.SCENE);
  elseif channel == 1 and note >= M.GROUP and note < M.GROUP + 8 then handleGroup(note - M.GROUP);
  end
end

function niJam.HandleMIDINoteOff(channel, note, velocity)
  if not st.loaded then return; end
  if channel == 0 and note >= M.PAD and note < M.PAD + 64 then handlePad(note - M.PAD, false); end
end

function niJam.HandleMIDICC(channel, cc, value)
  if not st.loaded then return; end
  if cc == M.ENCODER then
    local delta = value < 64 and value or value - 128;
    if delta ~= 0 then turnEncoder(delta); end
  elseif cc >= M.STRIP and cc < M.STRIP + 8 then stripMoved(cc - M.STRIP, value);
  elseif cc >= M.TOUCH and cc < M.TOUCH + 8 then stripTouched(cc - M.TOUCH, value > 0, false);
  elseif cc >= M.TOUCH2 and cc < M.TOUCH2 + 8 then stripTouched(cc - M.TOUCH2, value > 0, true);
  elseif cc >= M.STRIP2 and cc < M.STRIP2 + 8 then -- the second finger's place: its landing is enough
  elseif BUTTON[cc] then button(BUTTON[cc], value > 0);
  end
end

local TICK_MS = 20;
local ticks = 0;
function niJam.HandleTimer()
  if not st.loaded then return; end
  ticks = ticks + 1;
  stepMorph();
  -- MACRO's tracks (the current one, the master) have no listeners: look at them now and then.
  if st.stripMode == "macro" and ticks % 10 == 0 then paintStrips(); end
  paintMeters();
  flush();
end

local function teardown()
  if not st.loaded then return; end
  st.loaded = false;
  try("timer.Stop", function() niJam.timer.Stop(); end);
  for _, l in ipairs(listened) do pcall(function() l[1]:stopListening(l[2]); end); end
  listened = {};
  if st.held.NOTEREPEAT then try("noteRepeat.Release", function() mpc.controlSurface.noteRepeat.Release(); end); end
  if st.touch[0] and st.stripMode == "perform" then try("touchStrip.Release", function() mpc.controlSurface.touchStrip.Release(); end); end
  routeQLinks(false);
  routeDrums(false);
  routeSurface(false);
  try("clipMatrixAperture.Hide", function() aperture().Hide(); end);
end

function niJam.OnLoad()
  teardown();
  loadSettings();
  loadSnapshots();
  st.held, st.heldPads, st.touch, st.fine = {}, {}, {}, {};
  st.morph, st.lockPad, st.duplicateFrom, st.meter = nil, nil, nil, { -1, -1 };
  st.lights = { rgb = {}, anim = {}, strip = {}, mono = {} };
  -- A JAM plugged in starts on the clip launcher with the strips on volume, whatever mode it was
  -- left in (the MPC keeps the script between plug-ins). Scale, velocity and snapshots stay.
  st.padMode, st.lastPadMode, st.stripMode = "clip", "clip", "volume";
  st.sendIndex, st.qlinkBank = 1, 0;
  sysex(CMD.HELLO, VERSION);

  local ok, clipWorkflow = try("mpc.features.UseClipWorkflow", function() return mpc.features.UseClipWorkflow.value; end);
  if not ok or not truthy(clipWorkflow) then
    -- No clip matrix: every pad red, and nothing else.
    for i = 0, 63 do st.lights.rgb[RGB_PAD + i] = colour(HUE.red, 2); end
    st.dirty.rgb = true;
    flush();
    log("clip workflow not available on this MPC");
    return;
  end

  local a = aperture();
  a.SetColumns(COLS);
  a.SetRows(ROWS);
  a.SetFollowsTUI(false);
  a.SetFollowsTUIActiveMatrix(false);
  a.ActiveMatrix.value = "Normal";
  a.SetLabel("Maschine JAM");
  a.MoveToColumn(0);
  a.MoveToRow(0);
  try("clipMatrixAperture.Show", function() a.Show(); end);

  st.loaded = true;
  routeSurface(true);
  registerListeners();
  registerMixer();

  local tempo = math.floor(bpm() * 100 + 0.5);
  sysex(CMD.TEMPO, string.char((tempo >> 14) & 0x7F, (tempo >> 7) & 0x7F, tempo & 0x7F));
  sysex(CMD.VELOCITY, string.char(st.velocity));
  sendKeys();
  sendStrum();
  sendFollow();
  st.playStart = truthy(select(2, pcall(function() return mpc.sequencer.Playing.value; end))) and now() or nil;
  repaintAll();
  flush();
  if not try("timer.Start", function() niJam.timer.Start(TICK_MS); end) then log("no timer: lights follow only on changes"); end
  log("ready");
end

function niJam.OnUnload()
  teardown();
end

-----------------------------------------------------------------------------------------------
-- When the MPC reads this file (at every start, JAM or not): start the helper, which makes the
-- JAM's MIDI ports when a JAM is plugged in, so that this script is loaded at all.
-----------------------------------------------------------------------------------------------

local function startHelper()
  local ok, start, err = pcall(function() return package.loadlib(scriptFolder() .. "jam-helper.so", "jam_start"); end);
  if not ok or type(start) ~= "function" then
    log("helper: not started from here (" .. tostring(ok and err or start) .. "); the installer starts it");
    return;
  end
  local ran, why = pcall(start);
  log(ran and "helper: asked for, through jam-helper.so" or ("helper: jam-helper.so failed: " .. tostring(why)));
end

log("script file loaded (" .. VERSION .. ")");
loadSettings();
startHelper();
