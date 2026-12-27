-- The office itself: rooms, desks and people. No Rex calls, so it can be tested alone.
-- Distances are in pixels. A terminal cell holds 1x2 of them, or 2x4 when the characters are small.
local O = {}
O.__index = O

O.HEADER, O.FOOTER = 1, 2 -- text rows above and below the office
local WALL, ROW, LOUNGE = 8, 20, 16
-- Small desks stand further apart, because their names need the room.
local SIZES = {
  large = { cw = 1, ch = 2, agent = 20, helper = 15 },
  small = { cw = 2, ch = 4, agent = 34, helper = 28 },
}
local SPEED = 26 -- pixels a second
local RELAX_AFTER = 20 -- seconds at the desk after finishing

local READ = "read reading search searching view viewing look looking find finding explore exploring check checking "
  .. "fetch fetching list listing scan scanning inspect inspecting review reviewing browse browsing grep"
local RUN = "run running execute executing build building test testing install installing start starting "
  .. "launch launching compile compiling deploy deploying restart restarting"
local ACTIVITY = {}
for word in READ:gmatch("%S+") do ACTIVITY[word] = "read" end
for word in RUN:gmatch("%S+") do ACTIVITY[word] = "run" end

-- What a working agent seems to be doing. A guess from the first word of its message.
function O.activity(message)
  local word = (message or ""):match("^%W*(%a+)")
  return word and ACTIVITY[word:lower()] or "type"
end

function O.needs_you(agent) return agent.state == "blocked" or agent.state == "error" end

function O.new(random)
  return setmetatable({
    people = {}, order = {}, rooms = {}, width = 0, height = 0, view = 0, scroll = 0, time = 0, size = SIZES.large,
    random = random or math.random,
  }, O)
end

-- Layout --------------------------------------------------------------------

-- Places one room's desks from left to right. Returns the room's height.
local function place(room, width, size)
  local x, y = 2, WALL
  for _, seat in ipairs(room.seats) do
    seat.w = size[seat.helper and "helper" or "agent"]
    if x + seat.w > width - 1 and x > 2 then x, y = 2, y + ROW end
    seat.dx, seat.dy = x, y
    x = x + seat.w
  end
  room.h = y + ROW + LOUNGE
  return room.h
end

-- Puts the rooms in columns, each one in the shortest column so far.
local function arrange(rooms, columns, width, size)
  local each = math.floor(width / columns / size.cw) * size.cw
  local tall = {}
  for i = 1, columns do tall[i] = 0 end
  for _, room in ipairs(rooms) do
    local best = 1
    for i = 2, columns do if tall[i] < tall[best] then best = i end end
    room.x, room.y, room.w = (best - 1) * each, tall[best], best == columns and width - (best - 1) * each or each
    tall[best] = tall[best] + place(room, room.w, size)
  end
  local highest = 0
  for i = 1, columns do highest = math.max(highest, tall[i]) end
  return highest
end

