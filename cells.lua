-- Turns small groups of pixels into one text character with two colors.
-- Large: 1x2 pixels in a cell. Small: 2x4 pixels in a cell, with Unicode's octant characters.
local C = {}

-- Bit 1 is the top left pixel, then left to right and down. These shapes are older than the octants.
local OLDER = {
  [0x00] = 0x20, [0x01] = 0x1CEA8, [0x02] = 0x1CEAB, [0x03] = 0x1FB82, [0x05] = 0x2598, [0x0A] = 0x259D,
  [0x0F] = 0x2580, [0x14] = 0x1FBE6, [0x28] = 0x1FBE7, [0x3F] = 0x1FB85, [0x40] = 0x1CEA3, [0x50] = 0x2596,
  [0x55] = 0x258C, [0x5A] = 0x259E, [0x5F] = 0x259B, [0x80] = 0x1CEA0, [0xA0] = 0x2597, [0xA5] = 0x259A,
  [0xAA] = 0x2590, [0xAF] = 0x259C, [0xC0] = 0x2582, [0xF0] = 0x2584, [0xF5] = 0x2599, [0xFA] = 0x259F,
  [0xFC] = 0x2586, [0xFF] = 0x2588,
}

local function utf8_char(c)
  if c < 0x80 then return string.char(c) end
  local tail = {}
  local first, limit = 0xC0, 0x20
  while true do
    table.insert(tail, 1, string.char(0x80 + c % 64))
    c = math.floor(c / 64)
    if c < limit then break end
    first, limit = first / 2 + 0x80, limit / 2
  end
  return string.char(first + c) .. table.concat(tail)
end

C.octant, C.code = {}, {}
local code = 0x1CD00
for mask = 0, 255 do
  local value = OLDER[mask]
  if not value then value, code = code, code + 1 end
  C.code[mask], C.octant[mask] = value, utf8_char(value)
end

local rgb = {}
local function parts(color)
  local found = rgb[color]
  if not found then
    found = { tonumber(color:sub(2, 3), 16), tonumber(color:sub(4, 5), 16), tonumber(color:sub(6, 7), 16) }
    rgb[color] = found
  end
  return found
end

local gaps = {}
local function gap(a, b)
  if a == b then return 0 end
  local key = a .. b
  local found = gaps[key]
  if not found then
    local p, q = parts(a), parts(b)
    found = (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2
    gaps[key] = found
  end
  return found
end

-- The two colors that come closest to all pixels together.
local function best_pair(px, colors)
  local best, one, two
  for i = 1, #colors do
    for j = i + 1, #colors do
      local a, b, sum = colors[i], colors[j], 0
      for k = 1, #px do sum = sum + math.min(gap(px[k], a), gap(px[k], b)) end
      if not best or sum < best then best, one, two = sum, a, b end
    end
  end
  return one, two
end

local memo, size = {}, 0

-- px: 2 or 8 colors. Returns the character, its color and the color behind it.
function C.encode(px)
  local key = table.concat(px)
  local found = memo[key]
  if found then return found[1], found[2], found[3] end
  local colors, seen = {}, {}
  for i = 1, #px do
    if not seen[px[i]] then seen[px[i]] = true colors[#colors + 1] = px[i] end
  end
  if #colors == 1 then
    found = { " ", colors[1], colors[1] }
  else
    local fg, bg = colors[1], colors[2]
    if #colors > 2 then fg, bg = best_pair(px, colors) end
    if gap(px[#px], fg) < gap(px[#px], bg) then fg, bg = bg, fg end
    if #px == 2 then
      found = { "▀", fg, bg }
    else
      local mask, bit = 0, 1
      for i = 1, 8 do
        if gap(px[i], fg) < gap(px[i], bg) then mask = mask + bit end
        bit = bit * 2
      end
      found = { C.octant[mask], fg, bg }
    end
  end
  if size > 20000 then memo, size = {}, 0 end
  memo[key], size = found, size + 1
  return found[1], found[2], found[3]
end

return C
