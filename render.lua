-- Draws the office.
local cells = require("pixel-office.cells")
local R = {}

local C = {
  bar = "#1d1f2b", ink = "#f4f1e8", dim = "#8d91a5", alert = "#ffcc4d", bad = "#ff6b6b", good = "#6bd38a", busy = "#7db4ff",
  void = "#14151d", wall = "#5b6078", trim = "#3c4056", floor = "#c9a87c", floor2 = "#c09e72", rug = "#7f9c96",
  desk = "#8a5a3b", desk_top = "#a8714c", desk_leg = "#5f3c27", select = "#ffe27a", door = "#6f4a33", label = "#3b2a1e",
}
local BUBBLE = { permission = C.alert, question = C.alert, auth = C.alert, done = C.good, error = C.bad }
local STATE_COLOR = { blocked = C.alert, error = C.bad, done = C.good, working = C.busy, idle = C.dim }
local ICON = { blocked = "!", error = "x", done = "✓", working = "●", idle = "○" }

local styles = {}
local function style(fg, bg, bold)
  local key = fg .. bg .. (bold and "b" or "")
  local found = styles[key]
  if not found then
    found = rex.tui.style{ fg = fg, bg = bg, bold = bold or nil }
    styles[key] = found
  end
  return found
end

-- A canvas is a sheet of pixels between two heights. The one for people also remembers which cells
-- were touched, so that everything else can be reused from the frame before.
local function canvas(office, top, bottom, touched)
  return { w = office.width, top = top, h = math.min(bottom, office.height),
    cw = office.size.cw, ch = office.size.ch, px = {}, touched = touched }
end

local function touch(c, row, first, last)
  local cells = c.touched[row]
  if not cells then cells = { first = first, last = last } c.touched[row] = cells end
  if first < cells.first then cells.first = first end
  if last > cells.last then cells.last = last end
  for cell = first, last do cells[cell] = true end
end

local function rect(c, x, y, rw, rh, color)
  local left, right, px = math.max(x, 0), math.min(x + rw, c.w) - 1, c.px
  if left > right then return end
  for yy = math.max(y, c.top), math.min(y + rh, c.h) - 1 do
    local at = yy * c.w
    for xx = left, right do px[at + xx] = color end
    if c.touched then touch(c, math.floor(yy / c.ch), math.floor(left / c.cw), math.floor(right / c.cw)) end
  end
end