local function layout(self)
  local best, best_height
  local most = math.max(1, math.min(#self.rooms, math.floor(self.width / (self.size.agent + 4))))
  for columns = 1, most do
    local height = arrange(self.rooms, columns, self.width, self.size)
    if not best or height < best_height then best, best_height = columns, height end
  end
  if best then arrange(self.rooms, best, self.width, self.size) end
  self.fits = self.width >= self.size.agent + 4 and self.view >= WALL + ROW + LOUNGE
  -- Rooms that don't fit are reached by scrolling.
  self.height = math.max(self.view, best_height or 0)
  self.height = math.ceil(self.height / self.size.ch) * self.size.ch
  self.version = (self.version or 0) + 1
end

local function person_height(person) return person.agent.helper and 8 or 13 end

local function door(room, person) return room.x + 2, room.y + room.h - person_height(person) - 1 end

local function desk(person)
  local seat = person.seat
  return person.room.x + seat.dx + 1, person.room.y + seat.dy + (person.agent.helper and 3 or 2)
end

local function lounge(self, person)
  local room = person.room
  local left, right = room.x + 9, room.x + room.w - 18
  return left + math.floor(self.random() * math.max(1, right - left)), room.y + room.h - person_height(person) - 1
end

-- Updating ------------------------------------------------------------------

local function wants_lounge(person)
  local state = person.agent.state
  return state == "idle" or (state == "done" and person.since > RELAX_AFTER)
end

local function aim(self, person)
  if person.leaving then
    person.tx, person.ty = door(person.room, person)
  elseif wants_lounge(person) then
    person.tx, person.ty = lounge(self, person)
    person.rest = 4 + self.random() * 8
  else
    person.tx, person.ty = desk(person)
  end
end

function O:resize(columns, rows, small)
  local size = small and SIZES.small or SIZES.large
  local width, view = columns * size.cw, math.max(0, (rows - O.HEADER - O.FOOTER) * size.ch)
  if width == self.width and view == self.view and size == self.size then return end
  self.size = size
  self.width, self.view = width, view
  layout(self)
  for _, person in pairs(self.people) do
    aim(self, person)
    person.x, person.y = person.tx, person.ty
  end
end

local function signature(rooms)
  local out = {}
  for _, room in ipairs(rooms) do
    out[#out + 1] = room.id .. "=" .. room.name
    for _, seat in ipairs(room.seats) do out[#out + 1] = seat.id .. (seat.helper and ":h" or "") end
  end
  return table.concat(out, "\n")
end

-- Takes the current list of agents, in order. Each has id, session, session_label,
-- helper, state, kind, name and message.
function O:update(agents)
  local rooms, by_session, seen, order = {}, {}, {}, {}
  for _, agent in ipairs(agents) do
    local room = by_session[agent.session]
    if not room then
      room = { id = agent.session, name = agent.session_label, seats = {} }
      by_session[agent.session], rooms[#rooms + 1] = room, room
    end
    local seat = { id = agent.id, helper = agent.helper }
    room.seats[#room.seats + 1] = seat
    seen[agent.id] = { agent = agent, room = room, seat = seat }
    order[#order + 1] = agent.id
  end

  local first = self.signature == nil
  local new_signature = signature(rooms)
  local moved = new_signature ~= self.signature
  if moved then
    self.rooms, self.signature = rooms, new_signature
    layout(self)
  end
  local current = {}
  for _, room in ipairs(self.rooms) do current[room.id] = room end

  for id, item in pairs(seen) do
    local person = self.people[id]
    local room = current[item.agent.session]
    local seat
    for _, s in ipairs(room.seats) do if s.id == id then seat = s end end
    if not person or person.leaving then
      person = { id = id, since = first and RELAX_AFTER + 1 or 0, phase = self.random() * 5 }
      self.people[id] = person
      person.agent, person.room, person.seat = item.agent, room, seat
      aim(self, person)
      if first then person.x, person.y = person.tx, person.ty else person.x, person.y = door(room, person) end
    else
      local changed = person.agent.state ~= item.agent.state
      person.agent, person.room, person.seat = item.agent, room, seat
      if changed then person.since = 0 end
      if changed or moved then aim(self, person) end
    end
  end
  for id, person in pairs(self.people) do
    if not seen[id] then
      local room = current[person.room.id]
      if room and not person.leaving then
        person.leaving, person.room = true, room
        aim(self, person)
      elseif not room then
        self.people[id] = nil
      end
    end
  end

  local place_of = {}
  for i, id in ipairs(self.order) do place_of[id] = i end
  if not self.selected or not seen[self.selected] then
    local at = place_of[self.selected] or 1
    self.selected = order[math.min(at, #order)]
  end
  self.order = order
end

local function step(from, to, most)
  if math.abs(to - from) <= most then return to end
  return from + (to > from and most or -most)
end

function O:tick(seconds)
  self.time = self.time + seconds
  for id, person in pairs(self.people) do
    local relaxed = wants_lounge(person)
    person.since = person.since + seconds
    if not relaxed and wants_lounge(person) and not person.leaving then aim(self, person) end
    local most = SPEED * seconds
    -- Down to the aisle first, then across. The other way round on the way up.
    if person.ty > person.y then person.y = step(person.y, person.ty, most)
    elseif person.x ~= person.tx then person.x = step(person.x, person.tx, most)
    else person.y = step(person.y, person.ty, most) end
    person.walking = person.x ~= person.tx or person.y ~= person.ty
    if not person.walking then
      if person.leaving then
        self.people[id] = nil
      elseif wants_lounge(person) then
        person.rest = (person.rest or 0) - seconds
        if person.rest <= 0 then aim(self, person) end
      end
    end
  end
end

-- How a person looks right now: walk, relax, wait, type, read or run.
function O.pose(person)
  if person.walking then return "walk" end
  local state = person.agent.state
  if person.leaving or wants_lounge(person) then return "relax" end
  if state == "working" then return O.activity(person.agent.message) end
  return "wait"
end

function O:counts()
  local out = { needs = 0, working = 0, done = 0, idle = 0 }
  for _, id in ipairs(self.order) do
    local agent = self.people[id].agent
    local key = O.needs_you(agent) and "needs" or agent.state
    out[key] = (out[key] or 0) + 1
  end
  return out
end

-- Selecting -----------------------------------------------------------------

function O:current() return self.selected and self.people[self.selected] end

function O:select_step(by)
  if #self.order == 0 then return end
  local at = 1
  for i, id in ipairs(self.order) do if id == self.selected then at = i end end
  self.selected = self.order[(at - 1 + by) % #self.order + 1]
end

function O:select_needy()
  local at = 0
  for i, id in ipairs(self.order) do if id == self.selected then at = i end end
  for i = 1, #self.order do
    local id = self.order[(at + i - 1) % #self.order + 1]
    if O.needs_you(self.people[id].agent) then self.selected = id return true end
  end
  return false
end

-- The nearest desk above (-1) or below (1) the selected one.
function O:select_row(direction)
  local from = self:current()
  if not from then return end
  local fx, fy = from.room.x + from.seat.dx, from.room.y + from.seat.dy
  local best, best_score
  for _, id in ipairs(self.order) do
    local p = self.people[id]
    local dy = (p.room.y + p.seat.dy - fy) * direction
    if dy > 0 then
      local score = dy + math.abs(p.room.x + p.seat.dx - fx) * 2
      if not best or score < best_score then best, best_score = id, score end
    end
  end
  if best then self.selected = best end
end

-- Scrolls just enough to show the selected desk, with its room's name if it's in the first row.
function O:follow()
  local p, scroll = self:current(), self.scroll
  if p then
    local top = p.room.y + (p.seat.dy == WALL and 0 or p.seat.dy)
    local bottom = p.room.y + p.seat.dy + ROW
    local last = p.room.y + p.room.h
    if last - top <= self.view then bottom = last end
    if bottom > scroll + self.view then scroll = bottom - self.view end
    if top < scroll then scroll = top end
  end
  scroll = math.max(0, math.min(scroll, self.height - self.view))
  self.scroll = scroll - scroll % self.size.ch
end

-- The person or desk at a pixel of the pane.
function O:at(x, y)
  y = y + self.scroll
  for _, id in ipairs(self.order) do
    local p = self.people[id]
    if x >= p.x and x < p.x + 10 and y >= p.y and y < p.y + 13 then return id end
  end
  for _, id in ipairs(self.order) do
    local p = self.people[id]
    local left, top = p.room.x + p.seat.dx, p.room.y + p.seat.dy
    if x >= left and x < left + p.seat.w and y >= top and y < top + ROW then return id end
  end
end

return O
