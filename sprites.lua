-- Original pixel art. One character is one pixel; "." is see-through.
-- Letters are looked up in the palette that is passed when drawing.
local S = {}

local BODY = {
  "..ssssss..",
  ".cccccccc.",
  "cccccccccc",
  "ccdccccdcc",
  "s.cccccc.s",
}

local HEADS = {
  { "..hhhhhh..", ".hhhhhhhh.", ".hhsssshh.", ".hsessesh.", ".hssssssh." }, -- short
  { "..hhhhhh..", ".hhhhhhhh.", ".hhhhsssh.", ".hsessesh.", "hhsssssshh" }, -- long
  { "....hh....", "..hhhhhh..", ".hhsssshh.", ".hsessesh.", "..ssssss.." }, -- bun
  { "..aaaaaa..", ".aaaaaaaa.", "aaaaaaaaaa", ".hsessesh.", "..ssssss.." }, -- cap
  { "..........", "..ssssss..", ".ssssssss.", ".ssessess.", ".hsssssshh" }, -- bald
}

local LEGS = {
  stand = { "..pppppp..", "..pp..pp..", "..bb..bb.." },
  { "..pppppp..", "..pp..bb..", "..bb......" },
  { "..pppppp..", "..bb..pp..", "......bb.." },
}

local SMALL_HEADS = {
  { "..hhhh..", ".hhhhhh.", ".sesses.", "..ssss.." },
  { "..aaaa..", ".aaaaaa.", ".sesses.", "..ssss.." },
  { ".h.hh.h.", ".hhhhhh.", ".sesses.", "..ssss.." },
}
local SMALL_BODY = { ".cccccc.", ".sccccs." }
local SMALL_LEGS = {
  stand = { "..pppp..", "..b..b.." },
  { "..pppp..", "..b....." },
  { "..pppp..", ".....b.." },
}

local function join(...)
  local out = {}
  for _, part in ipairs{ ... } do
    for _, row in ipairs(part) do out[#out + 1] = row end
  end
  return out
end

local function build(heads, body, legs)
  local out = {}
  for i, head in ipairs(heads) do
    out[i] = {
      sit   = join(head, body),
      stand = join(head, body, legs.stand),
      walk  = { join(head, body, legs[1]), join(head, body, legs[2]) },
    }
  end
  return out
end

S.people = build(HEADS, BODY, LEGS)
S.helpers = build(SMALL_HEADS, SMALL_BODY, SMALL_LEGS)

local function bubble(rows)
  local out = { ".ooooo." }
  for i, row in ipairs(rows) do out[i + 1] = "o" .. row .. "o" end
  out[#out + 1] = ".ooooo."
  out[#out + 1] = ".o....."
  return out
end

S.bubbles = {
  permission = bubble{ "ooxoo", "ooxoo", "ooooo", "ooxoo" },
  question   = bubble{ "oxxxo", "ooxxo", "ooooo", "ooxoo" },
  auth       = bubble{ "oxxoo", "oxxxx", "oxxox", "ooooo" },
  done       = bubble{ "oooox", "oooxo", "xoxoo", "oxooo" },
  error      = bubble{ "xooox", "oxoxo", "ooxoo", "oxoxo" },
}

S.laptop   = { "llllllll", "lllwwlll", "llllllll", "kkkkkkkk" }
S.terminal = {
  { "kkkkkkkk", "kggg..gk", "kgg.gggk", "kkkkkkkk" },
  { "kkkkkkkk", "kg.gggkk", "kgggg.gk", "kkkkkkkk" },
}
S.book  = { "wwwkwwww", "wllkwllw", "wwwkwwww", "wllkwllw" }
S.mug   = { "www.", "wwww", "www." }
S.plant = { "..g.g.", ".gggg.", "gg.ggg", ".gggg.", "..tt..", ".tttt.", ".tttt." }
S.coffee = { "kkkkkk", "krkkkk", "kkkkkk", "k.ww.k", "k.ww.k", "kkkkkk" }

S.palette = {
  l = "#aab2c0", k = "#2a2d3a", g = "#5fd068", w = "#f4f1e8", t = "#b5673f", r = "#e5484d",
}

local HAIR  = { "#2b1d14", "#5a3825", "#a8622d", "#d9b45b", "#3b3b46", "#8c2f39", "#c9c9d1" }
local SKIN  = { "#f6d3b3", "#e5b48c", "#c68b5e", "#96613d", "#6b4229" }
local SHIRT = {
  { "#4f86f7", "#3a66c4" }, { "#e4572e", "#b13f1e" }, { "#2fa36b", "#217a4f" }, { "#9b5de5", "#7440b0" },
  { "#f2b134", "#bf871d" }, { "#17a2b8", "#0f7787" }, { "#e56399", "#b34474" }, { "#e9e6df", "#bdb9ae" },
}
local PANTS = { "#33415c", "#4a4e69", "#3d3027", "#22333b" }

-- A stable number from an ID, so a character always looks the same.
function S.hash(text)
  local h = 5381
  for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
  return h
end

function S.look(id, small)
  local h = S.hash(id)
  local function pick(list)
    local item = list[h % #list + 1]
    h = math.floor(h / #list) + (h % 7) * 7919
    return item
  end
  local shirt = pick(SHIRT)
  local colors = {
    c = shirt[1], d = shirt[2], h = pick(HAIR), s = pick(SKIN), p = pick(PANTS),
    a = pick(SHIRT)[2], b = "#1c1c22", e = "#1c1c22",
  }
  local blink = {}
  for k, v in pairs(colors) do blink[k] = v end
  blink.e = colors.s
  return { sprite = pick(small and S.helpers or S.people), colors = colors, blink = blink }
end

return S
