-----------------------------------------------------------------------------------------------
-- mpkMiniPlusTransport.lua: the Akai MPK mini Plus's transport buttons and four of its knobs
-- for a standalone MPC.
--
-- The MPK's keys and pads are left alone: nothing here maps a note, so they reach the MPC's
-- normal MIDI input routing (the current track) as before. Only the CCs below are taken.
--
--   transport button   CC (default)   does on the MPC
--   << (back)          115            jump back a beat (or a bar: stepBy = bar)
--   >> (forward)       116            jump forward a beat (or a bar)
--   Stop               117            stop
--   Play               118            play (does nothing while already playing, like the MPC's Play)
--   Rec                119            overdub, like the MPC's Overdub button (recButton = record:
--                                     the MPC's Rec instead, which primes; Play then records)
--
--   knobs K1-K8        CC 70-77       Q-Links Q1-Q8 (absolute; knobMode = relative for endless).
--                                     The MPC numbers its 16 Q-Links as a 4x4 grid, and each
--                                     column of four is one bank of its four knobs: Q1-Q4 are
--                                     indices 12, 8, 4, 0 and Q5-Q8 are 13, 9, 5, 1 (MPC One+,
--                                     3.11.0.12). qlinks = { ... } picks other indices.
--
-- A button acts when its CC arrives with a value above 0 (the press); the release (value 0) is
-- ignored. Every number above can be changed in settings.txt beside this file, which needs no
-- re-signing; see loadSettings.
-----------------------------------------------------------------------------------------------

local deviceName = "mpkMiniPlusTransport"; -- must match the file name: the MPC names the table after it
local device = mpkMiniPlusTransport;

-- Defaults; settings.txt overrides any of them.
local DEFAULTS = {
  channel = 1,                       -- MIDI channel the MPK sends on, 1-16 (its global channel)
  prevCC = 115, nextCC = 116, stopCC = 117, playCC = 118, recCC = 119,
  knobs = { 70, 71, 72, 73, 74, 75, 76, 77 },   -- CCs of the knobs K1-K8, in order
  qlinks = { 12, 8, 4, 0, 13, 9, 5, 1 },        -- the Q-Link index (0-15) each knob drives:
                                                -- Q1-Q4 then Q5-Q8 (two columns of the grid)
  knobMode = "absolute",             -- "absolute" (0-127) or "relative" (endless: 1-63 up, 64-127 down)
  stepBy = "beat",                   -- what << and >> jump by: "beat" or "bar"
  recButton = "overdub",             -- what Rec does: "overdub" or "record"
  debug = false,                     -- true: log the Q-Links and every change of their values
};
local SETTINGS_NAME = "settings.txt";

local cfg = {};          -- the settings in use, with channel counted from 0
local mapped = nil;      -- what OnLoad mapped, so teardown removes exactly that

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

-- On MPC hardware, print goes to the journal: journalctl -u acvs.
local function log(msg)
  pcall(function() print(deviceName .. ": " .. tostring(msg)); end);
end

-- pcall(fn), with a failure logged the first time only for each label.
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

local function scriptFolder()
  local ok, source = pcall(function() return debug.getinfo(1, "S").source; end);
  local folder = ok and type(source) == "string" and source:match("^@(.*/)[^/]*$");
  return folder or "/nvme/MPC Documents/Devices/MPK mini Plus/";
end

local function isMidiNumber(n) return math.type(n) == "integer" and n >= 0 and n <= 127; end

-----------------------------------------------------------------------------------------------
-- Settings
-----------------------------------------------------------------------------------------------

-- settings.txt beside the script, read as Lua in an environment of its own (it can't reach the
-- MPC or this script; a bare word stands for itself, so words need no quotes). Any line may be
-- left out. For example:
--     channel = 1
--     prevCC = 115
--     nextCC = 116
--     stopCC = 117
--     playCC = 118
--     recCC = 119
--     knobs = { 70, 71, 72, 73, 74, 75, 76, 77 }
--     qlinks = { 12, 8, 4, 0, 13, 9, 5, 1 }
--     knobMode = absolute
--     stepBy = beat
--     recButton = overdub
--     debug = false
-- A value that doesn't make sense is ignored (the default stays) and logged.
local settingsReported;
local function loadSettings()
  local s = {};
  for k, v in pairs(DEFAULTS) do s[k] = v; end
  local notes = {};

  local env = setmetatable({}, { __index = function(_, name) return name; end });
  local ok, chunk, err = pcall(loadfile, scriptFolder() .. SETTINGS_NAME, "t", env);
  if not ok then
    notes[#notes + 1] = "can't read " .. SETTINGS_NAME .. ": " .. tostring(chunk);
  elseif not chunk then
    if not tostring(err):find("cannot open", 1, true) then
      notes[#notes + 1] = SETTINGS_NAME .. " not understood: " .. tostring(err);
    end
  else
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
      for _, name in ipairs({ "prevCC", "nextCC", "stopCC", "playCC", "recCC" }) do
        local v = rawget(env, name);
        if v ~= nil then
          if isMidiNumber(v) or v == "off" then s[name] = v; else bad(name); end
        end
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
      local debug_ = rawget(env, "debug");
      if debug_ ~= nil then
        if type(debug_) == "boolean" then s.debug = debug_; else bad("debug"); end
      end
      local recButton = rawget(env, "recButton");
      if recButton ~= nil then
        recButton = tostring(recButton):lower();
        if recButton == "overdub" or recButton == "record" then s.recButton = recButton; else bad("recButton"); end
      end
      local stepBy = rawget(env, "stepBy");
      if stepBy ~= nil then
        stepBy = tostring(stepBy):lower();
        if stepBy == "beat" or stepBy == "bar" then s.stepBy = stepBy; else bad("stepBy"); end
      end
    end
  end

  s.channel = s.channel - 1;   -- the MPC counts channels from 0
  cfg = s;
  local knobList = {};
  for i, cc in ipairs(s.knobs) do
    knobList[i] = tostring(cc) .. (s.qlinks[i] and ("->" .. s.qlinks[i]) or "->none");
  end
  local line = string.format(
    "channel %d, << %s, >> %s, stop %s, play %s, rec %s (%s), jump by %s; Q-Link knobs %s (%s)",
    s.channel + 1, s.prevCC, s.nextCC, s.stopCC, s.playCC, s.recCC, s.recButton, s.stepBy,
    #knobList > 0 and table.concat(knobList, " ") or "none", s.knobMode);
  if s.debug then line = line .. "; debug on"; end
  if #notes > 0 then line = line .. " [" .. table.concat(notes, "; ") .. "]"; end
  if line ~= settingsReported then settingsReported = line; log(line); end
end

-----------------------------------------------------------------------------------------------
-- Transport
-----------------------------------------------------------------------------------------------

local function sequencer() return mpc.sequencer; end

-- Jump the playhead by one beat or bar, back (-1) or forward (+1). If the beat jump isn't there
-- on this MPC, the bar jump is used instead, so the button still does something.
local function jump(direction)
  local seq = sequencer();
  if cfg.stepBy == "beat" then
    if try("sequencer.JumpByBeat", function() seq.JumpByBeat(direction); end) then return; end
  end
  if try("sequencer.JumpByBar", function() seq.JumpByBar(direction); end) then return; end
  if direction < 0 then try("sequencer.BarBack", function() seq.BarBack(); end);
  else try("sequencer.BarForward", function() seq.BarForward(); end); end
end

local function play()
  local seq = sequencer();
  local ok, playing = try("sequencer.Playing", function() return seq.Playing.value; end);
  if ok and truthy(playing) then return; end   -- the MPC's own Play does nothing while playing
  try("sequencer.TogglePlay", function() seq.TogglePlay(); end);
end

local ACTIONS = {
  prevCC = function() jump(-1); end,
  nextCC = function() jump(1); end,
  stopCC = function() try("sequencer.Stop", function() sequencer().Stop(); end); end,
  playCC = play,
  recCC  = function()
    if cfg.recButton == "record" then try("sequencer.Record", function() sequencer().Record(); end);
    else try("sequencer.Overdub", function() sequencer().Overdub(); end); end
  end,
};
local actionForCC = {};   -- cc -> action, rebuilt by OnLoad

-----------------------------------------------------------------------------------------------
-- Mappings
-----------------------------------------------------------------------------------------------

-- Undo exactly what mapAll did.
local function unmapAll()
  if not mapped then return; end
  local m = mapped;
  mapped = nil;
  local script = device.mappings.script;
  for _, cc in ipairs(m.scriptCCs) do
    try("RemoveCCToScript", function() script.RemoveCCToScript(m.channel, cc); end);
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
  actionForCC = {};
end

local function mapAll()
  unmapAll();
  local m = { channel = cfg.channel, knobMode = cfg.knobMode, scriptCCs = {}, qlinkCCs = {} };
  mapped = m;
  local taken = {};   -- a CC can go to one place only

  local script = device.mappings.script;
  for _, name in ipairs({ "prevCC", "nextCC", "stopCC", "playCC", "recCC" }) do
    local cc = cfg[name];
    if cc ~= "off" and not taken[cc] then
      taken[cc] = name;
      if try("AddCCToScript", function() script.AddCCToScript(m.channel, cc); end) then
        m.scriptCCs[#m.scriptCCs + 1] = cc;
        actionForCC[cc] = ACTIONS[name];
      end
    elseif cc ~= "off" then
      log(name .. " = " .. cc .. " is already " .. taken[cc] .. ": ignored");
    end
  end

  local q = device.mappings.controlSurface and device.mappings.controlSurface.qlinks;
  if not q then
    if #cfg.knobs > 0 then log("no Q-Link mapping on this MPC: knobs left as they are"); end
    return;
  end
  for i, cc in ipairs(cfg.knobs) do
    local index = cfg.qlinks[i];
    if index == nil then
      log("knob " .. i .. " CC " .. cc .. " has no Q-Link in qlinks: not mapped");
    elseif taken[cc] then
      log("knob " .. i .. " CC " .. cc .. " is already " .. taken[cc] .. ": not mapped");
    else
      taken[cc] = "knob " .. i;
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

-----------------------------------------------------------------------------------------------
-- Q-Link diagnostics (debug = true in settings.txt)
-----------------------------------------------------------------------------------------------

-- Logs how many Q-Links the MPC has and what each index controls, then every change of any
-- Q-Link's value. Turning the MPC's own Q-Link knobs shows which indices they are; turning a
-- mapped MPK knob shows which index it reaches.
local qlinkListening = {};
local function qlinkName(q)
  local ok, name = pcall(function() return q.TargetName.value; end);
  return ok and tostring(name) or "?";
end

local function stopQLinkDebug()
  for _, q in ipairs(qlinkListening) do
    try("ValueString:stopListening", function() q.ValueString:stopListening(deviceName); end);
  end
  qlinkListening = {};
end

local function startQLinkDebug()
  stopQLinkDebug();
  local qlinks = mpc.controlSurface and mpc.controlSurface.qlinks;
  local ok, n = try("qlinks.GetNumQLinks", function() return qlinks.GetNumQLinks(); end);
  if not ok or math.type(n) ~= "integer" then return; end
  log("debug: " .. n .. " Q-Links");
  for i = 0, n - 1 do
    local q = qlinks[i];
    if q then
      log(string.format("debug: Q-Link index %d: %s", i, qlinkName(q)));
      local listening = try("ValueString:listen", function()
        q.ValueString:listen(function(value)
          log(string.format("debug: Q-Link index %d (%s) = %s", i, qlinkName(q), tostring(value)));
        end, deviceName);
      end);
      if listening then qlinkListening[#qlinkListening + 1] = q; end
    end
  end
end

-----------------------------------------------------------------------------------------------
-- Entry points the MPC calls
-----------------------------------------------------------------------------------------------

function device.HandleMIDICC(channel, cc, value)
  if channel ~= cfg.channel or value == 0 then return; end   -- act on the press only
  local action = actionForCC[cc];
  if action then action(); end
end

-- Nothing here maps a note, but answer the calls in case the MPC makes them.
function device.HandleMIDINoteOn() end
function device.HandleMIDINoteOff() end

function device.OnLoad()
  loadSettings();   -- again, so an edited settings.txt applies when the MPK is replugged
  mapAll();
  if cfg.debug then startQLinkDebug(); else stopQLinkDebug(); end
  log("ready");
end

function device.OnUnload()
  stopQLinkDebug();
  unmapAll();
end

-- Runs when the MPC reads this file: proves it was found and its signature accepted, whether
-- or not an MPK is plugged in.
log("script file loaded");
loadSettings();
