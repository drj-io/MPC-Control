-----------------------------------------------------------------------------------------------
-- launchpadProMk3.lua: Novation Launchpad Pro [MK3] as a controller for the MPC.
--
-- The Launchpad runs in DAW mode (Novation's programmer's reference, "Integrating Launchpad
-- with Software"). This script owns what Novation gives a DAW, on the Launchpad's "DAW" port:
--   Session    the 8x8 is a window onto the MPC's clip matrix, in each clip's own colour
--   Faders     Volume / Pan / Sends / Device open the Launchpad's own drawn faders, which glide
--              (a soft hit glides, a hard one jumps) and follow the MPC
--   Drum rack  on a drum track, Note shows the MPC's 64 pads (banks A-D), in their colours
-- The Launchpad's own Note, Chord, Custom and Sequencer modes stay its own: they send on its
-- "MIDI" port, which this script does not take, so the MPC plays them on the current track.
-- Fixed Length turns the 8x8 into 64 snapshots of the mix, with morphs between them.
-- Sequencer opens a step view of the MPC's own step sequencer (two bars of its step buttons, for the
-- selected clip and the last hit pad); Sequencer again gives the Launchpad's own sequencer.
--
-- Surface (Session layout, all on channel 1 of the DAW port; see
-- docs/protocol-launchpad-pro-mk3.md):
--   8x8 pads     notes 11-88, 11 at the bottom left, 88 at the top right
--   scenes       CC 89, 79, ... 19, top to bottom
--   top row      CC 91-98: Left Right Session Note Chord Custom Sequencer Projects; 90 Shift
--   left column  CC 80, 70, ... 10: Up Down Clear Duplicate Quantise FixedLength Play Record
--   bottom rows  CC 101-108 track select; CC 1-8 Record Arm Mute Solo Volume Pan Sends Device
--                Stop Clip
--   faders       CC on channel 5; drum rack: notes 36-99 on channel 9
-----------------------------------------------------------------------------------------------

local deviceName = "launchpadProMk3";
local VERSION = "1.0";
local DAW = 0;                -- the output= line of launchpadProMk3.ini, counted from 0

local HEADER = string.char(0x00, 0x20, 0x29, 0x02, 0x0E);   -- Novation, Launchpad Pro MK3
local SX = { LAYOUT = 0x00, FADERS = 0x01, LED = 0x03, DRUM = 0x0F, DAW_MODE = 0x10, NOTE_COLOUR = 0x17 };
local LAYOUT_NAMES = { [0] = "session", [1] = "faders", [2] = "chord", [3] = "custom", [4] = "note",
                       [5] = "scale settings", [17] = "programmer", [18] = "settings", [19] = "custom settings" };
for i = 6, 16 do LAYOUT_NAMES[i] = "sequencer"; end

-- MIDI channels (counted from 0) on the DAW port.
local CH = { static = 0, flash = 1, pulse = 2, fader = 4, drum = 8 };

local BTN = { SHIFT = 90, LEFT = 91, RIGHT = 92, SESSION = 93, NOTE = 94, CHORD = 95, CUSTOM = 96,
              SEQUENCER = 97, PROJECTS = 98,
              UP = 80, DOWN = 70, CLEAR = 60, DUPLICATE = 50, QUANTISE = 40, FIXEDLENGTH = 30, PLAY = 20,
              RECORD = 10,
              RECARM = 1, MUTE = 2, SOLO = 3, VOLUME = 4, PAN = 5, SENDS = 6, DEVICE = 7, STOPCLIP = 8 };
local BUTTON = {};            -- CC -> name
for name, cc in pairs(BTN) do BUTTON[cc] = name; end
local SELECT = 101;           -- track select buttons: CC 101-108
local COLS, ROWS = 8, 8;

