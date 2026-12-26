-----------------------------------------------------------------------------------------------
-- apcKey25mk2.lua: the Akai APC Key 25 mk2 as a control surface for a standalone MPC.
--
-- Written by Easy_Spite_5119 and tested on an MPC Live (first generation); contributed to this
-- repository with permission. See docs/testing-apc-key-25-mk2.md for what has been tried.
--
--   pads, bottom four rows   the MPC's drum pads: the left 4x4 is bank A, the right 4x4 bank B.
--                            Each lights in the MPC pad's own colour, nearest in the APC's fixed
--                            palette, and follows it when the program changes.
--   pads, top row            left to right: Play (lit while playing), Rec (lit while recording
--                            or overdubbing), two spare, then Menu, Main, Undo and Copy, which
--                            hold the MPC's own buttons down while the pad is held.
--   knobs K1-K8              Q-Links. The MPC numbers its 16 Q-Links as a 4x4 grid, and each
--                            column of four is one bank of its four knobs: K1-K4 reach Q-Links
--                            13, 9, 5, 1 and K5-K8 reach 14, 10, 6, 2 (indices 12, 8, 4, 0 and
--                            13, 9, 5, 1). qlinks = { ... } in settings.txt picks others.
--   Play / Rec               play-stop (with Shift: play from the start) / record
--   Stop All Clips           stop
--   Shift                    holds the MPC's Shift
--   Up / Down                undo / redo
--   Left / Right             tap tempo / metronome on and off
--   Volume / Pan / Send /    the MPC's screens: Track Mixer / Pad Mixer / Track View /
--     Device                 Track Edit
--   Clip Stop / Solo / Mute  Next Sequence / Pad Mute / Track Mute
--   Rec Arm                  overdub
--   Select                   Main
--
-- The keybed and its own Sustain pedal are left alone: nothing here maps the Keys port, so it
-- reaches the MPC's normal MIDI input routing. Set that port to TRACK in Preferences > MIDI/Sync
-- and the track's Monitor to IN to play the current track from the keys.
--
-- Play and Rec have no LEDs in the hardware (the author opened his unit: there is nothing under
-- those two keys, though one page of Akai's protocol document lists them), which is why the two
-- indicators sit on the top row of pads instead.
--
-- The numbers above can be changed in settings.txt beside this file, which needs no re-signing;
-- see loadSettings.
-----------------------------------------------------------------------------------------------

local deviceName = "apcKey25mk2";   -- must match the file name: the MPC names the table after it
local device = apcKey25mk2;

-- Defaults; settings.txt overrides any of them.
local DEFAULTS = {
  channel = 1,                                  -- MIDI channel the APC's Control port sends on
  knobs = { 48, 49, 50, 51, 52, 53, 54, 55 },   -- CCs of the knobs K1-K8, in order
  qlinks = { 12, 8, 4, 0, 13, 9, 5, 1 },        -- the Q-Link index (0-15) each knob drives
  knobMode = "absolute",                        -- "absolute" (0-127, what the APC's pots send) or
                                                -- "relative" (endless: 1-63 up, 64-127 down)
  refreshMs = 500,                              -- how often the lights are refreshed, in ms
};
local SETTINGS_NAME = "settings.txt";

local cfg = {};        -- the settings in use, with channel counted from 0
local mapped = nil;    -- what OnLoad mapped, so teardown removes exactly that
local shiftHeld = false;
local heldButtons = {};  -- the MPC buttons this script is holding down, by id

local OUT = 0;         -- the APC's Control port

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

-- On MPC hardware, print goes to the journal: journalctl -u acvs.
local function log(msg)
  pcall(function() print(deviceName .. ": " .. tostring(msg)); end);
end

-- pcall(fn), with a failure logged the first time only for each label. Lets the script go on
-- when an MPC model or OS version doesn't have one of the calls below.
local failuresLogged = {};
local function try(label, fn, ...)
  local result = table.pack(pcall(fn, ...));
  if not result[1] and not failuresLogged[label] then
    failuresLogged[label] = true;
    log(label .. " failed: " .. tostring(result[2]));
  end
  return table.unpack(result, 1, result.n);
end

-- MPC state properties can be numbers where 0 means off, and Lua treats 0 as true.
local function truthy(v) return v ~= nil and v ~= false and v ~= 0; end

local function isMidiNumber(n) return math.type(n) == "integer" and n >= 0 and n <= 127; end

-- Where this script sits, for settings.txt. debug.getinfo gives the real path on the MPC; the
-- fallbacks are the Devices folders of the MPC models this script has been reported on
-- (/nvme: MPC XL, Live III; /storage: One+; /media/az01-internal-sd: MPC Live 1).
local function scriptFolders()
  local ok, source = pcall(function() return debug.getinfo(1, "S").source; end);
  local folder = ok and type(source) == "string" and source:match("^@(.*/)[^/]*$");
  local folders = {};
  if folder then folders[#folders + 1] = folder; end
  for _, root in ipairs({ "/nvme", "/storage", "/media/az01-internal-sd" }) do
    folders[#folders + 1] = root .. "/MPC Documents/Devices/APC Key 25 mk2/";
  end
  return folders;
end

-----------------------------------------------------------------------------------------------
-- The APC's lights
-----------------------------------------------------------------------------------------------

-- Pads: the note's channel picks the brightness (0 = 10 %, 6 = 100 %) and the velocity the colour
-- from the APC's fixed 128-colour palette. Round buttons: velocity 0 off, 1 on, 2 blinking.
local function send(channel, note, velocity)
  try("midiOut.SendMIDINoteOn", function() device.midiOut.SendMIDINoteOn(channel, note, velocity, OUT); end);
end

local function led(note, on)
  send(0, note, on and 127 or 0);
end

-- An MPC pad colour (0xRRGGBB) as the nearest colour in the APC's palette: black, white, or the
-- palette's saturated hue nearest the colour's own.
local function palette(v)
  local r, g, b = (v >> 16) & 255, (v >> 8) & 255, v & 255;
  local hi, lo = math.max(r, g, b), math.min(r, g, b);
  if hi < 20 then return 0; end                   -- off
  if hi - lo < hi * 0.25 then return 3; end       -- white
  local d, h = hi - lo;
  if hi == r then h = (60 * (g - b) / d) % 360;
  elseif hi == g then h = 60 * (b - r) / d + 120;
  else h = 60 * (r - g) / d + 240; end
  if h < 15 or h >= 345 then return 5;            -- red
  elseif h < 45 then return 9;                    -- orange
  elseif h < 75 then return 13;                   -- yellow
  elseif h < 165 then return 21;                  -- green
  elseif h < 200 then return 37;                  -- cyan
  elseif h < 255 then return 45;                  -- blue
  elseif h < 290 then return 49; end              -- purple
  return 53;                                      -- magenta
end

-- APC pad note -> MPC virtual pad (bank A then bank B), filled in by OnLoad.
local map = {};
for r = 0, 3 do
  for c = 0, 3 do
    map[r * 8 + c] = r * 4 + c;
    map[r * 8 + c + 4] = 16 + r * 4 + c;
  end
end

local function colour(note)
  local ok, value = try("pads.virtual.Colour", function()
    return mpc.controlSurface.pads.virtual[map[note]].Colour.value;
  end);
  if not ok or math.type(value) ~= "integer" then return; end
  local p = palette(value);
  if p == 0 then send(0, note, 3);                -- no colour: dim white, so the pad is findable
  else send(6, note, p); end
end

-- The top row: the two transport indicators, two spare pads, and the four that hold an MPC
-- button down. note = { the MPC button's id, the pad's colour }.
local EXTRA = { [36] = { "menu", 9 }, [37] = { "main", 45 }, [38] = { "undo", 13 }, [39] = { "copy", 49 } };
local SPARE = { 34, 35 };

-- The round buttons that have a light. 2 = blinking, which marks the function as active.
local LIT = { 64, 65, 66, 67, 68, 69, 70, 71, 82, 83, 84, 85, 86 };
-- The MPC screen each of them asks for (engineMode.RequestModeChange).
local MODES = { [68] = "Track Mixer", [69] = "Pad Mixer", [70] = "Track View", [71] = "Track Edit",
                [82] = "Next Sequence", [83] = "Pad Mute", [84] = "Track Mute", [86] = "Main Mode" };
-- Every note the script asks for: the round buttons, the top row, Shift, Play and Rec.
local SCRIPT_NOTES = { 64, 65, 66, 67, 68, 69, 70, 71, 81, 82, 83, 84, 85, 86, 91, 93, 98,
                       32, 33, 34, 35, 36, 37, 38, 39 };

local function buttonLeds()
  local ok, mode = try("engineMode.CurrentMode", function() return mpc.engineMode.CurrentMode.value; end);
  if not ok then mode = nil; end
  local gotMetronome, metronome = try("sequencer.MetronomeEnabled",
                                      function() return mpc.sequencer.MetronomeEnabled.value; end);
  local gotOverdub, overdub = try("sequencer.OverdubState",
                                  function() return mpc.sequencer.OverdubState.value; end);
  for _, n in ipairs(LIT) do
    local active = n ~= 86 and MODES[n] == mode;
    if n == 67 then active = gotMetronome and truthy(metronome); end
    if n == 85 then active = gotOverdub and truthy(overdub); end
    send(0, n, active and 2 or 1);
  end
end

-- Play green and Rec red on the top row, bright while the MPC is playing or recording.
local function transport()
  local gotPlaying, playing = try("sequencer.Playing", function() return mpc.sequencer.Playing.value; end);
  local gotRecording, recording = try("sequencer.RecordState", function()
    return truthy(mpc.sequencer.RecordState.value) or truthy(mpc.sequencer.OverdubState.value);
  end);
  send(gotPlaying and truthy(playing) and 6 or 0, 32, 21);
  send(gotRecording and truthy(recording) and 6 or 0, 33, 5);
  for note, e in pairs(EXTRA) do send(4, note, e[2]); end
  for _, note in ipairs(SPARE) do send(0, note, 3); end
end

-----------------------------------------------------------------------------------------------
-- Settings
-----------------------------------------------------------------------------------------------

-- settings.txt beside the script, read as Lua in an environment of its own (it can't reach the
-- MPC or this script; a bare word stands for itself, so words need no quotes). Any line may be
-- left out. For example:
--     channel = 1
--     knobs = { 48, 49, 50, 51, 52, 53, 54, 55 }
--     qlinks = { 12, 8, 4, 0, 13, 9, 5, 1 }
--     knobMode = absolute
--     refreshMs = 500
-- A value that doesn't make sense is ignored (the default stays) and logged.
local settingsReported;
local function loadSettings()
  local s = {};
  for k, v in pairs(DEFAULTS) do s[k] = v; end
  local notes = {};

  local env = setmetatable({}, { __index = function(_, name) return name; end });
  local chunk, err;
  for _, folder in ipairs(scriptFolders()) do
    local ok, loaded, loadErr = pcall(loadfile, folder .. SETTINGS_NAME, "t", env);
    if not ok then
      notes[#notes + 1] = "can't read " .. SETTINGS_NAME .. ": " .. tostring(loaded);
      break;
    elseif loaded then
      chunk = loaded;
      break;
    else
      err = loadErr;
    end
  end
  if not chunk and err and not tostring(err):find("cannot open", 1, true) then
    notes[#notes + 1] = SETTINGS_NAME .. " not understood: " .. tostring(err);
  end

  if chunk then
    local ran, runError = pcall(chunk);
    if not ran then
      notes[#notes + 1] = SETTINGS_NAME .. " not understood: " .. tostring(runError);
    else
      local function bad(name) notes[#notes + 1] = "ignored " .. name .. " = " .. tostring(rawget(env, name)); end
      local channel = rawget(env, "channel");
      if channel ~= nil then
        if math.type(channel) == "integer" and channel >= 1 and channel <= 16 then s.channel = channel;
        else bad("channel"); end
      end
      local knobs = rawget(env, "knobs");
      if knobs ~= nil then
        local good = type(knobs) == "table" and #knobs <= 16;
        if good then for i = 1, #knobs do good = good and isMidiNumber(knobs[i]); end end
        if good then s.knobs = knobs; else bad("knobs"); end
      end
      local qlinks = rawget(env, "qlinks");
      if qlinks ~= nil then
        local good = type(qlinks) == "table" and #qlinks <= 16;
        if good then
          for i = 1, #qlinks do
            good = good and math.type(qlinks[i]) == "integer" and qlinks[i] >= 0 and qlinks[i] <= 15;
          end
        end
        if good then s.qlinks = qlinks; else bad("qlinks"); end
      end
      local knobMode = rawget(env, "knobMode");
      if knobMode ~= nil then
        knobMode = tostring(knobMode):lower();
        if knobMode == "absolute" or knobMode == "relative" then s.knobMode = knobMode; else bad("knobMode"); end
      end
      local refreshMs = rawget(env, "refreshMs");
      if refreshMs ~= nil then
        if math.type(refreshMs) == "integer" and refreshMs >= 50 and refreshMs <= 5000 then s.refreshMs = refreshMs;
        else bad("refreshMs"); end
      end
    end
  end

  s.channel = s.channel - 1;   -- the MPC counts channels from 0
  cfg = s;
  local knobList = {};
  for i, cc in ipairs(s.knobs) do
    knobList[i] = tostring(cc) .. (s.qlinks[i] and ("->" .. s.qlinks[i]) or "->none");
  end
  local line = string.format("channel %d, lights every %d ms; Q-Link knobs %s (%s)",
                             s.channel + 1, s.refreshMs,
                             #knobList > 0 and table.concat(knobList, " ") or "none", s.knobMode);
  if #notes > 0 then line = line .. " [" .. table.concat(notes, "; ") .. "]"; end
  if line ~= settingsReported then settingsReported = line; log(line); end
end

-----------------------------------------------------------------------------------------------
-- The MPC's own buttons
-----------------------------------------------------------------------------------------------

-- Hold one of the MPC's buttons down while an APC pad or key is held, and let go on the release.
-- Both are remembered, so OnUnload can let go of anything still held.
local function hold(id)
  local ok = try("controlSurface." .. id .. ".Hold", function() mpc.controlSurface[id].Hold(); end);
  if ok then heldButtons[id] = true; end
end

local function release(id)
  if not heldButtons[id] then return; end
  heldButtons[id] = nil;
  try("controlSurface." .. id .. ".Release", function() mpc.controlSurface[id].Release(); end);
end

local function releaseAll()
  for id in pairs(heldButtons) do release(id); end
  shiftHeld = false;
end

-----------------------------------------------------------------------------------------------
-- Mappings
-----------------------------------------------------------------------------------------------

-- Undo exactly what mapAll did.
local function unmapAll()
  if not mapped then return; end
  local m = mapped;
  mapped = nil;

  for note, pad in pairs(map) do
    try("RemoveNoteToVirtualPad", function() device.mappings.pads.RemoveNoteToVirtualPad(m.channel, note); end);
    try("Colour:stopListening", function()
      mpc.controlSurface.pads.virtual[pad].Colour:stopListening(deviceName);
    end);
    led(note, false);
  end
  for _, note in ipairs(SCRIPT_NOTES) do
    try("RemoveNoteToScript", function() device.mappings.script.RemoveNoteToScript(m.channel, note); end);
    led(note, false);
  end
  local q = device.mappings.controlSurface and device.mappings.controlSurface.qlinks;
  if q then
    for _, cc in ipairs(m.qlinkCCs) do
      if m.knobMode == "relative" then
        try("RemoveInfiniteCCToQLink", function() q.RemoveInfiniteCCToQLink(m.channel, cc); end);
      else
        try("RemoveAbsoluteCCToQLink", function() q.RemoveAbsoluteCCToQLink(m.channel, cc); end);
      end
    end
  end
  for _, id in ipairs({ "Playing", "RecordState", "OverdubState" }) do
    try("sequencer." .. id .. ":stopListening", function() mpc.sequencer[id]:stopListening(deviceName); end);
  end
end

local function mapAll()
  unmapAll();
  local m = { channel = cfg.channel, knobMode = cfg.knobMode, qlinkCCs = {} };
  mapped = m;

  -- The pads play the MPC's pads, and each one watches its pad's colour.
  for note, pad in pairs(map) do
    try("AddNoteToVirtualPad", function() device.mappings.pads.AddNoteToVirtualPad(m.channel, note, pad); end);
    try("Colour:listen", function()
      mpc.controlSurface.pads.virtual[pad].Colour:listen(function() colour(note); end, deviceName);
    end);
    colour(note);
  end

  -- Everything the script handles itself.
  for _, note in ipairs(SCRIPT_NOTES) do
    try("AddNoteToScript", function() device.mappings.script.AddNoteToScript(m.channel, note); end);
  end

  -- The knobs.
  local q = device.mappings.controlSurface and device.mappings.controlSurface.qlinks;
  if not q then
    if #cfg.knobs > 0 then log("no Q-Link mapping on this MPC: knobs left as they are"); end
  else
    for i, cc in ipairs(cfg.knobs) do
      local index = cfg.qlinks[i];
      if index == nil then
        log("knob " .. i .. " CC " .. cc .. " has no Q-Link in qlinks: not mapped");
      else
        local ok;
        if cfg.knobMode == "relative" then
          ok = try("AddInfiniteCCToQLink", function() q.AddInfiniteCCToQLink(m.channel, cc, index); end);
        else
          ok = try("AddAbsoluteCCToQLink", function() q.AddAbsoluteCCToQLink(m.channel, cc, index); end);
        end
        if ok then m.qlinkCCs[#m.qlinkCCs + 1] = cc; end
      end
    end
  end

  -- The transport lights follow the MPC, not only the timer.
  for _, id in ipairs({ "Playing", "RecordState", "OverdubState" }) do
    try("sequencer." .. id .. ":listen", function()
      mpc.sequencer[id]:listen(function() transport(); end, deviceName);
    end);
  end
end

-----------------------------------------------------------------------------------------------
-- What the APC's buttons do
-----------------------------------------------------------------------------------------------

local function play()
  if shiftHeld then try("sequencer.TogglePlayStart", function() mpc.sequencer.TogglePlayStart(); end);
  else try("sequencer.TogglePlay", function() mpc.sequencer.TogglePlay(); end); end
end

local ACTIONS = {
  [91] = play,                                                                                -- Play
  [32] = play,                                                                                -- Play indicator pad
  [93] = function() try("sequencer.Record", function() mpc.sequencer.Record(); end); end,     -- Rec
  [33] = function() try("sequencer.Record", function() mpc.sequencer.Record(); end); end,     -- Rec indicator pad
  [85] = function() try("sequencer.Overdub", function() mpc.sequencer.Overdub(); end); end,   -- Rec Arm
  [81] = function() try("sequencer.Stop", function() mpc.sequencer.Stop(); end); end,         -- Stop All Clips
  [64] = function() try("commandManager.Undo", function() mpc.commandManager.Undo(); end); end,   -- Up
  [65] = function() try("commandManager.Redo", function() mpc.commandManager.Redo(); end); end,   -- Down
  [66] = function() try("tapTempo.Press", function() mpc.controlSurface.tapTempo.Press(); end); end,  -- Left
  [67] = function()                                                                           -- Right
    try("sequencer.MetronomeEnabled", function()
      local on = mpc.sequencer.MetronomeEnabled;
      on.value = not truthy(on.value);
    end);
  end,
};

-----------------------------------------------------------------------------------------------
-- Entry points the MPC calls
-----------------------------------------------------------------------------------------------

function device.HandleMIDINoteOn(channel, note, velocity)
  if channel ~= cfg.channel then return; end
  if EXTRA[note] then hold(EXTRA[note][1]); return; end
  if note == 98 then shiftHeld = true; hold("shift"); return; end
  local action = ACTIONS[note];
  if action then action(); return; end
  if MODES[note] then
    try("engineMode.RequestModeChange", function() mpc.engineMode.RequestModeChange(MODES[note]); end);
  end
end

function device.HandleMIDINoteOff(channel, note, velocity)
  if channel ~= cfg.channel then return; end
  if EXTRA[note] then release(EXTRA[note][1]); end
  if note == 98 then shiftHeld = false; release("shift"); end
end

-- Nothing here maps a CC to the script (the knobs go straight to the Q-Links), but answer the
-- calls in case the MPC makes them.
function device.HandleMIDICC() end
function device.HandleMIDISysex() end

function device.HandleTimer()
  for note in pairs(map) do colour(note); end
  buttonLeds();
  transport();
end

function device.OnLoad()
  releaseAll();
  loadSettings();   -- again, so an edited settings.txt applies when the APC is replugged
  mapAll();
  transport();
  buttonLeds();
  try("timer.Start", function() device.timer.Start(cfg.refreshMs); end);
  try("ui.ShowTUIFeedback", function() mpc.ui.ShowTUIFeedback("APC Key 25 mk2 loaded"); end);
  log("ready");
end

function device.OnUnload()
  try("timer.Stop", function() device.timer.Stop(); end);
  unmapAll();
  for _, n in ipairs(LIT) do led(n, false); end
  releaseAll();
end

-- Runs when the MPC reads this file: proves it was found and its signature accepted, whether or
-- not an APC is plugged in.
log("script file loaded");
loadSettings();
