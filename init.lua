-- Pixel Office: every coding agent in Rex as a character in a small office.
-- See README.md. Needs the plugin API of Rex 1.1.0-preview.4.
local agents  = require("pixel-office.agents")
local Office  = require("pixel-office.office")
local render  = require("pixel-office.render")
local sprites = require("pixel-office.sprites")

local FRAME, REFRESH = 1 / 6, 5 -- seconds

-- One reading is shared by every open office.
local offices, reading = {}, { dirty = true, age = 0 }

local function show(self)
  local c = self.cache
  if not reading.list then return end
  c.office:update(reading.list)
  local needs = c.office:counts().needs
  if needs ~= c.needs then
    c.needs = needs
    self:set_title(needs > 0 and "Pixel Office (" .. needs .. " waiting)" or "Pixel Office")
  end
end

local function refresh()
  if not next(offices) then return end
  reading.age = reading.age + 0.5
  if reading.busy or not (reading.dirty or reading.age >= REFRESH) then return end
  reading.busy, reading.dirty, reading.age = true, false, 0
  local ok, list, err = pcall(agents.scan)
  reading.busy = false
  if ok and list then
    reading.list, reading.problem = list, nil
    reading.version = (reading.version or 0) + 1
  else
    reading.problem = "Can't read Rex: " .. agents.clean(tostring(ok and err or list), 80)
  end
end

rex.every(0.5, refresh)
for _, event in ipairs{ "terminal.program_status_changed", "terminal.program_status_removed", "block_closed",
  "session_label_changed" } do
  rex.on(event, function() reading.dirty = true end)
end

local function note(self, message)
  self.cache.note, self.cache.note_left = message, 8
  self:redraw()
end

local function go(self)
  local person = self.cache.office:current()
  if not person then return end
  local agent, id = person.agent, self.id
  rex.after(0, function()
    local ok, hint = pcall(agents.jump, agent, id)
    if not ok then hint = "Couldn't go there: " .. agents.clean(tostring(hint), 80) end
    local open = offices[id]
    if open and hint then note(open, hint) end
  end)
end

local function pick(fn)
  return function(self)
    fn(self.cache.office, self)
    self.state.selected = self.cache.office.selected
    self:redraw()
  end
end

local listing = function(self) return self.state.list or not self.cache.office.fits end
local previous = pick(function(office) office:select_step(-1) end)
local following = pick(function(office) office:select_step(1) end)
local up = pick(function(office, self) if listing(self) then office:select_step(-1) else office:select_row(-1) end end)
local down = pick(function(office, self) if listing(self) then office:select_step(1) else office:select_row(1) end end)

local function mouse(self, event)
  if event.kind == "wheel" then return (event.dy or 0) < 0 and previous(self) or following(self) end
  if event.kind ~= "press" or event.button ~= "left" then return end
  local office, id = self.cache.office, nil
  if self.cache.shown then id = self.cache.shown[event.y]
  elseif event.y > Office.HEADER then id = office:at((event.x - 1) * office.size.cw, (event.y - 1 - Office.HEADER) * office.size.ch) end
  if not id then return end
  if id == office.selected then return go(self) end
  office.selected, self.state.selected = id, id
  self:redraw()
end

local function tick(self)
  local c = self.cache
  if c.seen ~= reading.version then c.seen = reading.version show(self) end
  c.office:tick(FRAME)
  if c.note then
    c.note_left = c.note_left - FRAME
    if c.note_left <= 0 then c.note = nil end
  end
  -- A large office on a slow or busy machine gets fewer frames, so it uses at most about 15% of a CPU.
  c.wait = (c.wait or 0) - FRAME
  if c.wait <= 0.001 or c.draw.waiting then
    c.wait = math.min(1, (c.draw_ms or 0) / 1000 / 0.15)
    self:redraw()
  end
end

return rex.block_type{
  name        = "local.pixeloffice.office",
  title       = "Pixel Office",
  description = "Shows every coding agent in Rex as a character in a small office.",

  create = function(self)
    local c = self.cache
    c.office, c.draw = Office.new(), {}
    c.office.selected = self.state.selected
    offices[self.id] = self
    reading.dirty = true
    self:set_title("Pixel Office")
    self:every(FRAME, function() tick(self) end)
  end,

  close = function(self) offices[self.id] = nil end,

  draw = function(self, frame)
    local c, started = self.cache, os.clock()
    c.shown = render.draw(frame, c.office, sprites, c.draw,
      { list = self.state.list, large = self.state.large, note = c.note, problem = reading.problem, loading = not reading.list })
    c.draw_ms = (os.clock() - started) * 1000
  end,

  on = { mouse = mouse },

  keys = {
    left = previous, right = following, up = up, down = down,
    l = function(self) self.state.list = not self.state.list self:redraw() end,
    s = function(self) self.state.large = not self.state.large self:redraw() end,
    tab = following,
    enter = go,
    n = pick(function(office, self)
      if not office:select_needy() then note(self, "Nobody needs you right now.") end
    end),
    q = function(self) self:close() end,
  },

  methods = {
    status = {
      description = "List the agents the office shows.",
      run = function(self)
        local office, out = self.cache.office, {}
        for i, id in ipairs(office.order) do
          local p = office.people[id]
          out[i] = { id = id, name = p.agent.name, session = p.agent.session_label, state = p.agent.state,
            helper = p.agent.helper, pose = Office.pose(p), selected = id == office.selected }
        end
        return { count = #out, needs_you = office:counts().needs, list = self.cache.shown ~= nil, large = self.state.large == true,
          draw_ms = self.cache.draw_ms, waiting = self.cache.draw.waiting == true,
          agents = #out > 0 and out or nil }
      end,
    },
  },
}
