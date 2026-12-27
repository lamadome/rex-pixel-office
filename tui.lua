-- Pixel Office as a normal program in a terminal pane. Needs no plugin support, so any Rex will do.
-- Started by the pixel-office command. The Rex server it reads can be on another machine.
local function given(value) return value ~= "" and value or nil end
local dir, host = rex.args.dir, given(rex.args.host)
local home = not host and given(rex.args.block) or nil -- on another server, this pane doesn't exist
local text = dofile(dir .. "/text.lua")

-- The other files expect the plugin's names.
local real = rex
rex = setmetatable({ tui = { style = text.style }, text = text }, { __index = real })
for _, name in ipairs{ "agents", "cells", "office", "render", "sprites" } do
  package.preload["pixel-office." .. name] = function() return dofile(dir .. "/" .. name .. ".lua") end
end
local agents, Office = require("pixel-office.agents"), require("pixel-office.office")
local render, sprites = require("pixel-office.render"), require("pixel-office.sprites")

local FRAME, REFRESH = 1 / 6, 5 -- seconds
local office, cache, shown = Office.new(), {}, nil
local list_view, large = rex.args.list == true, rex.args.large == true
local note, note_left, problem, loaded = nil, 0, nil, false
local width, height, before = 0, 0, {}
local title
if host then
  local name = host:gsub("^%w+://", ""):gsub("^[^@]*@", "")
  if not name:match("^[%d%.:]+$") and not name:match("^/") then name = name:gsub("%..*$", "") end
  title = "@ " .. agents.clean(name, 20)
end

local function say(value) note, note_left = value, 8 end

-- Drawing: only rows that changed are sent, which matters on a remote connection.
local wait, waiting = 0, false
local function draw()
  if width == 0 then return end
  local started, rows = os.clock(), {}
  local frame = { width = width, height = height }
  function frame:print(x, y, value)
    local row = rows[y]
    if not row then row = {} rows[y] = row end
    row[#row + 1] = "\27[" .. y .. ";" .. x .. "H" .. value
  end
  shown = render.draw(frame, office, sprites, cache,
    { list = list_view, large = large, note = note, problem = problem, loading = not loaded, title = title })
  local out = {}
  for y = 1, height do
    local row = rows[y] and table.concat(rows[y]) or "\27[" .. y .. ";1H\27[0m\27[2K"
    if row ~= before[y] then before[y] = row out[#out + 1] = row end
  end
  if #out > 0 then
    io.stdout:write("\27[?2026h", table.concat(out), "\27[?2026l")
    io.stdout:flush()
  end
  waiting = cache.waiting
  -- A large office on a slow machine gets fewer frames, so it uses at most about 15% of a CPU.
  wait = math.min(1, (os.clock() - started) / 0.15)
end

-- Reading agents goes in small steps, so a slow connection doesn't stop the animation for long.
-- (Coroutines are no help: Rex cancels them at the end of the timer that runs them.)
local step, age, dirty = nil, 0, true
real.every(0.05, function()
  if not step and (age >= REFRESH or dirty and age >= 0.5) then step, age, dirty = agents.reader(), 0, false end
  local started = os.clock()
  while step and os.clock() - started < 0.02 do
    local done, list, err = step()
    if done then
      step = nil
      if list then
        problem, loaded = nil, true
        office:update(list)
      else
        problem = "Can't read Rex: " .. agents.clean(tostring(err), 80)
      end
    end
  end
end)
local function go()
  local person = office:current()
  if not person then return end
  local hint = agents.jump(person.agent, home)
  if hint and host then hint = "Ready on " .. title:sub(3) .. ", session " .. person.agent.session_label .. ". Open it there." end
  if hint then say(hint) end
end
for _, event in ipairs{ "terminal.program_status_changed", "terminal.program_status_removed", "block_closed",
  "session_label_changed" } do
  real.on(event, function() dirty = true end)
end

-- Keys and the mouse
local function listing() return shown ~= nil end
local keys = {
  left = function() office:select_step(-1) end,
  right = function() office:select_step(1) end,
  up = function() if listing() then office:select_step(-1) else office:select_row(-1) end end,
  down = function() if listing() then office:select_step(1) else office:select_row(1) end end,
  l = function() list_view = not list_view end,
  s = function() large = not large end,
  n = function() if not office:select_needy() then say("Nobody needs you right now.") end end,
  enter = go,
  q = function() real.stop(0) end,
}
keys.tab = keys.right
local function mouse(event)
  if event.mouse == 64 then return keys.left() elseif event.mouse == 65 then return keys.right() end
  if event.mouse ~= 0 or not event.press then return end
  local id
  if shown then id = shown[event.y]
  elseif event.y > Office.HEADER and event.y <= height - Office.FOOTER then
    id = office:at((event.x - 1) * office.size.cw, (event.y - 1 - Office.HEADER) * office.size.ch)
  end
  if not id then return end
  if id == office.selected then go() else office.selected = id end
end
local rest = ""
assert(real.exec.start({ "sh", "-c", "exec cat </dev/tty" }, { stdout = function(data)
  local events
  events, rest = text.input(rest .. data)
  for _, event in ipairs(events) do
    if event.rows then
      if event.rows ~= height or event.columns ~= width then
        width, height, before = event.columns, event.rows, {}
      end
    elseif event.mouse then mouse(event)
    elseif keys[event.key] then keys[event.key]() end
  end
  draw()
end }))

-- The terminal's size: the cursor stops at the last corner and reports where it is.
local function measure() io.stdout:write("\27[9999;9999H\27[6n") io.stdout:flush() end
measure()
real.every(1, measure)

real.every(FRAME, function()
  office:tick(FRAME)
  age = age + FRAME
  if note then note_left = note_left - FRAME if note_left <= 0 then note = nil end end
  wait = wait - FRAME
  if wait <= 0.001 or waiting then draw() end
end)
