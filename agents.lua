-- Reads which agents run in Rex and what they report. Read-only.
-- Uses Rex's Program Status records, which Claude Code and other agents send.
local A = {}

local TERMINAL = "com.superlogical.terminal"
local STATES = { idle = true, working = true, done = true, blocked = true, error = true }
local APPS = {}
for app in ("claude-code claude codex copilot crush gemini opencode pi vibe cursor aider amp goose"):gmatch("%S+") do
  APPS[app] = true
end

-- Makes text from another program safe to draw on one line: no control,
-- invisible or direction-changing characters, and no broken UTF-8.
function A.clean(text, limit)
  if type(text) ~= "string" then return "" end
  local out, count, i, n = {}, 0, 1, #text
  limit = limit or 200
  while i <= n and count < limit do
    local b = text:byte(i)
    local size = b < 0x80 and 1 or b >= 0xC2 and b < 0xE0 and 2 or b >= 0xE0 and b < 0xF0 and 3
      or b >= 0xF0 and b < 0xF5 and 4 or 0
    local code = size == 1 and b or size == 2 and b % 32 or size == 3 and b % 16 or b % 8
    for k = 1, size - 1 do
      local c = text:byte(i + k)
      if not c or c < 0x80 or c > 0xBF then size = 0 break end
      code = code * 64 + c % 64
    end
    if size == 0 then
      i = i + 1
    else
      local space = code == 0x20 or code == 0xA0 or (code >= 0x09 and code <= 0x0D)
      local bad = code < 0x20 or (code >= 0x7F and code < 0xA0) or code == 0xAD or code == 0x61C
        or (code >= 0x200B and code <= 0x200F) or (code >= 0x2028 and code <= 0x202E)
        or (code >= 0x2060 and code <= 0x206F) or code == 0xFEFF or (code >= 0xFE00 and code <= 0xFE0F)
        or (code >= 0xD800 and code <= 0xDFFF) or (size == 3 and code < 0x800) or (size == 4 and code < 0x10000)
        or code > 0x10FFFF or (code >= 0xE0000 and code <= 0xE0FFF)
      if space then
        if count > 0 and out[count] ~= " " then count = count + 1 out[count] = " " end
      elseif not bad then
        count = count + 1
        out[count] = text:sub(i, i + size - 1)
      end
      i = i + size
    end
  end
  if out[count] == " " then out[count] = nil end
  return table.concat(out)
end

local function short(session_id) return "session " .. session_id:sub(-6) end

-- Turns one terminal's records into agents: the main one first, then its helpers.
function A.from_records(records, block)
  local main, helpers = nil, {}
  for _, r in ipairs(records or {}) do
    local app = r.effective_app or r.app
    if STATES[r.state] and app and APPS[app] then
      local helper = r.id ~= nil and r.id ~= ""
      local agent = {
        id = block.block_id .. (helper and "/" .. r.id or ""),
        block = block.block_id, session = block.session, session_label = block.session_label,
        helper = helper, state = r.state, kind = r.kind, app = app,
        message = A.clean(r.msg), name = A.clean(r.title, 60),
      }
      if helper then
        if app == "claude-code" and #r.id == 9 and r.id:match("^b%w+$") then
          -- Claude also reports background commands, with the whole command as the title.
          agent.message = "Running " .. A.clean(r.title)
          agent.name = "command"
        end
        if agent.name == "" then agent.name = "helper" end
        helpers[#helpers + 1] = agent
      else
        main = agent
      end
    end
  end
  table.sort(helpers, function(a, b) return a.id < b.id end)
  if main then table.insert(helpers, 1, main) end
  return helpers
end

local function title_of(target)
  local reply = rex.block.call(TERMINAL, "title", target)
  -- Claude puts a spinner or star before its title.
  local title = A.clean(reply and reply.title, 60):gsub("^[^%w]+", "")
  return title
end

-- Reads every agent in every session in small steps, each with one or two questions to Rex.
-- Returns a function that returns true, and the list or nil and a message, once it's done.
function A.reader()
  local out, sessions, blocks, at = {}, nil, {}, 1
  return function()
    if not sessions then
      local list, err = rex.call("session.list")
      if not list then return true, nil, err end
      sessions = list.sessions or {}
      return false
    end
    local b = blocks[at]
    if b then
      at = at + 1
      local target = { session_id = b.session, block_id = b.block_id }
      local reply = rex.block.call(TERMINAL, "program_status", target)
      for _, agent in ipairs(A.from_records(reply and reply.records, b)) do
        if not agent.helper and agent.name == "" then
          local name = title_of(target)
          if name == "" then name = A.clean(b.label, 60) end
          agent.name = name ~= "" and name or agent.app or "agent"
        end
        out[#out + 1] = agent
      end
      return false
    end
    local s = table.remove(sessions, 1)
    if not s then return true, out end
    local label = A.clean(s.label, 40)
    if label == "" then label = short(s.session_id) end
    local view = rex.call("session.list_blocks", { session_id = s.session_id })
    blocks, at = {}, 1
    for _, block in ipairs(view and view.blocks or {}) do
      if block.creator_name == TERMINAL then
        blocks[#blocks + 1] = { block_id = block.block_id, session = s.session_id, session_label = label, label = block.label }
      end
    end
    return false
  end
end

-- All of it at once. The plugin calls it from a timer: Rex lets a block's own callbacks reach only
-- their own session.
function A.scan()
  local step = A.reader()
  while true do
    local done, list, err = step()
    if done then return list, err end
  end
end

-- Goes to an agent's pane. Returns nil when the person is there, or a hint.
-- An office beside other panes comes along, so it stays next to the agent.
-- Call it from a plugin timer, like scan.
function A.jump(agent, office_id)
  local list = rex.call("session.list")
  local home, owner, window, target, neighbours = nil, nil, nil, nil, {}
  for _, s in ipairs(list and list.sessions or {}) do
    local view = rex.call("session.list_blocks", { session_id = s.session_id })
    for _, b in ipairs(view and view.blocks or {}) do
      if b.window_id then neighbours[b.window_id] = (neighbours[b.window_id] or 0) + 1 end
      if b.block_id == office_id then home, owner, window = s.session_id, b.owner, b.window_id end
      if b.block_id == agent.block then target = b.window_id end
    end
  end
  if home == agent.session and window and target and window ~= target and neighbours[window] > 1 then
    rex.call("session.move_block", { session_id = home, block_id = office_id, anchor_block_id = agent.block,
      direction = "horizontal", side = "after", ratio = 0.68 })
  end
  local _, err = rex.call("session.focus_block", { session_id = agent.session, block_id = agent.block })
  if err then return "Couldn't go there: " .. A.clean(tostring(err), 80) end
  if home == agent.session then return nil end
  -- Another session: only the app can switch what it shows.
  if owner then
    local _, failed = rex.call("client.perform", {
      client_id = owner, action = "session.select", session_id = agent.session,
      args = { session_id = agent.session }, timeout_ms = 3000,
    })
    if not failed then return nil end
  end
  return "Ready in session " .. agent.session_label .. ". Open it, or allow Remote Control in Rex to jump there."
end

return A
