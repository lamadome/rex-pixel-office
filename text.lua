-- Text width and color codes for a normal terminal. The plugin gets these from Rex instead.
local T = {}

local WIDE = { { 0x1100, 0x115F }, { 0x231A, 0x231B }, { 0x23E9, 0x23EC }, { 0x25FD, 0x25FE }, { 0x2614, 0x2615 }, { 0x2648, 0x2653 },
  { 0x26AA, 0x26AB }, { 0x26BD, 0x26BE }, { 0x26C4, 0x26C5 }, { 0x2705, 0x2705 }, { 0x270A, 0x270B }, { 0x2728, 0x2728 },
  { 0x274C, 0x274E }, { 0x2753, 0x2757 }, { 0x2795, 0x2797 }, { 0x2B1B, 0x2B1C }, { 0x2B50, 0x2B55 }, { 0x2E80, 0x303E },
  { 0x3041, 0xA4CF }, { 0xA960, 0xA97F }, { 0xAC00, 0xD7A3 }, { 0xF900, 0xFAFF }, { 0xFE30, 0xFE6F }, { 0xFF00, 0xFF60 },
  { 0xFFE0, 0xFFE6 }, { 0x1F300, 0x1F64F }, { 0x1F680, 0x1F6FF }, { 0x1F7E0, 0x1F7EB }, { 0x1F900, 0x1F9FF }, { 0x1FA70, 0x1FAFF },
  { 0x20000, 0x3FFFD } }

local function columns(code)
  if code < 0x300 then return 1 end
  if code <= 0x36F or (code >= 0x1AB0 and code <= 0x1AFF) or (code >= 0x20D0 and code <= 0x20FF) then return 0 end
  for _, r in ipairs(WIDE) do if code >= r[1] and code <= r[2] then return 2 end end
  return 1
end

local function each(value) -- one character and its width at a time
  return value:gmatch("[%z\1-\127\194-\244][\128-\191]*")
end
local function width_of(char)
  local b = char:byte()
  if b < 0x80 then return 1 end
  local code = b >= 0xF0 and b % 8 or b >= 0xE0 and b % 16 or b % 32
  for i = 2, #char do code = code * 64 + char:byte(i) % 64 end
  return columns(code)
end

function T.width(value)
  local n = 0
  for char in each(value) do n = n + width_of(char) end
  return n
end

function T.truncate(value, width, tail)
  if T.width(value) <= width then return value end
  tail = tail or ""
  local room, out, n = width - T.width(tail), {}, 0
  if room < 0 then return "" end
  for char in each(value) do
    local w = width_of(char)
    if n + w > room then break end
    out[#out + 1], n = char, n + w
  end
  return table.concat(out) .. tail
end

local function rgb(color)
  return tonumber(color:sub(2, 3), 16) .. ";" .. tonumber(color:sub(4, 5), 16) .. ";" .. tonumber(color:sub(6, 7), 16)
end
function T.style(s)
  local codes = "\27[0;" .. (s.bold and "1;" or "") .. "38;2;" .. rgb(s.fg) .. ";48;2;" .. rgb(s.bg) .. "m"
  return function(value) return codes .. value end
end

-- Splits what a terminal sends into keys, clicks and reports. Returns them and an unfinished rest.
local NAMES = { A = "up", B = "down", C = "right", D = "left" }
function T.input(data)
  local out, i = {}, 1
  while i <= #data do
    local char = data:sub(i, i)
    if char ~= "\27" then
      out[#out + 1] = { key = char == "\t" and "tab" or (char == "\r" or char == "\n") and "enter" or char }
      i = i + 1
    else
      local intro = data:sub(i + 1, i + 1)
      if intro == "" then return out, data:sub(i) end
      if intro == "O" then
        if #data < i + 2 then return out, data:sub(i) end
        out[#out + 1] = { key = NAMES[data:sub(i + 2, i + 2)] or "" }
        i = i + 3
      elseif intro == "[" then
        local args, final = data:match("^([0-?]*)[ -/]*([@-~])", i + 2)
        if not final then return out, #data - i < 64 and data:sub(i) or "" end
        local _, last = data:find("^[0-?]*[ -/]*[@-~]", i + 2)
        local button, x, y = args:match("^<(%d+);(%d+);(%d+)$")
        local rows, cols = args:match("^(%d+);(%d+)$")
        if button and (final == "M" or final == "m") then
          out[#out + 1] = { mouse = tonumber(button), x = tonumber(x), y = tonumber(y), press = final == "M" }
        elseif final == "R" and rows then
          out[#out + 1] = { rows = tonumber(rows), columns = tonumber(cols) }
        elseif NAMES[final] then
          out[#out + 1] = { key = NAMES[final] }
        end
        i = last + 1
      else
        i = i + 2
      end
    end
  end
  return out, ""
end

return T