-- Each row of a sprite as a list of x and letter, without the see-through pixels.
local parsed = setmetatable({}, { __mode = "k" })
local function parse(rows)
  local out = {}
  for r = 1, #rows do
    local list = {}
    for i = 1, #rows[r] do
      local letter = rows[r]:sub(i, i)
      if letter ~= "." then list[#list + 1] = { i - 1, letter } end
    end
    out[r] = list
  end
  parsed[rows] = out
  return out
end

local function sprite(c, rows, colors, x, y)
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  if y >= c.h or y + #rows <= c.top then return end
  local px, w, cw = c.px, c.w, c.cw
  for r, list in ipairs(parsed[rows] or parse(rows)) do
    local yy = y + r - 1
    if yy >= c.top and yy < c.h then
      local first, last
      for i = 1, #list do
        local xx, color = x + list[i][1], colors[list[i][2]]
        if color and xx >= 0 and xx < w then
          px[yy * w + xx] = color
          first, last = first or xx, xx
        end
      end
      if first and c.touched then touch(c, math.floor(yy / c.ch), math.floor(first / cw), math.floor(last / cw)) end
    end
  end
end

-- Floors, walls and furniture of one row of text, which only change with the layout.
local function background(office, sprites, row)
  local ch = office.size.ch
  local c = canvas(office, row * ch, (row + 1) * ch)
  rect(c, 0, c.top, c.w, ch, C.void)
  for _, room in ipairs(office.rooms) do
    local x, y, rw, rh = room.x, room.y, room.w - 1, room.h - 1
    for yy = math.max(0, c.top - y), math.min(rh, c.h - y) - 1 do
      for xx = 0, rw - 1, 8 do
        local odd = (math.floor(yy / 4) + xx / 8) % 2 == 0
        rect(c, x + xx, y + yy, math.min(8, rw - xx), 1, odd and C.floor or C.floor2)
      end
    end
    rect(c, x, y, rw, 6, C.wall)
    rect(c, x, y + 6, rw, 1, C.trim)
    rect(c, x + 8, y + rh - 12, rw - 16, 10, C.rug)
    rect(c, x, y + rh - 14, 2, 13, C.door)
    sprite(c, sprites.coffee, sprites.palette, x + rw - 7, y + rh - 14)
    sprite(c, sprites.plant, sprites.palette, x + rw - 7, y + rh - 7)
  end
  return c.px
end

local function draw_desk(c, office, sprites, person)
  local seat, helper = person.seat, person.agent.helper
  local x, y = person.room.x + seat.dx, person.room.y + seat.dy + 11
  local dw = helper and 11 or 18
  rect(c, x, y, dw, 2, C.desk_top)
  rect(c, x, y + 2, dw, 3, C.desk)
  rect(c, x + 1, y + 5, 1, 1, C.desk_leg)
  rect(c, x + dw - 2, y + 5, 1, 1, C.desk_leg)
  local pose, tick = office.pose(person), math.floor((office.time + person.phase) * 4)
  local at = helper and x + 1 or x + 2
  if pose == "run" then
    sprite(c, sprites.terminal[tick % 2 + 1], sprites.palette, at, y - 2)
  elseif pose == "read" then
    sprite(c, sprites.book, sprites.palette, at, y - 2 - (tick % 8 == 0 and 1 or 0))
  else
    sprite(c, sprites.laptop, sprites.palette, at, y - 2)
    if pose == "type" then -- hands take turns
      local skin = person.look.colors.s
      rect(c, at - 1, y - 1 + tick % 2, 1, 2, skin)
      rect(c, at + 8, y - tick % 2, 1, 2, skin)
    end
  end
  if not helper then sprite(c, sprites.mug, sprites.palette, x + 13, y - 1) end
end

local function draw_person(c, office, sprites, person)
  local pose, look = office.pose(person), person.look
  local t = office.time + person.phase
  local colors = (t % 4 < 0.2) and look.blink or look.colors
  local rows = look.sprite.stand
  local y = person.y
  if pose == "walk" then
    rows = look.sprite.walk[math.floor(t * 5) % 2 + 1]
  elseif pose ~= "relax" then
    rows = look.sprite.sit
    if pose == "type" and math.floor(t * 2) % 4 == 0 then y = y + 1 end
  end
  sprite(c, rows, colors, person.x, y)
  if pose == "relax" and person.agent.state == "idle" then
    sprite(c, sprites.mug, sprites.palette, person.x + (person.agent.helper and 6 or 9), y + 6)
  end
end

local function draw_bubble(c, office, sprites, person)
  local agent = person.agent
  if person.leaving then return end
  local kind = agent.state == "blocked" and (sprites.bubbles[agent.kind] and agent.kind or "question")
    or (agent.state == "done" or agent.state == "error") and agent.state
  if not kind then return end
  local up = agent.state == "blocked" and math.floor(office.time * 2) % 2 or 0
  sprite(c, sprites.bubbles[kind], { o = BUBBLE[kind], x = C.bar },
    person.x + (agent.helper and 7 or 9), person.y - 1 - up)
end

-- Joins cells first..last with the same look into pieces of text: a list of x and styled text.
local function pieces(first, last, cell, out)
  local start = first
  local char, fg, bg = cell(first)
  local chars = { char }
  for x = first + 1, last + 1 do
    local a, f, b
    if x <= last then a, f, b = cell(x) end
    if x <= last and b == bg and (f == fg or a == " " or fg == bg) then
      if fg == bg then fg = f end -- only spaces so far, so any color will do
      chars[#chars + 1] = a
    else
      out[#out + 1] = { start + 1, style(fg, bg)(table.concat(chars)) }
      start, fg, bg, chars = x, f, b, { a }
    end
  end
  return out
end

-- Rex stops a block that needs more than 250 ms for a frame three times in a row. So new pictures are
-- made over a few frames: after this many seconds, the missing ones wait for the next frame.
local BUILD = 0.03

-- One cell of the background, with what is drawn over it.
local group = {}
local function look(c, base, row, x)
  local n, over, w, cw = 0, c.px, c.w, c.cw
  for dy = 0, c.ch - 1 do
    local at = (row * c.ch + dy) * w + x * cw
    for dx = 0, cw - 1 do n = n + 1 group[n] = over[at + dx] or base[at + dx] or C.void end
  end
  return cells.encode(group)
end

-- The touched cells of a canvas as a list of row, x and styled text. Nothing if a background row is missing.
local function finish(c, ready)
  local out = {}
  for row, touched in pairs(c.touched) do
    if not ready[row] then return nil end
    local base, x = ready[row].px, touched.first
    local function cell(at) return look(c, base, row, at) end
    while x <= touched.last do
      if touched[x] then
        local last = x
        while touched[last + 1] do last = last + 1 end
        for _, piece in ipairs(pieces(x, last, cell, {})) do out[#out + 1] = { row, piece[1], piece[2] } end
        x = last
      end
      x = x + 1
    end
  end
  return out
end

local function put(frame, office, list)
  local first = office.scroll / office.size.ch
  for _, item in ipairs(list) do frame:print(item[2], item[1] - first + 2, item[3]) end
end

-- Everything that changes a person's picture while they stay in one place.
local function picture(office, person)
  local agent, pose, t = person.agent, office.pose(person), office.time + person.phase
  local moving = 0
  if pose == "type" then moving = math.floor(t * 4) % 2 + (math.floor(t * 2) % 4 == 0 and 2 or 0)
  elseif pose == "run" then moving = math.floor(t * 4) % 2
  elseif pose == "read" then moving = math.floor(t * 4) % 8 == 0 and 1 or 0 end
  if agent.state == "blocked" then moving = moving + 4 * (math.floor(office.time * 2) % 2) end
  return table.concat({ pose, moving, t % 4 < 0.2 and "b" or "", agent.state, agent.kind or "", person.x, person.y }, " ")
end

-- What has to be drawn: desks with the people at them, and people who are up.
local function things(office, sprites)
  local still, up = {}, {}
  for _, person in pairs(office.people) do
    person.look = person.look or sprites.look(person.id, person.agent.helper)
    local pose, seat = office.pose(person), person.seat
    local standing = pose == "walk" or pose == "relax"
    if standing then
      up[#up + 1] = { id = person.id .. " up", person = person, up = true, walks = pose == "walk",
        x = person.x, y = person.y - 3, right = person.x + 17, bottom = person.y + 14 }
    end
    if not (standing and person.leaving) then
      local x, y = person.room.x + seat.dx, person.room.y + seat.dy
      still[#still + 1] = { id = person.id, person = person, empty = standing, x = x, y = y, right = x + seat.w, bottom = y + 17 }
    end
  end
  table.sort(up, function(a, b)
    if a.person.y ~= b.person.y then return a.person.y < b.person.y end
    return a.id < b.id
  end)
  -- Those who walk, and whatever is near another standing person, can't reuse a finished picture.
  local pad = 4
  for i, a in ipairs(up) do
    if a.walks then a.mixed = true end
    local function near(b)
      if a.x < b.right + pad and b.x < a.right + pad and a.y < b.bottom + pad and b.y < a.bottom + pad then a.mixed, b.mixed = true, true end
    end
    for j = i + 1, #up do near(up[j]) end
    for _, b in ipairs(still) do near(b) end
  end
  for _, thing in ipairs(up) do still[#still + 1] = thing end
  return still
end

local function draw_thing(c, office, sprites, thing)
  if not thing.up then
    if not thing.empty then draw_person(c, office, sprites, thing.person) end
    if not thing.person.leaving then draw_desk(c, office, sprites, thing.person) end
  else
    draw_person(c, office, sprites, thing.person)
  end
end

-- Paints the visible part of the office. Returns true if something has to wait for the next frame.
local function paint(frame, office, sprites, cache)
  local started, ch = os.clock(), office.size.ch
  local top, bottom = office.scroll, office.scroll + office.view
  local columns, waiting = math.floor(office.width / office.size.cw), false
  local function late(limit) return os.clock() - started > limit end
  if cache.scroll ~= top then cache.scroll, cache.pictures = top, {} end

  for row = top / ch, bottom / ch - 1 do
    local ready = cache.rows[row]
    if not ready and not late(BUILD) then
      local c = canvas(office, 0, 0)
      ready = { px = background(office, sprites, row) }
      ready.list = pieces(0, columns - 1, function(x) return look(c, ready.px, row, x) end, {})
      cache.rows[row] = ready
    end
    local y = row - top / ch + 2
    if ready then
      for _, piece in ipairs(ready.list) do frame:print(piece[1], y, piece[2]) end
    else
      waiting = true
      frame:print(1, y, style(C.dim, C.void)((" "):rep(columns)))
    end
  end

  local all, shared, mixed = things(office, sprites), canvas(office, top, bottom, {}), {}
  for _, thing in ipairs(all) do
    if thing.bottom > top and thing.y < bottom then
      if thing.mixed then
        if late(BUILD * 3) then waiting = true else
          draw_thing(shared, office, sprites, thing)
          mixed[#mixed + 1] = thing
        end
      else
        local mine = cache.pictures[thing.id]
        if not mine then mine = {} cache.pictures[thing.id] = mine end
        local key = thing.empty and "empty" or picture(office, thing.person)
        if not mine[key] and not late(BUILD) then
          local c = canvas(office, top, bottom, {})
          draw_thing(c, office, sprites, thing)
          if not thing.empty then draw_bubble(c, office, sprites, thing.person) end
          if (mine.count or 0) >= 40 then mine = {} cache.pictures[thing.id] = mine end
          mine[key] = finish(c, cache.rows)
          mine.count = (mine.count or 0) + 1
        end
        if mine[key] then mine.latest = mine[key] else waiting = true end
        if mine.latest then put(frame, office, mine.latest) end
      end
    end
  end
  for _, thing in ipairs(mixed) do
    if not thing.empty then draw_bubble(shared, office, sprites, thing.person) end
  end
  put(frame, office, finish(shared, cache.rows) or {})
  return waiting
end

local function text(frame, x, y, value, fg, bg, width, bold)
  if width < 1 then return end
  frame:print(x, y, style(fg, bg, bold)(rex.text.truncate(value, width, "…")))
end

local STATE_TEXT = { working = "working", done = "finished", idle = "idle", error = "failed" }
local KIND_TEXT = { permission = "needs your approval", question = "has a question", auth = "needs you to sign in" }
function R.state_text(agent)
  if agent.state == "blocked" then return KIND_TEXT[agent.kind] or "needs you" end
  return STATE_TEXT[agent.state]
end

local function header(frame, office, problem, title)
  local n, w = office:counts(), frame.width
  frame:print(1, 1, style(C.ink, C.bar)((" "):rep(w)))
  title = title or "PIXEL OFFICE"
  text(frame, 2, 1, title, C.ink, C.bar, w - 2, true)
  local x = 4 + rex.text.width(title)
  local function part(count, label, color)
    if count == 0 then return end
    local value = count .. " " .. label
    text(frame, x, 1, value, color, C.bar, w - x, color == C.alert)
    x = x + #value + 2
  end
  if problem then return text(frame, x, 1, problem, C.bad, C.bar, w - x) end
  part(n.needs, n.needs == 1 and "needs you" or "need you", C.alert)
  part(n.working, "working", C.busy)
  part(n.done, "finished", C.good)
  part(n.idle, "idle", C.dim)
end

local function footer(frame, office, note)
  local w, y = frame.width, frame.height
  local blank = (" "):rep(w)
  frame:print(1, y - 1, style(C.ink, C.bar)(blank))
  frame:print(1, y, style(C.dim, C.bar)(blank))
  local person = office:current()
  if person then
    local agent = person.agent
    local name = rex.text.truncate(agent.name, math.floor(w / 2), "…")
    text(frame, 2, y - 1, name, C.ink, C.bar, w - 2, true)
    local x = 4 + rex.text.width(name)
    local value = R.state_text(agent) .. (agent.message ~= "" and ": " .. agent.message or "")
    text(frame, x, y - 1, value, STATE_COLOR[agent.state], C.bar, w - x)
  end
  local keys = w >= 80 and "arrows select   enter go there   n next that needs you   s size   l list   q close"
    or "enter go  n next  s size  l list  q close"
  text(frame, 2, y, note or keys, note and C.alert or C.dim, C.bar, w - 2)
end

-- One line for each agent, for small panes.
local function list(frame, office)
  local rows, w = frame.height - office.HEADER - office.FOOTER, frame.width
  local at = 1
  for i, id in ipairs(office.order) do if id == office.selected then at = i end end
  local top = math.max(1, math.min(at - math.floor(rows / 2), #office.order - rows + 1))
  local shown = {}
  for row = 0, rows - 1 do
    local id = office.order[top + row]
    local bg = id and id == office.selected and C.trim or C.void
    frame:print(1, row + 2, style(C.ink, bg)((" "):rep(w)))
    if id then
      local agent = office.people[id].agent
      local x = agent.helper and 4 or 2
      text(frame, x, row + 2, ICON[agent.state], STATE_COLOR[agent.state], bg, w - x, true)
      text(frame, x + 2, row + 2, agent.name, C.ink, bg, math.max(1, w - x - 16))
      if w > 40 then text(frame, w - 13, row + 2, agent.session_label, C.dim, bg, 13) end
      shown[row + 2] = id
    end
  end
  return shown
end

-- Draws everything. cache keeps what can be reused between frames.
-- Returns the rows of the list, or nil when the office itself is shown.
function R.draw(frame, office, sprites, cache, options)
  if frame.width < 12 or frame.height < 4 then return {} end
  office:resize(frame.width, frame.height, not options.large)
  local shown
  if #office.order == 0 then
    for y = 2, frame.height - 2 do frame:print(1, y, style(C.dim, C.void)((" "):rep(frame.width))) end
    text(frame, 2, math.floor(frame.height / 2), options.loading and "Opening the office..." or "Nobody is here. Start an agent in any Rex tab.",
      C.dim, C.void, frame.width - 2)
  elseif options.list or not office.fits then
    shown = list(frame, office)
  else
    if cache.version ~= office.version then
      cache.rows, cache.pictures, cache.version = {}, {}, office.version
    end
    office:follow()
    local ch = office.size.ch
    local first, last = office.scroll / ch, (office.scroll + office.view) / ch
    -- Text sits on whole rows, so it is skipped when its row is scrolled away.
    local function label(x, row, ...)
      if row >= first and row < last then text(frame, math.floor(x / office.size.cw) + 1, row - first + 2, ...) end
    end
    cache.waiting = paint(frame, office, sprites, cache)
    for _, room in ipairs(office.rooms) do
      label(room.x + 2, room.y / ch + (options.large and 1 or 0), room.name, C.ink, C.wall, room.w / office.size.cw - 3, true)
    end
    for _, id in ipairs(office.order) do
      local p = office.people[id]
      local picked = id == office.selected
      local width = math.floor(p.seat.w / office.size.cw) - 1
      local name = " " .. rex.text.truncate(p.agent.name, width - 2, "…") .. " "
      label(p.room.x + p.seat.dx, math.floor((p.room.y + p.seat.dy + (options.large and 18 or 16)) / ch), name,
        C.label, picked and C.select or C.floor, width, picked)
    end
  end
  header(frame, office, options.problem, options.title)
  footer(frame, office, options.note)
  return shown
end

return R
