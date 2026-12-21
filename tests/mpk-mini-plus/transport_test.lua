-- MPK mini Plus: transport CCs and knobs -> Q-Links.
-- Loads the real mpkMiniPlusTransport.lua against a small stand-in for the MPC and drives it.
-- Run from anywhere: lua tests/mpk-mini-plus/transport_test.lua   (or tests/run.sh mpk-mini-plus)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local scriptPath = root .. "/controllers/mpk-mini-plus/mpkMiniPlusTransport.lua";
local src = assert(io.open(scriptPath, "r")):read("a");

local realPrint = print;
local fails = 0;
local function check(what, ok)
  if not ok then fails = fails + 1; realPrint("  FAIL " .. what); end
end

-- settings: the text of settings.txt, or nil for none. Returns the device table, the calls the
-- script made, the stand-in's state and its log.
local function load_(settings, opts)
  opts = opts or {};
  local calls, logs = {}, {};
  local function rec(name) return function(...) calls[#calls + 1] = { name, ... }; end; end
  print = function(s) logs[#logs + 1] = tostring(s); end
  local state = { playing = false };
  local seq = {
    Playing = setmetatable({}, { __index = function() return state.playing; end }),
    TogglePlay = function() calls[#calls + 1] = { "TogglePlay" }; state.playing = not state.playing; end,
    Stop = function() calls[#calls + 1] = { "Stop" }; state.playing = false; end,
    Record = rec("Record"), Overdub = rec("Overdub"),
    JumpByBar = rec("JumpByBar"),
    BarBack = rec("BarBack"), BarForward = rec("BarForward"),
  };
  if not opts.noBeatJump then seq.JumpByBeat = rec("JumpByBeat"); end
  mpc = { sequencer = seq, controlSurface = opts.controlSurface };
  local folder = root .. "/tests/mpk-mini-plus/fixtures/" .. (settings and "custom" or "none");
  mpkMiniPlusTransport = {
    mappings = {
      script = { AddCCToScript = rec("AddCCToScript"), RemoveCCToScript = rec("RemoveCCToScript") },
      controlSurface = { qlinks = {
        AddAbsoluteCCToQLink = rec("AddAbsoluteCCToQLink"), RemoveAbsoluteCCToQLink = rec("RemoveAbsoluteCCToQLink"),
        AddInfiniteCCToQLink = rec("AddInfiniteCCToQLink"), RemoveInfiniteCCToQLink = rec("RemoveInfiniteCCToQLink"),
      } },
    },
  };
  -- The script reads settings.txt with loadfile from its own folder: give it this text instead.
  local realLoadfile = loadfile;
  loadfile = function(path, mode, env)
    if path == folder .. "/settings.txt" then
      if not settings then return nil, path .. ": cannot open"; end
      return load(settings, "=settings.txt", mode, env);
    end
    return realLoadfile(path, mode, env);
  end
  assert(load(src, "@" .. folder .. "/mpkMiniPlusTransport.lua"))();
  mpkMiniPlusTransport.OnLoad();
  loadfile = realLoadfile;
  print = realPrint;
  return mpkMiniPlusTransport, calls, state, logs;
end

local function has(calls, name, a, b, c)
  for _, call in ipairs(calls) do
    if call[1] == name and (a == nil or call[2] == a) and (b == nil or call[3] == b) and (c == nil or call[4] == c) then
      return true;
    end
  end
  return false;
end
local function count(calls, name)
  local n = 0;
  for _, call in ipairs(calls) do if call[1] == name then n = n + 1; end end
  return n;
end

-- Defaults: channel 1 (0), CC 115-119, knobs 70-73 absolute.
do
  local D, calls, state = load_(nil);
  for cc = 115, 119 do check("default: CC " .. cc .. " routed to the script", has(calls, "AddCCToScript", 0, cc)); end
  local q1to8 = { 12, 8, 4, 0, 13, 9, 5, 1 };   -- the MPC One+'s Q1-Q4, then Q5-Q8
  for i = 0, 7 do
    check("default: knob K" .. (i + 1) .. " on Q" .. (i + 1) .. " (index " .. q1to8[i + 1] .. ")",
          has(calls, "AddAbsoluteCCToQLink", 0, 70 + i, q1to8[i + 1]));
  end
  check("default: eight knobs", count(calls, "AddAbsoluteCCToQLink") == 8);
  check("default: no note is mapped", count(calls, "AddNoteToScript") == 0);

  for i = #calls, 1, -1 do calls[i] = nil; end
  D.HandleMIDICC(0, 118, 127);  check("play starts", state.playing and count(calls, "TogglePlay") == 1);
  D.HandleMIDICC(0, 118, 0);    check("play release does nothing", count(calls, "TogglePlay") == 1);
  D.HandleMIDICC(0, 118, 127);  check("play while playing does not stop", state.playing and count(calls, "TogglePlay") == 1);
  D.HandleMIDICC(0, 117, 127);  check("stop stops", not state.playing and count(calls, "Stop") == 1);
  D.HandleMIDICC(0, 119, 127);  check("rec overdubs", count(calls, "Overdub") == 1 and count(calls, "Record") == 0);
  D.HandleMIDICC(0, 115, 127);  check("<< jumps back a beat", has(calls, "JumpByBeat", -1));
  D.HandleMIDICC(0, 116, 127);  check(">> jumps forward a beat", has(calls, "JumpByBeat", 1));
  D.HandleMIDICC(1, 117, 127);  check("another channel is ignored", count(calls, "Stop") == 1);

  D.OnUnload();
  for cc = 115, 119 do check("unload: CC " .. cc .. " unrouted", has(calls, "RemoveCCToScript", 0, cc)); end
  for cc = 70, 77 do check("unload: knob CC " .. cc .. " off its Q-Link", has(calls, "RemoveAbsoluteCCToQLink", 0, cc)); end
  local before = #calls;
  D.HandleMIDICC(0, 118, 127);
  check("unloaded: nothing happens", #calls == before);
end

-- No beat jump on this MPC: falls back to the bar.
do
  local D, calls = load_(nil, { noBeatJump = true });
  D.HandleMIDICC(0, 115, 127);
  check("no JumpByBeat: << jumps a bar", has(calls, "JumpByBar", -1));
end

-- Settings: another channel, CCs, relative knobs, jump by bar.
do
  local D, calls, _, logs = load_([[
channel = 3
prevCC = 20
nextCC = 21
recCC = off
knobs = { 1, 2 }
qlinks = { 13, 9 }
knobMode = relative
stepBy = bar
]]);
  check("custom: << on CC 20, channel 3", has(calls, "AddCCToScript", 2, 20));
  check("custom: rec off", not has(calls, "AddCCToScript", 2, 119));
  check("custom: stop still default", has(calls, "AddCCToScript", 2, 117));
  check("custom: relative knob 1", has(calls, "AddInfiniteCCToQLink", 2, 1, 13));
  check("custom: relative knob 2", has(calls, "AddInfiniteCCToQLink", 2, 2, 9));
  check("custom: only two knobs", count(calls, "AddInfiniteCCToQLink") == 2 and count(calls, "AddAbsoluteCCToQLink") == 0);
  D.HandleMIDICC(2, 21, 127);
  check("custom: >> jumps a bar", has(calls, "JumpByBar", 1) and not has(calls, "JumpByBeat"));
  local logged = false;
  for _, l in ipairs(logs) do if l:find("channel 3", 1, true) then logged = true; end end
  check("custom: the settings in use are logged", logged);
  D.OnUnload();
  check("custom: relative knobs unmapped", has(calls, "RemoveInfiniteCCToQLink", 2, 1));
end

-- Nonsense in settings.txt: ignored, defaults stay, the reason is logged.
do
  local _, calls, _, logs = load_("channel = 40\nplayCC = 300\nknobMode = sideways\n");
  check("bad: channel stays 1", has(calls, "AddCCToScript", 0, 118));
  check("bad: knobs stay absolute", has(calls, "AddAbsoluteCCToQLink", 0, 70, 12));
  local logged = false;
  for _, l in ipairs(logs) do if l:find("ignored channel", 1, true) then logged = true; end end
  check("bad: the reason is logged", logged);
end

-- recButton = record: Rec is the MPC's Rec.
do
  local D, calls = load_("recButton = record\n");
  D.HandleMIDICC(0, 119, 127);
  check("recButton = record: rec records", count(calls, "Record") == 1 and count(calls, "Overdub") == 0);
end

-- A knob without a Q-Link, and a bad qlinks list.
do
  local _, calls = load_("knobs = { 70, 71, 72 }\nqlinks = { 3, 2 }\n");
  check("short qlinks: knobs 1-2 mapped", has(calls, "AddAbsoluteCCToQLink", 0, 70, 3) and has(calls, "AddAbsoluteCCToQLink", 0, 71, 2));
  check("short qlinks: knob 3 left alone", not has(calls, "AddAbsoluteCCToQLink", 0, 72));
  local _, calls2 = load_("qlinks = { 12, 99 }\n");
  check("bad qlinks: default kept", has(calls2, "AddAbsoluteCCToQLink", 0, 73, 0));
end

-- A knob on a transport CC is not mapped twice.
do
  local _, calls = load_("knobs = { 118, 71 }\n");
  check("clash: the transport keeps the CC", has(calls, "AddCCToScript", 0, 118) and not has(calls, "AddAbsoluteCCToQLink", 0, 118));
  check("clash: the other knob still maps", has(calls, "AddAbsoluteCCToQLink", 0, 71, 8));
end

-- debug = true: the Q-Links are listed and their changes logged.
do
  local listeners = {};
  local qlinks = { GetNumQLinks = function() return 2; end };
  for i = 0, 1 do
    qlinks[i] = { TargetName = { value = "Param " .. i },
                  ValueString = { listen = function(_, fn) listeners[i] = fn; end, stopListening = function() listeners[i] = nil; end } };
  end
  local D, _, _, logs = load_("debug = true\n", { controlSurface = { qlinks = qlinks } });
  local captured = logs;
  print = function(s) captured[#captured + 1] = tostring(s); end
  if listeners[1] then listeners[1]("42%"); end
  print = realPrint;
  local function logged(text)
    for _, l in ipairs(captured) do if l:find(text, 1, true) then return true; end end
    return false;
  end
  check("debug: the number of Q-Links is logged", logged("debug: 2 Q-Links"));
  check("debug: each index and its target is logged", logged("Q-Link index 1: Param 1"));
  check("debug: a change is logged", logged("Q-Link index 1 (Param 1) = 42%"));
  D.OnUnload();
  check("debug: unload stops listening", listeners[0] == nil and listeners[1] == nil);
end

print(fails == 0 and "  ok   transport and Q-Links" or ("  FAIL " .. fails .. " check(s)"));
os.exit(fails == 0 and 0 or 1);