-- Fader banks, as the Launchpad numbers them (and its fader layout's pages).
local BANK = { volume = 0, pan = 1, sends = 2, device = 3 };
local BANK_BUTTON = { [0] = "VOLUME", [1] = "PAN", [2] = "SENDS", [3] = "DEVICE" };
local function faderCC(bank, i) return 20 + bank * 8 + i; end      -- CC 20-51 on channel 5

local DRUM_LOW = 36;          -- the drum rack's 64 notes, 36-99 (four 4x4 quadrants: A B / C D)
local MORPH_BEATS = { 0, 1, 4, 8, 16, 32 };
local TICK_MS = 20;
local SETTLE_TICKS = 50;      -- a second after OnLoad: say it all again if the Launchpad hasn't answered

-- Clip states (as the APC mini mk2 script has them).
local S = { NoSlot = 0, Empty = 1, Ready = 2, WillPlay = 3, Playing = 4, WillStopPlaying = 5,
            WillRecord = 6, Recording = 7, WillStopRecording = 8,
            WillOverdub = 9, Overdubbing = 10, WillStopOverdubbing = 11 };

-- Palette entries for the fixed colours.
local P = { off = 0, dim = 1, grey = 2, white = 3, red = 5, dimRed = 7, orange = 9, yellow = 13, dimYellow = 15,
            green = 21, dimGreen = 23, cyan = 37, blue = 45, dimBlue = 47, magenta = 53, darkGrey = 103 };

-- The Launchpad's 128 palette colours, from the chart in Novation's programmer's reference
-- (sampled from it, with the chart's grey floor for "off" taken away).
local PALETTE = { [0] =
  0x000000, 0x848484, 0xC8C8C8, 0xFFFFFF, 0xFF8484, 0xFF0000, 0xC80000, 0x840000,  -- 0-7
  0xFFECBB, 0xFF8400, 0xC84500, 0x842200, 0xFFE467, 0xFFFF00, 0xC8C800, 0x848400,  -- 8-15
  0xC8FF67, 0x9DFF00, 0x67C800, 0x348400, 0x9DFF84, 0x00FF00, 0x00C800, 0x008400,  -- 16-23
  0x9DFF9D, 0x00FF45, 0x00C822, 0x008410, 0x9DFFAD, 0x00FFAD, 0x00C867, 0x008434,  -- 24-31
  0x9DFFEC, 0x00FFDB, 0x00C89D, 0x008456, 0x9DECFF, 0x00E4FF, 0x00A5C8, 0x006784,  -- 32-39
  0x9DC8FF, 0x00A5FF, 0x0067C8, 0x003484, 0x6745FF, 0x0000FF, 0x0000C8, 0x000084,  -- 40-47
  0xAD84FF, 0x6700FF, 0x3400C8, 0x220084, 0xFF84FF, 0xFF00FF, 0xC800C8, 0x840084,  -- 48-55
  0xFF84BB, 0xFF009D, 0xC80067, 0x840045, 0xFF2200, 0xDB8400, 0xC89D00, 0x676700,  -- 56-63
  0x008400, 0x008445, 0x0045BB, 0x0000FF, 0x008484, 0x4500EC, 0xAD849D, 0x452234,  -- 64-71
  0xFF0000, 0xECFF67, 0xE4FA00, 0xADFF00, 0x22C800, 0x00FFAD, 0x00DBFF, 0x0067FF,  -- 72-79
  0x4500FF, 0xAD00FA, 0xE445C8, 0x672200, 0xFF6700, 0xC8F500, 0xBBFF45, 0x00FF00,  -- 80-87
  0x84FF67, 0xADFABB, 0x84FFF0, 0xADD3FF, 0x679DF0, 0xBB9DF5, 0xF545FF, 0xFF00AD,  -- 88-95
  0xFF9D00, 0xECE400, 0xD3FF00, 0xC8AD00, 0x846700, 0x009022, 0x229D45, 0x343467,  -- 96-103
  0x3445AD, 0xAD7634, 0xC80000, 0xF58467, 0xF59022, 0xFFEC45, 0xDBF567, 0xBBE422,  -- 104-111
  0x343467, 0xF5F5BB, 0xC8FAD3, 0xDBDBFF, 0xD3BBFF, 0x848484, 0xBBBBBB, 0xF5FFFF,  -- 112-119
  0xDB0000, 0x760000, 0x34F000, 0x008400, 0xECE400, 0x846700, 0xE49D00, 0x9D2200,  -- 120-127
};

-- Everything that changes. One table, so the main chunk keeps few local variables (Lua 5.4
-- allows 200, and the MPC refuses a script with more).
local st = {
  loaded = false,
  ticks = 0,
  answered = false,          -- the Launchpad has said something back since OnLoad
  firmware = nil,
  held = {},                 -- button name -> true while down
  layout = "session",        -- what the Launchpad shows, from its own reports
  faderBank = nil,           -- the bank its fader layout shows
  sendIndex = 1,             -- which send the Sends faders are (1-4)
  qlinkBank = 0,             -- Device faders: Q-Links 1-8 (0) or 9-16 (1)
  trackMode = "select",      -- what the track select buttons do: select, recArm, mute, solo, stop
  snapMode = false,          -- Fixed Length: the 8x8 is the snapshots
  snaps = {},                -- slot -> { { track =, volume =, pan =, sends = {}, mute =, solo = }, ... }
  morph = nil,               -- a morph under way: { from, to, start, ms, slot }
  morphBeats = 0,
  recalled = nil,            -- the slot last recalled
  duplicateFrom = nil,       -- DUPLICATE: the first pad
  drum = nil,                -- the drum rack (true) or the note layout (false), as last told
  noteColour = nil,          -- Note mode's colour, as last told
  want = {}, sent = {},      -- LED index -> { key, kind, a, b }: wanted / as last sent
  drumWant = {}, drumSent = {}, -- drum rack note -> palette colour
  faderSetup = {},           -- bank -> the set-up sysex last sent
  faderSent = {},            -- fader CC -> the position last sent or received
  dirty = false,             -- an LED's wanted look changed since the last flush
  mixDirty = false,          -- a window track changed: its buttons and faders, at the next tick
  drumsDirty = false,        -- a pad colour changed: the drum rack, at the next tick
  -- The step view (Sequencer): two bars of the MPC's step sequencer on the top four rows.
  steps = false,             -- the step view is showing
  barLooks = {},             -- bar -> { step 1-16 -> "note" / "empty" / "dark" }, as the MPC's lights
                             -- were last read (kept while the same clip is selected)
  stepJobs = {},             -- page turns, reads and taps still to do, in order (see runStepJob)
  stepSoon = {},             -- { tick =, bar =, step = }: one step to read again then (after a tap)
  stepSettle = 0,            -- the lights show the MPC's page from this tick
  pressedAt = nil,           -- the tick of the last page turn
  stepCursor = 0,            -- the background read: the step it read last
  stepBank = 0,              -- the bank (0-3: A-D) of the 16 pads in the step view
  stepPad = nil,             -- pads.LastHitPad(), as last read
  playStep = nil,            -- the slot under the playhead, or nil
  stepPair = 0,              -- the bars shown: 2 * stepPair and the one after (0 = bar 1)
  mpcBar = 0,                -- the bar the MPC's step buttons show, counted from our presses
  mpcBarKnown = false,       -- mpcBar is sure: the step view has sent them to bar 1 since loading
  homeBar = 0,               -- the bar they rest on: the one last tapped
  clipBars = nil,            -- the selected clip's length in bars, once the MPC's light told it
  minBars = nil,             -- or as many bars as it has at least, as far as the light has told
  clipKey = nil,             -- the selected clip ("column:row") the step view shows
  clipLengths = {},          -- clip key -> { bars =, seen = }: what the light told, kept till unload
  sounding = nil,            -- the selected clip is playing (nil: not looked yet)
  phase = nil,               -- st.abs where the selected clip was (last) at its start, or nil
  phaseFrom = nil,           -- the clip start (clipStart) that phase came from
  passStart = nil,           -- st.abs where the clip's latest pass the light showed began
  seen = {},                 -- what the MPC's light showed since phase: { at =, bar =, step =, lit = }
  lightTold = false,         -- logged once: the light put the playhead right
  misfits = 0,               -- times the light didn't fit (past 3 it's no longer looked at)
  lookAt = 0,                -- the tick from which the next look at the light under the playhead is due
  -- The sequence's position (see "Where the clips are").
  abs = nil,                 -- pulses played, without the loop's wraps
  lastPos = nil,             -- PlayheadPosition() as last read
  transportOn = false,       -- the MPC was playing at the last read
  restartAt = nil,           -- st.abs where the clips last started over (Play, Play from start)
  launches = {},             -- clip key -> st.abs of the bar line it went to playing on
  sessionEchoUntil = 0,      -- a Session report before this tick is the Launchpad answering us
  costs = {},                -- what one call of each kind took (ms), logged once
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

local function truthy(v) return v ~= nil and v ~= false and v ~= 0; end
local function clamp01(x) return math.max(0, math.min(1, x)); end

local function sysex(cmd, data)
  try("SendMIDISysex", function()
    launchpadProMk3.midiOut.SendMIDISysex(HEADER .. string.char(cmd) .. (data or ""), DAW);
  end);
end

-- The palette colour nearest an RGB colour (not 0). The colour is first scaled up so its brightest
-- part is FF (the pads show hue better than brightness), and dark entries are skipped.
local nearestCache = {};
local function nearest(rgb)
  rgb = rgb & 0xFFFFFF;
  if rgb == 0 then return P.white; end
  if nearestCache[rgb] then return nearestCache[rgb]; end
  local r, g, b = (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF;
  local top = math.max(r, g, b);
  r, g, b = r * 255 // top, g * 255 // top, b * 255 // top;
  local best, bestDistance = P.white, nil;
  for i = 1, 127 do
    local p = PALETTE[i];
    local pr, pg, pb = (p >> 16) & 0xFF, (p >> 8) & 0xFF, p & 0xFF;
    if math.max(pr, pg, pb) >= 0xC0 then
      local d = 2 * (r - pr) ^ 2 + 4 * (g - pg) ^ 2 + 3 * (b - pb) ^ 2;
      if bestDistance == nil or d < bestDistance then best, bestDistance = i, d; end
    end
  end
  nearestCache[rgb] = best;
  return best;
end

-- An MPC colour (0xAARRGGBB) as RGB, white for none.
local function rgbOf(argb)
  local rgb = (argb or 0) & 0xFFFFFF;
  return rgb == 0 and 0xFFFFFF or rgb;
end

-----------------------------------------------------------------------------------------------
-- The MPC
-----------------------------------------------------------------------------------------------

local function aperture() return launchpadProMk3.clipMatrixAperture; end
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
  local ok, col = pcall(function()
    local index = mpc.tracks.currentTrack.Index.value;
    if index >= trackCount() then return nil; end
    return aperture().ToLocalColumn(index);
  end);
  if ok and col and col >= 0 then return col; end
  return nil;
end
local function bpm()
  local ok, v = pcall(function() return mpc.project.BPM.value; end);
  return (ok and type(v) == "number" and v > 0) and v or 120;
end
local function now() return launchpadProMk3.timer.Now(); end
local function since(t) return (now() - t) & 0xFFFFFFFF; end

-- A track's mixer value as a fader position 0..1: volume is the position squared (the MPC's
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

-- A Q-Link's value, 0..1, or nil when the MPC doesn't say.
local function qlinkValue(i)
  local ok, v = pcall(function() return mpc.controlSurface.qlinks[i].GetValue(); end);
  if ok and type(v) == "number" then return clamp01(v); end
  return nil;
end

local function colourOf(t)
  local ok, argb = pcall(function() return t.Colour.value; end);
  return (ok and type(argb) == "number") and argb or 0;
end

local function isDrumTrack()
  local ok, kind = pcall(function() return tostring(mpc.tracks.currentTrack.Type.value); end);
  return ok and kind == "Drum";
end

-- The colour of virtual pad i (0-63: banks A to D), or nil.
local function padColour(i)
  local ok, argb = pcall(function() return mpc.controlSurface.pads.virtual[i].Colour.value; end);
  if ok and type(argb) == "number" then return argb; end
  ok, argb = pcall(function()
    local pads = mpc.controlSurface.pads;
    if i // 16 ~= pads.CurrentBank.value then return nil; end
    return pads[i % 16].Colour.value;
  end);
  return ok and argb or nil;
end

-----------------------------------------------------------------------------------------------
-- Lights. Each LED has one wanted look; flush() sends what changed, once a tick.
--   "rgb"    a static colour, exact: an RGB sysex, after the nearest palette colour on channel 1
--            (so a Launchpad that doesn't take the sysex still shows something close)
--   "static" a palette colour on channel 1
--   "pulse"  a palette colour pulsing (channel 3), in time with the MPC's MIDI clock
--   "flash"  palette colour a, flashing with colour b (channel 1, then channel 2)
-----------------------------------------------------------------------------------------------

local function light(index, kind, a, b)
  local key = kind .. ":" .. tostring(a) .. ":" .. tostring(b);
  local w = st.want[index];
  if w and w.key == key then return; end
  st.want[index] = { key = key, kind = kind, a = a, b = b };
  st.dirty = true;
end
local function off(index) light(index, "static", 0); end

local function isPad(index) return index >= 11 and index <= 88 and index % 10 >= 1 and index % 10 <= 8; end

local function out(channel, index, value)
  local m = launchpadProMk3.midiOut;
  if isPad(index) then m.SendMIDINoteOn(channel, index, value, DAW);
  else m.SendMIDICC(channel, index, value, DAW); end
end

local RGB_PER_SYSEX = 24;     -- 5 bytes each: short messages
local function flush()
  if not st.dirty then return; end
  st.dirty = false;
  local rgb = {};
  for index, w in pairs(st.want) do
    local s = st.sent[index];
    if not s or s.key ~= w.key then
      st.sent[index] = w;
      try("light", function()
        if w.kind == "rgb" then
          out(CH.static, index, nearest(w.a));
          rgb[#rgb + 1] = string.char(3, index, (w.a >> 17) & 0x7F, (w.a >> 9) & 0x7F, (w.a >> 1) & 0x7F);
        elseif w.kind == "pulse" then
          out(CH.pulse, index, w.a);
        elseif w.kind == "flash" then
          out(CH.static, index, w.a);
          out(CH.flash, index, w.b);
        else
          out(CH.static, index, w.a);
        end
      end);
    end
  end
  for i = 1, #rgb, RGB_PER_SYSEX do
    sysex(SX.LED, table.concat(rgb, "", i, math.min(#rgb, i + RGB_PER_SYSEX - 1)));
  end
  for note, colour in pairs(st.drumWant) do
    if st.drumSent[note] ~= colour then
      st.drumSent[note] = colour;
      try("drum light", function() launchpadProMk3.midiOut.SendMIDINoteOn(CH.drum, note, colour, DAW); end);
    end
  end
end

-----------------------------------------------------------------------------------------------
-- Painting
-----------------------------------------------------------------------------------------------

local function padNote(col, row) return (ROWS - row) * 10 + col + 1; end   -- row 0 is the top
local function padPlace(note)
  local r, c = note // 10, note % 10;
  if r < 1 or r > ROWS or c < 1 or c > COLS then return nil; end
  return c - 1, ROWS - r;
end
local function slotOf(col, row) return row * COLS + col; end                -- 0-63, top left first
local function sceneCC(row) return 89 - row * 10; end
local function sceneRow(cc)
  if cc % 10 ~= 9 or cc < 19 or cc > 89 then return nil; end
  return (89 - cc) // 10;
end

local function paintClip(col, row)
  if st.steps then return; end
  local note = padNote(col, row);
  if st.snapMode then
    local slot = slotOf(col, row);
    if st.morph and st.morph.slot == slot then light(note, "pulse", P.yellow);
    elseif st.recalled == slot and st.snaps[slot] then light(note, "static", P.white);
    elseif st.snaps[slot] then light(note, "static", P.yellow);
    else off(note); end
    return;
  end
  if st.duplicateFrom == slotOf(col, row) then light(note, "flash", P.white, 0); return; end
  local c = clip(col, row);
  local state, argb = c.State.value, c.Colour.value;
  local pal = nearest(rgbOf(argb));
  if state == S.Ready then light(note, "rgb", rgbOf(argb));
  elseif state == S.WillPlay then light(note, "flash", pal, P.green);
  elseif state == S.Playing then light(note, "pulse", pal);
  elseif state == S.WillStopPlaying then light(note, "flash", pal, 0);
  elseif state == S.WillRecord then light(note, "flash", P.red, 0);
  elseif state == S.Recording then light(note, "pulse", P.red);
  elseif state == S.WillStopRecording then light(note, "flash", P.red, 0);
  elseif state == S.WillOverdub then light(note, "flash", P.orange, 0);
  elseif state == S.Overdubbing then light(note, "pulse", P.orange);
  elseif state == S.WillStopOverdubbing then light(note, "flash", P.orange, 0);
  else off(note); end
end
local function paintPads()
  for col = 0, COLS - 1 do for row = 0, ROWS - 1 do paintClip(col, row); end end
end

local function paintScene(row)
  if st.steps then return; end
  local cc = sceneCC(row);
  if st.snapMode then
    if st.morph then
      local p = math.min(1, since(st.morph.start) / math.max(1, st.morph.ms));
      if (ROWS - row) <= math.floor(p * ROWS + 0.5) then light(cc, "static", P.green); else off(cc); end
    elseif row < #MORPH_BEATS then
      light(cc, "static", st.morphBeats == MORPH_BEATS[row + 1] and P.yellow or P.dimYellow);
    else
      off(cc);
    end
    return;
  end
  local ok, s = pcall(function() return aperture().sceneProperties[row].State.value; end);
  if not ok then s = nil; end
  if s == S.Playing then light(cc, "pulse", P.green);
  elseif s == S.WillPlay or s == S.WillStopPlaying then light(cc, "flash", P.green, 0);
  elseif s and s >= S.Ready then light(cc, "static", P.dim);
  else off(cc); end
end
local function paintScenes() for row = 0, ROWS - 1 do paintScene(row); end end

-- Any clip in window column col playing, recording or queued?
local function columnActive(col)
  for row = 0, ROWS - 1 do
    local ok, s = pcall(function() return clip(col, row).State.value; end);
    if ok and s and s >= S.WillPlay then return true; end
  end
  return false;
end

local MODE_BUTTON = { recArm = "RECARM", mute = "MUTE", solo = "SOLO", stop = "STOPCLIP" };
local MODE_COLOUR = { recArm = P.red, mute = P.yellow, solo = P.blue, stop = P.red };

local function paintTrackButtons()
  local current = currentTrackColumn();
  for col = 0, COLS - 1 do
    local cc = SELECT + col;
    local _, t = windowTrack(col);
    local mode = st.trackMode;
    if not t then off(cc);
    elseif mode == "select" then
      if col == current then light(cc, "static", P.white);
      else light(cc, "rgb", rgbOf(colourOf(t))); end
    elseif mode == "recArm" then light(cc, "static", truthy(t.RecArm.value) and P.red or P.dimRed);
    elseif mode == "mute" then light(cc, "static", truthy(t.Mute.value) and P.dimYellow or P.yellow);
    elseif mode == "solo" then light(cc, "static", truthy(t.Solo.value) and P.blue or P.dimBlue);
    elseif mode == "stop" then light(cc, "static", columnActive(col) and P.red or P.dimRed);
    end
  end
end

local function sequencerFlag(name)
  local ok, v = pcall(function() return mpc.sequencer[name].value; end);
  return ok and truthy(v);
end

-- After the Launchpad has drawn a layout of its own: everything it shows again, as wanted.
-- (In DAW mode the Launchpad lights its mode buttons, Session to Projects, itself: neither a
-- palette colour on channel 1 nor RGB changes them, 2026-12-21.)
local function relightAll()
  st.sent = {};
  st.dirty = true;
end

local function paintButtons()
  local held = st.held;
  for mode, name in pairs(MODE_BUTTON) do
    light(BTN[name], "static", st.trackMode == mode and MODE_COLOUR[mode] or P.dim);
  end
  local BANK_COLOUR = { [0] = P.green, [1] = P.orange, [2] = P.blue, [3] = P.magenta };
  for bank, name in pairs(BANK_BUTTON) do
    local shown = st.layout == "faders" and st.faderBank == bank;
    light(BTN[name], "static", shown and BANK_COLOUR[bank] or P.dim);
  end
  for _, name in ipairs({ "UP", "DOWN", "LEFT", "RIGHT" }) do light(BTN[name], "static", held[name] and P.white or P.dim); end
  if st.steps then
    -- Left / Right: lit where there are bars to go to.
    local bars = st.clipBars or math.max(st.minBars or 0, 2);
    if not held.LEFT and st.stepPair == 0 then off(BTN.LEFT); end
    if not held.RIGHT and (st.stepPair + 1) * 2 >= bars then off(BTN.RIGHT); end
  end
  light(BTN.SHIFT, "static", held.SHIFT and P.white or P.dim);
  light(BTN.CLEAR, "static", held.CLEAR and P.red or P.dimRed);
  light(BTN.DUPLICATE, "static", held.DUPLICATE and P.yellow or P.dimYellow);
  local ok, q = pcall(function() return mpc.sequencer.quantiser.Enabled.value; end);
  light(BTN.QUANTISE, "static", (ok and truthy(q)) and P.cyan or P.dim);
  light(BTN.FIXEDLENGTH, "static", st.snapMode and P.yellow or P.dim);
  light(BTN.PLAY, "static", sequencerFlag("Playing") and P.green or P.dimGreen);
  local recording = sequencerFlag("RecordState") or sequencerFlag("OverdubState");
  light(BTN.RECORD, "static", recording and P.red or P.dimRed);
end

-- The drum rack: on a drum track, the 64 notes light in the colours of pads A01-D16.
local function paintDrums()
  if not isDrumTrack() then return; end
  for i = 0, 63 do
    local argb = padColour(i);
    local rgb = (argb or 0) & 0xFFFFFF;
    local colour = rgb == 0 and P.dim or nearest(rgb);
    if st.drumWant[DRUM_LOW + i] ~= colour then st.drumWant[DRUM_LOW + i] = colour; st.dirty = true; end
  end
end

-----------------------------------------------------------------------------------------------
-- Faders
-----------------------------------------------------------------------------------------------

local SENDS = { "Send1", "Send2", "Send3", "Send4" };
local function faderProperty(bank)
  if bank == BANK.volume then return "Volume"; end
  if bank == BANK.pan then return "Pan"; end
  if bank == BANK.sends then return SENDS[st.sendIndex]; end
  return nil;
end

-- The position (0..1) fader i of a bank should show, or nil.
local function faderPosition(bank, i)
  if bank == BANK.device then return qlinkValue(st.qlinkBank * 8 + i); end
  local _, t = windowTrack(i);
  if not t then return nil; end
  return readPosition(t, faderProperty(bank));
end

local function sendFaderPosition(bank, i)
  local p = faderPosition(bank, i);
  if p == nil then return; end
  local cc, value = faderCC(bank, i), math.floor(p * 127 + 0.5);
  if st.faderSent[cc] == value then return; end
  st.faderSent[cc] = value;
  try("fader position", function() launchpadProMk3.midiOut.SendMIDICC(CH.fader, cc, value, DAW); end);
end

-- Set up a bank: eight vertical faders, in the tracks' colours (none where there is no track),
-- and send where they are. The Device faders' places are sent only as they are shown: a Q-Link's
-- value may take as long to ask for as a pad's light (docs/mpc-controller-scripts.md).
local function setupFaders(bank, withQLinks)
  local parts = { string.char(bank, 0) };
  local currentColour = 0;
  pcall(function() currentColour = mpc.tracks.currentTrack.Colour.value; end);
  for i = 0, 7 do
    local colour;
    if bank == BANK.device then
      colour = nearest(rgbOf(currentColour));
    else
      local _, t = windowTrack(i);
      colour = t and nearest(rgbOf(colourOf(t))) or 0;
    end
    parts[#parts + 1] = string.char(i, bank == BANK.pan and 1 or 0, faderCC(bank, i), colour);
  end
  local data = table.concat(parts);
  if st.faderSetup[bank] ~= data then
    st.faderSetup[bank] = data;
    sysex(SX.FADERS, data);
  end
  if bank ~= BANK.device or withQLinks then
    for i = 0, 7 do sendFaderPosition(bank, i); end
  end
end
local function setupAllFaders() for bank = 0, 3 do setupFaders(bank); end end

-- The Device faders play Q-Links 1-8 or 9-16, straight from the Launchpad.
local function routeQLinks(on)
  local q = launchpadProMk3.mappings.controlSurface and launchpadProMk3.mappings.controlSurface.qlinks;
  if not q then return; end
  for i = 0, 7 do
    local cc = faderCC(BANK.device, i);
    try("RemoveAbsoluteCCToQLink", function() q.RemoveAbsoluteCCToQLink(CH.fader, cc); end);
    if on then try("AddAbsoluteCCToQLink", function() q.AddAbsoluteCCToQLink(CH.fader, cc, st.qlinkBank * 8 + i); end); end
  end
end

local function showLayout(layout, page)
  sysex(SX.LAYOUT, string.char(layout, page or 0, 0));
end

local function showFaders(bank)
  setupFaders(bank, true);
  showLayout(1, bank);
  st.layout, st.faderBank = "faders", bank;
  log("faders: " .. ({ [0] = "volume", "pan", "send " .. st.sendIndex, "Q-Links " .. (st.qlinkBank * 8 + 1) .. "-" .. (st.qlinkBank * 8 + 8) })[bank]);
  paintButtons();
end

local routeGrid;
local function showSession()
  showLayout(0, 0);
  st.layout, st.faderBank = "session", nil;
  routeGrid(true);
  paintButtons();
end

-- A fader moved on the Launchpad (banks volume, pan, sends: the Device faders go to the Q-Links).
local function faderMoved(cc, value)
  local n = cc - 20;
  if n < 0 or n >= 24 then return; end
  local bank, i = n // 8, n % 8;
  st.faderSent[cc] = value;       -- it shows this already: don't send it back
  local _, t = windowTrack(i);
  if t then writePosition(t, faderProperty(bank), value / 127); end
end

-----------------------------------------------------------------------------------------------
-- Note follows the track: the drum rack on a drum track, the Launchpad's own keys otherwise
-----------------------------------------------------------------------------------------------

local function followTrack()
  local drum = isDrumTrack();
  if drum ~= st.drum then
    st.drum = drum;
    sysex(SX.DRUM, string.char(drum and 1 or 0));
    log("note: " .. (drum and "drum rack (pads A01-D16)" or "the Launchpad's keys"));
  end
  local argb = 0;
  pcall(function() argb = mpc.tracks.currentTrack.Colour.value; end);
  local colour = nearest(rgbOf(argb));
  if colour ~= st.noteColour then
    st.noteColour = colour;
    sysex(SX.NOTE_COLOUR, string.char(colour));
  end
  paintDrums();
end

-----------------------------------------------------------------------------------------------
-- Routing: which notes and CCs come to the script
-----------------------------------------------------------------------------------------------

local function mapScript(kind, channel, number, on)
  local m = launchpadProMk3.mappings.script;
  try("route " .. kind, function()
    if kind == "note" then
      if on then m.AddNoteToScript(channel, number); else m.RemoveNoteToScript(channel, number); end
    else
      if on then m.AddCCToScript(channel, number); else m.RemoveCCToScript(channel, number); end
    end
  end);
end

-- The 8x8's notes come to the script only while the Launchpad shows the clips (or its faders,
-- which send no notes). In its Note, Chord and Custom layouts they are left to the MPC: if the MPC
-- hands this script the Launchpad's MIDI port as well (it seemed to with the APC mini mk2's two
-- ports), notes 11-88 on channel 1 from those layouts would otherwise launch clips.
local gridMapped = false;
function routeGrid(on)
  if on == gridMapped then return; end
  for row = 0, ROWS - 1 do
    for col = 0, COLS - 1 do mapScript("note", CH.static, padNote(col, row), on); end
  end
  gridMapped = on;
end

local function routeSurface(on)
  routeGrid(on);
  for row = 0, ROWS - 1 do mapScript("cc", CH.static, sceneCC(row), on); end
  for cc in pairs(BUTTON) do mapScript("cc", CH.static, cc, on); end
  for col = 0, COLS - 1 do mapScript("cc", CH.static, SELECT + col, on); end
  for n = 0, 23 do mapScript("cc", CH.fader, 20 + n, on); end
  local pads = launchpadProMk3.mappings.pads;
  for i = 0, 63 do
    if on then try("AddNoteToVirtualPad", function() pads.AddNoteToVirtualPad(CH.drum, DRUM_LOW + i, i); end);
    else try("RemoveNoteToVirtualPad", function() pads.RemoveNoteToVirtualPad(CH.drum, DRUM_LOW + i); end); end
  end
  routeQLinks(on);
end

-----------------------------------------------------------------------------------------------
-- Where the clips are. mpc.sequencer.PlayheadPosition() is the sequence's position (it loops from
-- GetLoopStart() to GetEndOrLoop(), whatever clip is selected), not a clip's. A clip starts on
-- the bar line where it goes to playing (launched, or again after Play), or at the top with Play
-- from start, and loops its own length from there (MPC Live III, 3.11.0.12, 2026-12-21). st.abs
-- counts the sequence's pulses through the loop's wraps, so a clip is at (st.abs - its start)
-- modulo its length. No call gives that length: the MPC's step buttons tell it (see below).
-----------------------------------------------------------------------------------------------

local PPQ = 960;              -- the MPC's pulses a beat
local BAR = PPQ * 4;          -- a 4/4 bar, 16 steps of a 16th
local SIXTEENTH = PPQ // 4;

local function cost(kind, t0)
  if st.costs[kind] then return; end
  st.costs[kind] = since(t0);
  if st.costs.light and st.costs.lastPad and st.costs.playhead then
    log(string.format("steps: a light read takes %d ms, the last hit pad %d ms, the playhead %d ms",
      st.costs.light, st.costs.lastPad, st.costs.playhead));
  end
end

local function loopBounds()
  local ok, s, e = pcall(function() return mpc.sequencer.GetLoopStart(), mpc.sequencer.GetEndOrLoop(); end);
  if ok and type(s) == "number" and type(e) == "number" and e > s then return s, e; end
  return nil;
end

-- Reads the sequence's position into st.abs, and returns it (nil if it can't be read).
local function trackPlayhead()
  local t0 = now();
  local ok, pos = pcall(function() return mpc.sequencer.PlayheadPosition(); end);
  cost("playhead", t0);
  if not ok or type(pos) ~= "number" then return nil; end
  pos = math.floor(pos);
  local playing = sequencerFlag("Playing");
  if st.abs == nil then
    st.abs, st.lastPos, st.transportOn = pos, pos, playing;
    return pos;
  end
  local delta = pos - st.lastPos;
  local restart = playing and not st.transportOn;     -- Play: the clips start again
  local moved = false;
  if delta < 0 then
    local s, e = loopBounds();
    if s and st.lastPos >= e - 2 * PPQ and pos < s + 2 * PPQ then delta = delta + (e - s);  -- round the loop
    else moved = true; end                               -- back: Play from start, or a locate
  elseif delta > 2 * PPQ then moved = true; end
  if moved then
    delta = (pos - st.lastPos) % BAR + 8 * BAR;          -- on, keeping st.abs and pos on one bar grid
    restart = restart or playing;
  end
  st.abs, st.lastPos, st.transportOn = st.abs + delta, pos, playing;
  if restart then st.restartAt = st.abs - pos % BAR; end
  return pos;
end

-- A clip in the window went from queued to playing: it starts on this bar line.
local cellStates = {};        -- window cell (col * 8 + row) -> its state as last heard
local function clipStateChanged(col, row, state)
  local was = cellStates[col * ROWS + row];
  cellStates[col * ROWS + row] = state;
  if state ~= S.Playing or was ~= S.WillPlay or not sequencerFlag("Playing") then return; end
  local pos = trackPlayhead();
  local ok, key = pcall(function() return aperture().ToGlobalColumn(col) .. ":" .. aperture().ToGlobalRow(row); end);
  if pos and ok then st.launches[key] = st.abs - pos % BAR; end
end

-- Where (in st.abs) the clip last started, as far as is known.
local function clipStart(key)
  local a, r = key and st.launches[key], st.restartAt;
  if a and r then return math.max(a, r); end
  return a or r;
end

-----------------------------------------------------------------------------------------------
-- Listeners
-----------------------------------------------------------------------------------------------

local KEY = deviceName;
local MIX_KEY = deviceName .. "/mix";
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
  st.sent, st.drumSent, st.faderSetup, st.faderSent = {}, {}, {}, {};
  st.drum, st.noteColour, st.dirty = nil, nil, true;
  paintPads(); paintScenes(); paintTrackButtons(); paintButtons();
  followTrack();
  setupAllFaders();
end

local registerMixer;
local function windowMoved()
  for k in pairs(cellStates) do cellStates[k] = nil; end   -- other clips under the cells now
  registerMixer();
  paintPads(); paintScenes(); paintTrackButtons();
  setupAllFaders();
end

-- The eight tracks under the window: their colour, arm, mute, solo and mixer values.
function registerMixer()
  stopListening(MIX_KEY);
  for col = 0, COLS - 1 do
    local _, t = windowTrack(col);
    if t then
      local function changed() st.mixDirty = true; end
      for _, name in ipairs({ "Colour", "RecArm", "Mute", "Solo", "Volume", "Pan", "Send1", "Send2", "Send3", "Send4" }) do
        listen("track." .. name, function() return t[name]; end, changed, MIX_KEY);
      end
    end
  end
end

local function registerListeners()
  for col = 0, COLS - 1 do
    for row = 0, ROWS - 1 do
      local c = clip(col, row);
      local function changed()
        paintClip(col, row);
        if st.trackMode == "stop" then paintTrackButtons(); end
      end
      listen("clip.State", function() return c.State; end, function()
        changed();
        local ok, state = pcall(function() return c.State.value; end);
        if ok then clipStateChanged(col, row, state); end
      end);
      listen("clip.Colour", function() return c.Colour; end, changed);
    end
  end
  for row = 0, ROWS - 1 do
    listen("scene.State", function() return aperture().sceneProperties[row].State; end, function() paintScene(row); end);
  end
  local function trackChanged()
    st.trackMoved = true;
    paintTrackButtons();
    followTrack();
    setupFaders(BANK.device);
  end
  for _, name in ipairs({ "Index", "Name", "Type", "Colour" }) do
    listen("currentTrack." .. name, function() return mpc.tracks.currentTrack[name]; end, trackChanged);
  end
  listen("normalTracks.Count", function() return mpc.tracks.normalTracks.Count; end, windowMoved);
  listen("OriginX", function() return aperture().OriginX; end, windowMoved);
  listen("OriginY", function() return aperture().OriginY; end, windowMoved);
  for _, name in ipairs({ "Playing", "RecordState", "OverdubState" }) do
    listen(name, function() return mpc.sequencer[name]; end, paintButtons);
  end
  listen("quantiser.Enabled", function() return mpc.sequencer.quantiser.Enabled; end, paintButtons);
  -- The drum rack's colours: the 64 pads of banks A to D.
  local function padsChanged() st.drumsDirty = true; end
  for i = 0, 63 do
    listen("pad.Colour", function() return mpc.controlSurface.pads.virtual[i].Colour; end, padsChanged);
  end
  listen("pads.CurrentBank", function() return mpc.controlSurface.pads.CurrentBank; end, padsChanged);
end

-----------------------------------------------------------------------------------------------
-- Snapshots of the mix, and morphs between them (after the Maschine JAM script's LOCK). They are
-- kept while the MPC software runs: a script can't write a file.
-----------------------------------------------------------------------------------------------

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
  local mix = {};
  for _, e in ipairs(snap) do
    local t = trackByIndex(e.track);
    if t then
      local entry = { track = e.track, volume = readPosition(t, "Volume") or 0, pan = readPosition(t, "Pan") or 0.5, sends = {} };
      for i, name in ipairs(SENDS) do entry.sends[i] = readPosition(t, name) or 0; end
      mix[#mix + 1] = entry;
    end
  end
  return mix;
end

local function recall(slot)
  local to = st.snaps[slot];
  if not to then return; end
  local beats = st.morphBeats;
  st.recalled = slot;
  if beats == 0 then
    blend(mixNow(to), to, 1);
    st.morph = nil;
  else
    st.morph = { from = mixNow(to), to = to, start = now(), ms = beats * 60000 / bpm(), slot = slot };
  end
  log("snapshot: recall " .. (slot + 1) .. (beats > 0 and (" over " .. beats .. " beats") or ""));
  paintPads(); paintScenes();
end

local function stepMorph()
  local m = st.morph;
  if not m then return; end
  local p = math.min(1, since(m.start) / math.max(1, m.ms));
  blend(m.from, m.to, p);
  if p >= 1 then st.morph = nil; paintPads(); end
  paintScenes();
end

local function snapPad(slot)
  if st.held.SHIFT then
    st.snaps[slot] = capture();
    st.recalled = slot;
    log("snapshot: kept " .. (slot + 1) .. " (" .. #st.snaps[slot] .. " tracks)");
  elseif st.held.CLEAR then
    if st.snaps[slot] then
      st.snaps[slot] = nil;
      if st.recalled == slot then st.recalled = nil; end
      log("snapshot: forgot " .. (slot + 1));
    end
  else
    recall(slot);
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

local function clipPad(col, row)
  local a, held = aperture(), st.held;
  local slot = slotOf(col, row);
  if held.CLEAR then
    try("DeleteClip", function() mpc.clipMatrix.DeleteClip(a.ToGlobalColumn(col), a.ToGlobalRow(row)); end);
  elseif held.DUPLICATE then
    if not st.duplicateFrom then
      st.duplicateFrom = slot;
    else
      local fc, fr = st.duplicateFrom % COLS, st.duplicateFrom // COLS;
      try("CopyClip", function()
        mpc.clipMatrix.CopyClip(a.ToGlobalColumn(fc), a.ToGlobalRow(fr), a.ToGlobalColumn(col), a.ToGlobalRow(row));
      end);
      st.duplicateFrom = nil;
      paintClip(fc, fr);
    end
    paintClip(col, row);
  else
    a.SelectClip(col, row);
    if not held.SHIFT then a.TriggerClip(col, row); end
  end
end

local function handlePad(note)
  local col, row = padPlace(note);
  if not col then return; end
  if st.snapMode then snapPad(slotOf(col, row)); else clipPad(col, row); end
end

local function handleScene(row)
  if st.snapMode then
    if row < #MORPH_BEATS then st.morphBeats = MORPH_BEATS[row + 1]; paintScenes(); end
    return;
  end
  if st.held.SHIFT then
    if row == ROWS - 1 then try("StopAllClips", function() mpc.clipMatrix.StopAllClips(); end);
    else try("SelectRow", function() mpc.clipMatrix.SelectRow(aperture().ToGlobalRow(row)); end); end
    return;
  end
  aperture().TriggerRow(row);
end

local function handleTrackButton(col)
  local mode = st.trackMode;
  if mode == "select" then
    aperture().SelectTrack(col);
  elseif mode == "stop" then
    try("StopClipsOnTrack", function() aperture().StopClipsOnTrack(col); end);
  else
    local _, t = windowTrack(col);
    if not t then return; end
    if mode == "recArm" then try("SetRecArm", function() t.SetRecArm(not truthy(t.RecArm.value)); end);
    elseif mode == "mute" then try("SetMute", function() t.SetMute(not truthy(t.Mute.value)); end);
    elseif mode == "solo" then try("SetSolo", function() t.SetSolo(not truthy(t.Solo.value)); end); end
  end
  paintTrackButtons();
end

local function setTrackMode(mode)
  st.trackMode = (st.trackMode == mode) and "select" or mode;
  log("track buttons: " .. st.trackMode);
  paintTrackButtons(); paintButtons();
end

local function faderButton(bank)
  if bank == BANK.sends and st.layout == "faders" and st.faderBank == BANK.sends then
    st.sendIndex = st.sendIndex % 4 + 1;      -- Sends again: the next send
    st.faderSetup[bank] = nil;
    showFaders(bank);
  elseif st.layout == "faders" and st.faderBank == bank then
    showSession();                             -- the same button again: back to the clips
  else
    showFaders(bank);
  end
end

local function arrow(name)
  local step = st.held.SHIFT and 8 or 1;
  if st.layout == "faders" and st.faderBank == BANK.device and (name == "LEFT" or name == "RIGHT") then
    st.qlinkBank = (name == "LEFT") and 0 or 1;
    routeQLinks(true);
    st.faderSetup[BANK.device] = nil;
    showFaders(BANK.device);
    return;
  end
  local dx = (name == "LEFT" and -step) or (name == "RIGHT" and step) or 0;
  local dy = (name == "UP" and -step) or (name == "DOWN" and step) or 0;
  moveWindow(dx, dy);
end

-----------------------------------------------------------------------------------------------
-- The step view: the MPC's own step sequencer, mirrored. A script can't read a clip's notes
-- (docs/mpc-controller-scripts.md), but it can tap the MPC's 16 step buttons and read their
-- lights, which show the selected clip's notes for the last hit pad, one bar at a time.
--   rows 1-4          two bars: rows 1-2 steps 1-16 of the first, rows 3-4 of the second. A
--                     note in the track's colour, an empty step dark (a little brighter on the
--                     beats), the playhead white
--   rows 5-8, left    the 16 pads of a bank (pad 1 bottom left), played as the MPC's pads; the
--                     last hit pad pulses
--   scenes 1-4        banks A-D;  Up / Down  the bank before / after
--   Left / Right      the two bars before / after
-- The MPC shows one bar on its step buttons; its step Prev / Next change which (they don't move
-- the play position; Prev stops at bar 1, Next at the clip's last bar). No call says which bar
-- it shows, so the step view starts by sending it to bar 1 and counts its own presses after.
-- The step buttons rest on the bar last tapped; the other bar is read by turning there and back.
-- While the MPC plays, the step under its playhead lights green (00ff00), note or not, on the bar
-- it shows: that puts the white playhead right, and tells the clip's length (the bars the green
-- light is and isn't in). Until then a clip counts as 2 bars, or as many as the light has shown.
-- A light read costs a few milliseconds of the MPC's main thread, so they are spread out: 8 a
-- tick for a whole bar, the tapped step again 0.1 s and 0.3 s later (the MPC shows a tap within
-- 0.1 s), and otherwise one of the shown bar's every 0.1 s in turn.
-----------------------------------------------------------------------------------------------

local STEPS = 16;             -- steps a bar on the MPC's step buttons
local SLOTS = 32;             -- steps on the Launchpad: two bars
local STEP_PAD_ROW = 4;       -- the pads take rows 4-7 (from the top), columns 0-3
local HOME_PRESSES = 16;      -- Prev presses that surely reach bar 1
local TURN_TICKS = 4;         -- a page turn shows on the lights within 53 ms
local HOME_TICKS = 25;        -- Prev on bar 1 leaves odd lights for a moment
local READS_A_TICK = 8;
local MAX_BARS = 64;          -- the longest clip whose length the light can tell
local LEARN_TICKS = 9;        -- a look at the light under the playhead, while learning
local WATCH_TICKS = 24;       -- and then, to notice a change
local GREEN = "00ff00";       -- the MPC's step light under its playhead

-- Slot s (1-32): column (s-1) % 8, row (s-1) // 8; bar-of-the-pair (s-1) // 16; step (s-1) % 16 + 1.
local function slotNote(s) return padNote((s - 1) % 8, (s - 1) // 8); end
local function slotAt(col, row)
  if row >= STEP_PAD_ROW then return nil; end
  return row * 8 + col + 1;
end
local function slotBar(s) return st.stepPair * 2 + (s - 1) // STEPS; end
local function slotStep(s) return (s - 1) % STEPS + 1; end
local function barSlot(bar, i)
  local w = bar - st.stepPair * 2;
  if w < 0 or w > 1 then return nil; end
  return w * STEPS + i;
end
-- Bars the clip has, as far as is known.
local function barLimit() return st.clipBars or math.max(st.minBars or 0, 2); end
local function barExists(bar) return bar >= 0 and bar < barLimit(); end
-- Pad i (0-15) of the shown bank: pad 1 at the bottom left, as on the MPC.
local function stepPadNote(i) return padNote(i % 4, ROWS - 1 - i // 4); end

local function trackRGB()
  local argb = 0;
  pcall(function() argb = mpc.tracks.currentTrack.Colour.value; end);
  return rgbOf(argb);
end

local function paintStep(s)
  if not st.steps then return; end
  local note = slotNote(s);
  local look = (st.barLooks[slotBar(s)] or {})[slotStep(s)];
  if not barExists(slotBar(s)) then off(note);
  elseif st.playStep == s then light(note, "static", P.white);
  elseif look == "note" then light(note, "rgb", trackRGB());
  elseif look == "empty" then light(note, "static", (slotStep(s) - 1) % 4 == 0 and P.dim or P.darkGrey);
  else off(note); end
end

local function paintStepPads()
  if not st.steps then return; end
  for i = 0, 15 do
    local pad = st.stepBank * 16 + i;
    local argb = padColour(pad);
    local rgb = (argb or 0) & 0xFFFFFF;
    local note = stepPadNote(i);
    if st.stepPad == pad + 1 then light(note, "pulse", rgb == 0 and P.white or nearest(rgb));
    elseif rgb == 0 then light(note, "static", P.dim);
    else light(note, "rgb", rgb); end
  end
end

local function paintStepView()
  if not st.steps then return; end
  for s = 1, SLOTS do paintStep(s); end
  for row = STEP_PAD_ROW, ROWS - 1 do
    for col = 4, COLS - 1 do off(padNote(col, row)); end
  end
  paintStepPads();
  for row = 0, ROWS - 1 do
    local cc = sceneCC(row);
    if row < 4 then light(cc, "static", row == st.stepBank and P.white or P.dim); else off(cc); end
  end
end

-- The 16 pad notes go straight to the MPC's pads (with their velocity, as the drum rack's do),
-- so the MPC takes the pad hit as the pad to edit; the script hears no more of them meanwhile.
local stepPadsRouted = nil;   -- the bank they are routed to, or nil
local function routeStepPads(on)
  local pads = launchpadProMk3.mappings.pads;
  if stepPadsRouted ~= nil then
    for i = 0, 15 do
      local note = stepPadNote(i);
      try("RemoveNoteToVirtualPad", function() pads.RemoveNoteToVirtualPad(CH.static, note); end);
      mapScript("note", CH.static, note, true);
    end
    stepPadsRouted = nil;
  end
  if on then
    for i = 0, 15 do
      local note = stepPadNote(i);
      mapScript("note", CH.static, note, false);
      try("AddNoteToVirtualPad", function() pads.AddNoteToVirtualPad(CH.static, note, st.stepBank * 16 + i); end);
    end
    stepPadsRouted = st.stepBank;
  end
end

-- The jobs, run in order by stepTick: { kind = "home", presses =, settle = } presses Prev that
-- many times, to bar 1, and waits `settle` ticks before reading;
-- { kind = "read", bar = b } reads bar b's 16 lights; { kind = "tap", bar = b, step = i } taps
-- step i of bar b. A read or a tap first turns the MPC's page to its bar, one press a tick.
local function pressPage(dir)
  local id = dir > 0 and "stepSeqNext" or "stepSeqPrev";
  try(id, function() mpc.controlSurface[id].Press(); end);
  st.mpcBar = math.max(0, st.mpcBar + dir);
  st.stepSettle, st.pressedAt = st.ticks + TURN_TICKS, st.ticks;
end

-- Read both bars of the pair again: the one the step buttons rest on first.
local function readPair()
  local jobs = {};
  for _, job in ipairs(st.stepJobs) do if job.kind ~= "read" then jobs[#jobs + 1] = job; end end
  local first = st.stepPair * 2;
  local home = (st.homeBar == first + 1) and first + 1 or first;
  for _, bar in ipairs({ home, home == first and first + 1 or first }) do
    if barExists(bar) then jobs[#jobs + 1] = { kind = "read", bar = bar }; end
  end
  st.stepJobs, st.stepSoon = jobs, {};
end

-- The selected clip, as "column:row", or nil.
local function selectedClip()
  local ok, key = pcall(function()
    return mpc.clipMatrix.GetSelectedClipColumn() .. ":" .. mpc.clipMatrix.GetSelectedClipRow();
  end);
  return ok and key or nil;
end

-- What the light told of the selected clip's length, kept for the next time it's selected.
local function keepClipLength()
  if st.clipKey then st.clipLengths[st.clipKey] = { bars = st.clipBars, seen = st.minBars }; end
end

-- The bars the clip has, as known, changed: show those.
local function barsChanged()
  if not barExists(st.stepPair * 2) then
    st.stepPair = math.max(0, (barLimit() - 1) // 2);
    st.homeBar = st.stepPair * 2;
    readPair();
  end
  keepClipLength();
  paintStepView(); paintButtons();
end

-- The clip lengths (in bars, up to MAX_BARS) that fit all the light showed since st.phase: how
-- many, and the shortest. A length fits when, for each look, the clip would have been on that
-- step of that bar exactly when the light was there.
local function lengthsThatFit()
  local fits, shortest = 0, nil;
  for bars = st.clipBars or 1, st.clipBars or MAX_BARS do
    local ok = true;
    for _, o in ipairs(st.seen) do
      local p = ((o.at - st.phase) // SIXTEENTH) % (bars * STEPS);
      if ((p // STEPS == o.bar) and (p % STEPS + 1 == o.step)) ~= o.lit then ok = false; break; end
    end
    if ok then fits = fits + 1; shortest = shortest or bars; end
  end
  return fits, shortest;
end

-- The MPC's light on step `step` of the bar it shows: under its playhead (lit) or not, with the
-- sequence at pos (st.abs read with it). Near a step's edges the light may still be on the step
-- before or already on the next: a look there tells nothing.
local function lightSeen(step, lit, pos)
  -- Only on the bar the step buttons rest on, never while a read or a tap turns their page: a
  -- page turned past the clip's end doesn't move, so the bar counted may not be the one shown.
  if not (pos and st.sounding and st.mpcBarKnown and st.ticks >= st.stepSettle) then return; end
  if st.stepJobs[1] or st.mpcBar ~= st.homeBar then return; end
  -- Another clip just selected on the MPC (noticed every 10 ticks): its light isn't this clip's.
  if selectedClip() ~= st.clipKey then return; end
  if st.misfits > 3 then return; end
  local into = pos % SIXTEENTH;
  if into < SIXTEENTH // 5 or into > SIXTEENTH - SIXTEENTH // 5 then return; end
  local at = st.abs - into + SIXTEENTH // 2;              -- the middle of this 16th
  local function startFromLight() return at - SIXTEENTH // 2 - (st.mpcBar * STEPS + step - 1) * SIXTEENTH; end
  if lit and (not st.phase or ((at - st.phase) // SIXTEENTH) % STEPS ~= step - 1) then
    -- No start known, or the light is on another step of the bar than reckoned: it's right.
    st.phase, st.seen = startFromLight(), {};
    if not st.lightTold then st.lightTold = true; log("steps: the playhead, from the MPC's light"); end
  end
  if lit then st.passStart = startFromLight(); end        -- while the length is unknown: this pass
  if not st.phase then return; end
  st.seen[#st.seen + 1] = { at = at, bar = st.mpcBar, step = step, lit = lit };
  if #st.seen > 40 then table.remove(st.seen, 1); end
  local fits, shortest = lengthsThatFit();
  if fits == 0 then
    -- It doesn't add up: the clip started again unheard or changed, or the MPC's step buttons
    -- aren't on the bar counted (a page turned past the clip's end). Learn again, from bar 1.
    st.misfits = st.misfits + 1;
    log("steps: the MPC's light doesn't fit the clip's length and start; looking again" ..
      (st.misfits > 3 and " (no more: the playhead follows the launches alone)" or ""));
    st.clipBars, st.minBars, st.seen = nil, nil, {};
    if lit then st.phase, st.seen = startFromLight(), { { at = at, bar = st.mpcBar, step = step, lit = true } };
    else st.phase, st.passStart = nil, nil; end
    local jobs = { { kind = "home", presses = HOME_PRESSES, settle = HOME_TICKS } };
    for _, job in ipairs(st.stepJobs) do if job.kind == "tap" then jobs[#jobs + 1] = job; end end
    st.stepJobs, st.mpcBarKnown = jobs, false;
    readPair();
    barsChanged();
  elseif not st.clipBars and fits == 1 then
    st.clipBars = shortest;
    log("steps: the clip is " .. shortest .. " bar" .. (shortest == 1 and "" or "s"));
    barsChanged();
  elseif not st.clipBars and shortest > (st.minBars or 0) then
    local before = barLimit();
    st.minBars = shortest;
    if barLimit() ~= before then barsChanged(); else keepClipLength(); end
  end
end

-- Step i of the bar the MPC shows: the MPC's light, kept for the slot it falls on. pos: the
-- sequence's position, read just before, when this is a look under the playhead.
local function readStep(i, pos)
  local t0 = now();
  local ok, c = pcall(function() return mpc.controlSurface.stepSequencer.LightRGBColour(i); end);
  cost("light", t0);
  if not ok then report("stepSequencer.LightRGBColour", false, c); return; end
  local hex = tostring(c):match("%x%x%x%x%x%x");
  hex = hex and hex:lower();
  local looks = st.barLooks[st.mpcBar];
  if not looks then looks = {}; st.barLooks[st.mpcBar] = looks; end
  if hex == GREEN then
    -- The playhead is there (stopped: where it rests). Note or not, it doesn't say: as it was.
    if sequencerFlag("Playing") then lightSeen(i, true, pos or trackPlayhead()); end
    if looks[i] ~= nil then return; end
    st.stepSoon[#st.stepSoon + 1] = { tick = st.ticks + 10, bar = st.mpcBar, step = i };
    hex = "ffffff";                                          -- till then, empty
  elseif pos then
    lightSeen(i, false, pos);
  end
  local look = (hex == nil or hex == "000000") and "dark" or (hex == "ffffff" and "empty") or "note";
  if looks[i] ~= look then
    looks[i] = look;
    local s = barSlot(st.mpcBar, i);
    if s then paintStep(s); end
  end
end

local function runStepJob()
  local job = st.stepJobs[1];
  if not job then return false; end
  if job.kind == "home" then
    job.left = job.left or job.presses;
    if job.left > 0 then
      if st.pressedAt == st.ticks then return true; end
      job.left = job.left - 1;
      pressPage(-1);
    end
    if job.left <= 0 then
      table.remove(st.stepJobs, 1);
      st.mpcBar, st.mpcBarKnown = 0, true;
      st.stepSettle = math.max(st.stepSettle, st.ticks + job.settle);
    end
    return true;
  end
  if not barExists(job.bar) then table.remove(st.stepJobs, 1); return true; end
  if job.bar ~= st.mpcBar then
    if st.pressedAt == st.ticks then return true; end         -- one page turn a tick
    pressPage(job.bar > st.mpcBar and 1 or -1);
    -- A tap straight after the last press lands on the new bar (MPC Live III, 2026-12-20).
    if job.kind ~= "tap" or job.bar ~= st.mpcBar then return true; end
  end
  if job.kind == "tap" then
    table.remove(st.stepJobs, 1);
    try("stepSequencer.Tap", function() mpc.controlSurface.stepSequencer.Tap(job.step); end);
    st.stepSoon[#st.stepSoon + 1] = { tick = st.ticks + 5, bar = job.bar, step = job.step };
    st.stepSoon[#st.stepSoon + 1] = { tick = st.ticks + 15, bar = job.bar, step = job.step };
    return true;
  end
  if st.ticks < st.stepSettle then return true; end
  for _ = 1, READS_A_TICK do
    job.next = (job.next or 0) + 1;
    readStep(job.next);
    if job.next >= STEPS then table.remove(st.stepJobs, 1); break; end
  end
  return true;
end

local function lastHitPad()
  local t0 = now();
  local ok, v = pcall(function() return mpc.controlSurface.pads.LastHitPad(); end);
  cost("lastPad", t0);
  return ok and math.tointeger(v) or nil;
end

-- A clip to show from scratch: its first two bars, its length as known, the MPC's step buttons
-- sent to bar 1. Since loading, the first time presses Prev 16 times (surely reaching bar 1,
-- with a moment for the odd lights a press on bar 1 leaves); after that just enough.
local function clipSelected(key)
  st.barLooks, st.stepSoon, st.playStep = {}, {}, nil;
  st.stepPair, st.homeBar = 0, 0;
  st.clipKey = key;
  local known = key and st.clipLengths[key];
  st.clipBars, st.minBars = known and known.bars, known and known.seen;
  st.sounding, st.phase, st.phaseFrom, st.seen, st.misfits, st.passStart = nil, nil, nil, {}, 0, nil;
  if st.mpcBarKnown then
    st.stepJobs = { { kind = "home", presses = st.mpcBar, settle = TURN_TICKS } };
  else
    st.stepJobs = { { kind = "home", presses = HOME_PRESSES, settle = HOME_TICKS } };
  end
  readPair();
end

local function enterSteps()
  if st.snapMode then st.snapMode = false; end
  st.steps = true;
  pcall(function() st.stepBank = math.tointeger(mpc.controlSurface.pads.CurrentBank.value) % 4; end);
  st.stepPad = lastHitPad();
  st.sessionEchoUntil = st.ticks + 15;
  showLayout(0, 0);
  st.layout, st.faderBank = "session", nil;
  routeGrid(true);
  routeStepPads(true);
  local _, mode = pcall(function() return mpc.controlSurface.stepSequencer.GetCurrentMode(); end);
  log("steps: the MPC's step sequencer (" .. tostring(mode) .. "), last hit pad " .. tostring(st.stepPad));
  local key = selectedClip();
  if not st.mpcBarKnown or key ~= st.clipKey then
    clipSelected(key);
  else
    -- The same clip as last time: where it was left, as it was read, read again.
    st.stepSoon, st.playStep, st.stepJobs, st.sounding = {}, nil, {}, nil;
    readPair();
  end
  paintStepView();
  paintButtons();
  relightAll();
end

local function leaveSteps()
  if not st.steps then return; end
  routeStepPads(false);
  st.steps, st.playStep, st.stepJobs, st.stepSoon = false, nil, {}, {};
  log("steps: off");
  paintPads(); paintScenes(); paintButtons();
end

local function tapSlot(s)
  local bar = slotBar(s);
  if not barExists(bar) then return; end
  -- Show the change at once; the MPC's light says what it really is a moment later.
  local looks = st.barLooks[bar];
  if not looks then looks = {}; st.barLooks[bar] = looks; end
  looks[slotStep(s)] = (looks[slotStep(s)] == "note") and "empty" or "note";
  paintStep(s);
  st.homeBar = bar;
  -- Taps go before any reads still to come, in the order they were made.
  local at = 1;
  while st.stepJobs[at] and st.stepJobs[at].kind == "tap" do at = at + 1; end
  table.insert(st.stepJobs, at, { kind = "tap", bar = bar, step = slotStep(s) });
  if at == 1 then runStepJob(); end
end

local function stepBank(bank)
  if bank < 0 or bank > 3 or bank == st.stepBank then return; end
  st.stepBank = bank;
  routeStepPads(true);
  log("steps: pads of bank " .. string.char(65 + bank));
  paintStepView();
end

local function stepPage(name)
  local pair = st.stepPair + ((name == "LEFT") and -1 or 1);
  if pair < 0 or not barExists(pair * 2) then return; end
  st.stepPair, st.homeBar, st.playStep = pair, pair * 2, nil;
  log(string.format("steps: bars %d-%d", pair * 2 + 1, pair * 2 + 2));
  readPair();
  paintStepView();
  paintButtons();
end

-- Whether the selected clip plays (or plays out its bar before it stops): its cell's state if it
-- is in the window, else the MPC's word.
local function selectedSounding()
  local c, r = tostring(st.clipKey):match("^(%-?%d+):(%-?%d+)$");
  c, r = tonumber(c), tonumber(r);
  if not c then return false; end
  local ok, state = pcall(function()
    local a = aperture();
    local col, row = c - a.ToGlobalColumn(0), r - a.ToGlobalRow(0);
    if col < 0 or col >= COLS or row < 0 or row >= ROWS then return nil; end
    return clip(col, row).State.value;
  end);
  if ok and state ~= nil then return state == S.Playing or state == S.WillStopPlaying; end
  local ok2, playing = pcall(function() return mpc.clipMatrix.ClipIsPlaying(c, r); end);
  return ok2 and truthy(playing);
end

-- The playhead: the slot the selected clip is on, and now and then a look at the MPC's light
-- under it (see "Where the clips are").
local function followPlayhead()
  local step = nil;
  if sequencerFlag("Playing") then
    local pos = trackPlayhead();
    local sounding = pos ~= nil and selectedSounding();
    if sounding and st.sounding == false then
      -- It went to playing; a clip outside the window has no listener to say where: this bar.
      local start, line = clipStart(st.clipKey), st.abs - pos % BAR;
      if not start or start < line then st.launches[st.clipKey] = line; end
    end
    st.sounding = sounding;
    local start = clipStart(st.clipKey);
    if start ~= st.phaseFrom then
      st.phaseFrom = start;
      if start then st.phase, st.seen, st.passStart = start, {}, nil; end
    end
    -- A look at the light, when one is due, the MPC's page is settled and the playhead isn't near
    -- a step's edge (else at the next chance, 3 ticks on).
    local into = pos and pos % SIXTEENTH;
    if sounding and st.ticks >= st.lookAt and not st.stepJobs[1] and st.mpcBarKnown
       and st.ticks >= st.stepSettle and into >= SIXTEENTH // 4 and into <= SIXTEENTH - SIXTEENTH // 4 then
      local s = st.phase and ((st.abs - st.phase) // SIXTEENTH) % STEPS + 1 or (pos % BAR) // SIXTEENTH + 1;
      readStep(s, pos);
      st.lookAt = st.ticks + ((st.phase and st.clipBars) and WATCH_TICKS or LEARN_TICKS);
    end
    if sounding and st.phase then
      -- Its length unknown, the clip is counted from the latest start known (it may have looped).
      local from = st.clipBars and st.phase or math.max(st.phase, st.passStart or st.phase);
      local e = (st.abs - from) // SIXTEENTH;
      if e >= 0 then
        if st.clipBars then e = e % (st.clipBars * STEPS); end
        step = barSlot(e // STEPS, e % STEPS + 1);
      end
    end
  else
    st.transportOn = false;
  end
  if step ~= st.playStep then
    local was = st.playStep;
    st.playStep = step;
    if was then paintStep(was); end
    if step then paintStep(step); end
  end
end

-- Each tick in the step view: a job (a page turn, 8 reads or a tap), else a tapped step read
-- again or one step of the shown bar; the last hit pad every fourth tick; the playhead every third.
local function stepTick()
  if not st.steps then return; end
  local t = st.ticks;
  if not runStepJob() then
    if st.mpcBar ~= st.homeBar and barExists(st.homeBar) then
      st.stepJobs[1] = { kind = "read", bar = st.homeBar };   -- back to rest, and look again
    elseif t >= st.stepSettle then
      local read = nil;
      for k, soon in ipairs(st.stepSoon) do
        if soon.tick <= t then
          table.remove(st.stepSoon, k);
          if soon.bar == st.mpcBar then read = soon.step; end
          break;
        end
      end
      if not read and t % 5 == 0 then st.stepCursor = st.stepCursor % STEPS + 1; read = st.stepCursor; end
      if read then readStep(read); end
    end
  end
  if t % 10 == 5 then
    local key = selectedClip();
    if key ~= st.clipKey then
      log("steps: another clip selected");
      clipSelected(key); paintStepView(); paintButtons();
      return;
    end
  end
  if t % 4 == 0 then
    local pad = lastHitPad();
    if pad ~= st.stepPad then
      st.stepPad = pad;
      paintStepPads();
      readPair();
    end
  end
  if t % 3 == 0 then followPlayhead(); end
end

-- The track changed: its clip may be another length, and the MPC's page may have moved.
local function stepsTrackMoved()
  clipSelected(selectedClip());
  paintStepView();
  paintButtons();
end

local function stepGridPad(col, row)
  local s = slotAt(col, row);
  if s then tapSlot(s); end
end

local PRESS = {
  PLAY = function() if st.held.SHIFT then mpc.sequencer.TogglePlayStart(); else mpc.sequencer.TogglePlay(); end end,
  RECORD = function() if st.held.SHIFT then mpc.sequencer.Overdub(); else mpc.sequencer.Record(); end end,
  UP = function() if st.steps then stepBank(st.stepBank - 1); else arrow("UP"); end end,
  DOWN = function() if st.steps then stepBank(st.stepBank + 1); else arrow("DOWN"); end end,
  LEFT = function() if st.steps then stepPage("LEFT"); else arrow("LEFT"); end end,
  RIGHT = function() if st.steps then stepPage("RIGHT"); else arrow("RIGHT"); end end,
  QUANTISE = function()
    local q = mpc.sequencer.quantiser;
    q.Enabled.value = not truthy(q.Enabled.value);
  end,
  FIXEDLENGTH = function()
    leaveSteps();
    st.snapMode = not st.snapMode;
    log("snapshots: " .. (st.snapMode and "on" or "off"));
    paintPads(); paintScenes();
  end,
  RECARM = function() setTrackMode("recArm"); end,
  MUTE = function() setTrackMode("mute"); end,
  SOLO = function() setTrackMode("solo"); end,
  STOPCLIP = function()
    if st.held.SHIFT then mpc.clipMatrix.StopAllClips(); else setTrackMode("stop"); end
  end,
  VOLUME = function() leaveSteps(); faderButton(BANK.volume); end,
  PAN = function() leaveSteps(); faderButton(BANK.pan); end,
  SENDS = function() leaveSteps(); faderButton(BANK.sends); end,
  DEVICE = function() leaveSteps(); faderButton(BANK.device); end,
  SESSION = function()
    if st.steps then
      leaveSteps();
      log("Launchpad shows: session (Session, from the step view)");
    elseif st.layout ~= "session" then
      showSession();
    end
  end,
  DUPLICATE = function() st.duplicateFrom = nil; end,
};
local RELEASE = {
  DUPLICATE = function()
    local from = st.duplicateFrom;
    st.duplicateFrom = nil;
    if from then paintClip(from % COLS, from // COLS); end
  end,
};

local function button(name, down)
  st.held[name] = down or nil;
  local fn = (down and PRESS or RELEASE)[name];
  if fn then try(name, fn); end
  paintButtons();
end

-- The Launchpad says which layout it shows whenever that changes: F0 00 20 29 02 0E 00
-- <layout> <page> 00 F7.
-- The Launchpad's own sequencer: its notes go to the MPC's track, not the script.
local function ownSequencer()
  st.layout, st.faderBank = "sequencer", nil;
  st.held.SHIFT = nil;          -- the Launchpad keeps Shift's release to itself there
  routeGrid(false);
  log("Launchpad shows: its own sequencer");
  paintButtons();
end

-- Sequencer opens the step view, and in the step view it stays there. The Launchpad goes to its
-- own sequencer when Sequencer is pressed, so the script puts it back on Session, where the step
-- view is drawn. Session (CC 93, which the Launchpad sends although it already shows Session) goes
-- back to the clips; Note, Chord, Custom and the fader buttons leave the step view for those.
-- Shift + Sequencer is the Launchpad's own sequencer.
local function layoutChanged(layout, page)
  local name = LAYOUT_NAMES[layout] or ("layout " .. layout);
  if st.steps then
    if name == "session" then
      -- The Launchpad answering the step view's own switch to Session; a later one (from a
      -- layout the Launchpad went to by itself) closes the step view.
      if st.ticks >= st.sessionEchoUntil then leaveSteps(); else relightAll(); end
      return;
    end
    if name == "sequencer" and not st.held.SHIFT then
      -- Sequencer again: still the step view.
      st.sessionEchoUntil = st.ticks + 15;
      showLayout(0, 0);
      relightAll();
      log("steps: Sequencer again, still the step view");
      return;
    end
    leaveSteps();
    if name == "sequencer" then ownSequencer(); return; end
  elseif name == "sequencer" and st.layout ~= "sequencer" then
    if st.held.SHIFT then ownSequencer(); else enterSteps(); end
    return;
  end
  if name == st.layout and (layout ~= 1 or page == st.faderBank) then return; end
  st.layout, st.faderBank = name, (layout == 1) and page or nil;
  routeGrid(name == "session" or name == "faders");
  log("Launchpad shows: " .. name .. (layout == 1 and (" " .. page) or ""));
  paintButtons();
end

-----------------------------------------------------------------------------------------------
-- MPC entry points
-----------------------------------------------------------------------------------------------

function launchpadProMk3.HandleMIDINoteOn(channel, note, velocity)
  if not st.loaded then return; end
  if velocity == 0 then return launchpadProMk3.HandleMIDINoteOff(channel, note, velocity); end
  if channel ~= CH.static then return; end
  if st.steps then
    local col, row = padPlace(note);
    if col then stepGridPad(col, row); end
    return;
  end
  handlePad(note);
end

function launchpadProMk3.HandleMIDINoteOff(channel, note, velocity)
end

function launchpadProMk3.HandleMIDICC(channel, cc, value)
  if not st.loaded then return; end
  if channel == CH.fader then faderMoved(cc, value); return; end
  if channel ~= CH.static then return; end
  local row = sceneRow(cc);
  if row then
    if value > 0 then
      if st.steps then stepBank(row); else handleScene(row); end
    end
  elseif cc >= SELECT and cc < SELECT + COLS then
    if value > 0 then handleTrackButton(cc - SELECT); end
  elseif BUTTON[cc] then
    button(BUTTON[cc], value > 0);
  end
end

function launchpadProMk3.HandleMIDISysex(bytes)
  if not st.loaded or type(bytes) ~= "string" then return; end
  if bytes:byte(1) == 0xF0 then bytes = bytes:sub(2); end
  if bytes:byte(#bytes) == 0xF7 then bytes = bytes:sub(1, -2); end
  st.answered = true;
  if bytes:sub(1, #HEADER) == HEADER then
    if bytes:byte(#HEADER + 1) == SX.LAYOUT and #bytes >= #HEADER + 3 then
      layoutChanged(bytes:byte(#HEADER + 2), bytes:byte(#HEADER + 3));
    end
  elseif bytes:sub(1, 1) == "\126" and bytes:byte(3) == 6 and bytes:byte(4) == 2 and #bytes >= 15 then
    -- The device inquiry's answer: 7E 00 06 02 00 20 29 13 01 00 00 <version, 4 digits>.
    local v = bytes:sub(-4);
    st.firmware = string.format("%d%d%d%d", v:byte(1), v:byte(2), v:byte(3), v:byte(4));
    log("Launchpad Pro MK3, firmware " .. st.firmware .. (bytes:byte(9) == 0x11 and " (bootloader)" or ""));
  end
end

-- Into DAW mode, on the clips. Said again a second later if the Launchpad hasn't answered: the
-- first messages after a USB MIDI port opens can be lost.
local function greet()
  try("inquiry", function() launchpadProMk3.midiOut.SendMIDISysex(string.char(0x7E, 0x7F, 0x06, 0x01), DAW); end);
  sysex(SX.DAW_MODE, string.char(1));
  showLayout(0, 0);
  st.layout, st.faderBank = "session", nil;
  routeGrid(true);
  repaintAll();
end

function launchpadProMk3.HandleTimer()
  if not st.loaded then return; end
  st.ticks = st.ticks + 1;
  if st.ticks == SETTLE_TICKS and not st.answered then log("no answer yet: saying hello again"); greet(); end
  stepMorph();
  stepTick();
  if not st.steps and st.ticks % 6 == 0 then
    if sequencerFlag("Playing") then trackPlayhead(); else st.transportOn = false; end
  end
  if st.mixDirty then st.mixDirty = false; paintTrackButtons(); setupAllFaders(); end
  if st.drumsDirty then st.drumsDirty = false; paintDrums(); paintStepPads(); end
  if st.trackMoved then
    st.trackMoved = false;
    if st.steps then stepsTrackMoved(); end
  end
  flush();
end

local function teardown()
  if not st.loaded then return; end
  st.loaded = false;
  try("timer.Stop", function() launchpadProMk3.timer.Stop(); end);
  for _, l in ipairs(listened) do pcall(function() l[1]:stopListening(l[2]); end); end
  listened = {};
  routeStepPads(false);
  st.steps = false;
  routeSurface(false);
  try("SetHandleSysex off", function() launchpadProMk3.mappings.script.SetHandleSysex(false); end);
  try("clipMatrixAperture.Hide", function() aperture().Hide(); end);
end

function launchpadProMk3.OnLoad()
  teardown();
  -- A Launchpad plugged in starts on the clips, whatever it was left in. Snapshots stay.
  st.held, st.morph, st.duplicateFrom, st.ticks, st.answered = {}, nil, nil, 0, false;
  st.trackMode, st.snapMode, st.sendIndex, st.qlinkBank = "select", false, 1, 0;
  st.steps, st.stepJobs, st.stepSoon, st.playStep, st.costs = false, {}, {}, nil, {};
  st.abs, st.lastPos, st.transportOn, st.restartAt, st.launches = nil, nil, false, nil, {};
  for k in pairs(cellStates) do cellStates[k] = nil; end
  st.want = {};

  local ok, clipWorkflow = try("mpc.features.UseClipWorkflow", function() return mpc.features.UseClipWorkflow.value; end);
  if not ok or not truthy(clipWorkflow) then
    -- No clip matrix: every pad red, and nothing else.
    sysex(SX.DAW_MODE, string.char(1));
    showLayout(0, 0);
    for row = 0, ROWS - 1 do for col = 0, COLS - 1 do light(padNote(col, row), "static", P.red); end end
    st.sent = {};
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
  a.SetLabel("Launchpad Pro");
  a.MoveToColumn(0);
  a.MoveToRow(0);
  try("clipMatrixAperture.Show", function() a.Show(); end);

  st.loaded = true;
  routeSurface(true);
  try("SetHandleSysex", function() launchpadProMk3.mappings.script.SetHandleSysex(true); end);
  registerListeners();
  registerMixer();
  greet();
  flush();
  if not try("timer.Start", function() launchpadProMk3.timer.Start(TICK_MS); end) then log("no timer: lights follow only on changes"); end
  trackPlayhead();
  log("ready");
end

function launchpadProMk3.OnUnload()
  teardown();
  -- Back to standalone, as Novation asks of software that lets go (if the Launchpad is still
  -- there to hear it).
  sysex(SX.DAW_MODE, string.char(0));
end

log("script file loaded (" .. VERSION .. ")");
