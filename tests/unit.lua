-- Checks that need no server state. Run with: rex do tests/unit.lua dir=PROJECT
package.path = rex.args.dir .. "/?.lua;" .. package.path
local Office, A, sprites = require("office"), require("agents"), require("sprites")
local cells = require("cells")
local passed = 0
local function eq(got, want, what)
  if got ~= want then error(what .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2) end
  passed = passed + 1
end

-- Activity
for message, want in pairs{ ["Reading a file"] = "read", ["Searching for x"] = "read", ["Running the tests"] = "run",
  ["  * Building"] = "run", ["Writing code"] = "type", ["Readiness probe"] = "type", [""] = "type", ["42"] = "type" } do
  eq(Office.activity(message), want, "activity of '" .. message .. "'")
end
eq(Office.activity(nil), "type", "activity of nothing")

-- Cleaning
eq(A.clean("a\27[31mb\7c"), "a[31mbc", "escape codes")
eq(A.clean("one\n\n  two\t"), "one two", "spaces")
eq(A.clean("x\226\128\174y\226\128\139z"), "xyz", "direction and invisible characters")
eq(A.clean("\194\15531mhi"), "31mhi", "8-bit control")
eq(A.clean("ok\255\192\128\237\160\128!"), "ok!", "broken UTF-8")
eq(A.clean("café 日本 🙂"), "café 日本 🙂", "normal text")
eq(A.clean(("é"):rep(500), 10), ("é"):rep(10), "limit")
eq(A.clean(nil), "", "nothing")

-- Records
local block = { block_id = "b1", session = "s1", session_label = "one" }
local found = A.from_records({
  { id = "z", state = "working", effective_app = "claude-code", title = "Z" },
  { id = "a", state = "working", effective_app = "claude-code" },
  { id = "", state = "blocked", kind = "permission", app = "claude-code", msg = "ok?" },
  { id = "c", state = "working", effective_app = "cargo" },
  { state = "sleeping", app = "codex" },
}, block)
eq(#found, 3, "records kept")
eq(found[1].id, "b1", "main agent first")
eq(found[2].name, "helper", "helper without a title")
eq(found[3].id, "b1/z", "helper order")
local command = A.from_records({ { id = "b26uaeswn", state = "working", app = "claude-code", title = "cd /tmp && make" } }, block)[1]
eq(command.name, "command", "background command")
eq(Office.activity(command.message), "run", "background command runs")
eq(#A.from_records(nil, block), 0, "no records")

-- Office
local function agent(id, session, state, more)
  local a = { id = id, session = session, session_label = session, state = state, name = id, message = "" }
  for k, v in pairs(more or {}) do a[k] = v end
  return a
end
local function run(office, seconds) for _ = 1, seconds * 6 do office:tick(1 / 6) end end
local o = Office.new(function() return 0.5 end)
o:update{}
eq(o:current(), nil, "empty office")
o:select_step(1) o:select_row(1) eq(o:select_needy(), false, "keys in an empty office")
o:resize(100, 60)
o:update{ agent("a", "s1", "working"), agent("a/h", "s1", "working", { helper = true }), agent("b", "s2", "idle") }
eq(#o.rooms, 2, "one room for each session")
eq(o.fits, true, "fits")
run(o, 15)
eq(Office.pose(o.people.a), "type", "at the desk")
eq(Office.pose(o.people.b), "relax", "in the lounge")
o:update{ agent("a", "s1", "blocked"), agent("a/h", "s1", "working", { helper = true }), agent("b", "s2", "error") }
run(o, 15)
eq(Office.pose(o.people.b), "wait", "back at the desk")
eq(o:counts().needs, 2, "both need you")
eq(o.selected, "a", "first is selected")
o:select_needy() eq(o.selected, "b", "next that needs you")
o:select_needy() eq(o.selected, "a", "and around")
o:update{ agent("a", "s1", "done"), agent("b", "s2", "idle") }
eq(o.people["a/h"].leaving, true, "helper walks out")
run(o, 15)
eq(o.people["a/h"], nil, "helper is gone")
run(o, 25)
eq(Office.pose(o.people.a), "relax", "relaxes some time after finishing")
o:update{ agent("b", "s2", "idle") }
eq(o.people.a, nil, "nobody left in a closed session")
eq(o.selected, "b", "selection moves on")

-- Every size: rooms stay inside and never overlap; every desk can be clicked.
local crowd = {}
for s = 1, 5 do for i = 1, s * 2 do
  crowd[#crowd + 1] = agent(s .. "-" .. i, "s" .. s, "working", { helper = i % 3 == 0 or nil })
end end
local big = Office.new()
big:update(crowd)
for _, small in ipairs{ false, true } do for _, size in ipairs{ { 1, 1 }, { 35, 60 }, { 24, 30 }, { 60, 200 }, { 102, 60 }, { 200, 60 }, { 300, 100 } } do
  big:resize(size[1], size[2], small)
  if big.fits then
    for i, r in ipairs(big.rooms) do
      assert(r.x >= 0 and r.y >= 0 and r.x + r.w <= big.width and r.y + r.h <= big.height, "room outside")
      for j = 1, i - 1 do
        local q = big.rooms[j]
        assert(r.x + r.w <= q.x or q.x + q.w <= r.x or r.y + r.h <= q.y or q.y + q.h <= r.y, "rooms overlap")
      end
    end
    for id, p in pairs(big.people) do
      big.selected = id
      big:follow()
      local y = p.room.y + p.seat.dy + 17 - big.scroll
      assert(y >= 0 and y < big.view, "the selected desk is scrolled into view")
      assert(big.scroll % big.size.ch == 0 and big.scroll + big.view <= big.height, "scroll stays inside")
      eq(big:at(p.room.x + p.seat.dx + 1, y), id, "click on a desk")
    end
  end
end
end
big:resize(300, 100)
eq(big.fits, true, "a crowd fits a big pane")
big:resize(102, 44)
eq(big.fits and big.height > big.view, true, "a crowd scrolls in a medium pane")
big:resize(20, 10)
eq(big.fits, false, "a small pane shows the list")

-- Cells: a few characters that were checked against the Unicode list.
for mask, code in pairs{ [0x04] = 0x1CD00, [0x06] = 0x1CD01, [0x07] = 0x1CD02, [0xFE] = 0x1CDE5, [0x0F] = 0x2580 } do
  eq(cells.code[mask], code, "octant " .. mask)
end
eq(cells.octant[0x04], "\240\156\180\128", "UTF-8")
local a, b, c = "#000000", "#ffffff", "#fefefe"
eq(cells.encode{ a, a }, " ", "one color")
eq(select(3, cells.encode{ a, b }), b, "half block")
eq(cells.encode{ a, b, b, b, b, b, b, c }, cells.octant[1], "a near color joins the closest")

-- Art: every sprite is rectangular and looks don't change.
local function same_width(rows) for _, row in ipairs(rows) do eq(#row, #rows[1], "sprite width") end end
for _, group in ipairs{ sprites.people, sprites.helpers } do for _, p in ipairs(group) do
  same_width(p.sit) same_width(p.stand) same_width(p.walk[1]) same_width(p.walk[2])
end end
for _, b in pairs(sprites.bubbles) do same_width(b) end
for _, k in ipairs{ "laptop", "book", "mug", "plant", "coffee" } do same_width(sprites[k]) end
eq(sprites.look("x").colors.c, sprites.look("x").colors.c, "stable look")
-- The terminal version: text width, and keys and clicks that arrive in pieces.
local text = require("text")
eq(text.width("日本é🙂e\204\129"), 8, "width")
eq(text.truncate("Fix login", 5, "…"), "Fix …", "shortened")
eq(text.truncate("日本語", 4, "…"), "日…", "shortened wide text")
eq(text.truncate("short", 5, "…"), "short", "fits")
local events, rest = text.input("n\27[A\27[<0;12;7M\27[24;80R\r\27[<0;3")
eq(#events, 5, "events")
eq(events[2].key, "up", "arrow")
eq(events[3].x * 100 + events[3].y, 1207, "click")
eq(events[4].columns, 80, "size")
eq(events[5].key, "enter", "enter")
eq(rest, "\27[<0;3", "unfinished click")
eq(text.input(rest .. ";4M")[1].y, 4, "finished click")
return passed .. " unit checks passed"
