-- Seats: who may move which side.
--
-- Rex doesn't say who pressed a key, but it does record which app last typed
-- in a pane: its owner. A seat remembers that app. With no one seated, anyone
-- can move either side.

local Match = require("chess.match")

local Seats = {}

-- Empty the seats of apps that have left, so a dropped connection can't lock
-- a game.
local function clear_abandoned(block, app_names)
  if not next(app_names) then return end
  for _, side in ipairs{ "white", "black" } do
    local seat = block.state[side]
    if seat and not app_names[seat.id] then block.state[side] = nil end
  end
end

-- The app that is typing, and the name of each connected app by its ID. Also
-- empties the seats of apps that have left.
--
-- This waits for the server, and other input may be handled meanwhile, so look
-- at the game again after calling it.
function Seats.look_up_apps(block)
  local app_names, typing = {}, nil

  local reply = rex.call("client.list")
  for _, client in ipairs(reply and reply.clients or {}) do
    app_names[client.client_id] = (client.info and client.info.label)
      or (client.principal and client.principal.display)
      or (client.info and client.info.name)
      or "someone"
  end

  reply = rex.session.list_blocks{}
  for _, other in ipairs(reply and reply.blocks or {}) do
    if other.block_id == block.id then typing = other.owner end
  end

  clear_abandoned(block, app_names)
  return typing, app_names
end

function Seats.any_taken(block) return block.state.white ~= nil or block.state.black ~= nil end
function Seats.both_taken(block) return block.state.white ~= nil and block.state.black ~= nil end

-- Whether an app has the seat of a side, "white" or "black".
function Seats.has(block, side, app)
  local seat = block.state[side]
  return seat ~= nil and seat.id == app
end

-- Whether an app may change the whole game without asking on the board: not
-- when two players have the seats. Returns true, or nil and why not.
function Seats.may_change_game(block, app)
  if Seats.any_taken(block) then Seats.look_up_apps(block) end
  if not Seats.both_taken(block) then return true end
  if Seats.has(block, "white", app) and Seats.has(block, "black", app) then return true end
  return nil, "Both seats are taken, so the players have to agree on the board."
end

-- Take a free seat, white's first. Pressed again, this moves from white to
-- black, and then leaves.
function Seats.sit(block)
  local state, computer = block.state, block.state.computer
  local me, app_names = Seats.look_up_apps(block)
  if not me then
    return Match.say(block, "Rex can't tell which app you're using, so you can't take a seat.")
  end

  local name = app_names[me] or "someone"
  local function is_free(side) return not state[side] and not (computer and computer.side == side) end
  local function take(side)
    state[side] = { id = me, name = name }
    Match.say(block, name .. " plays " .. side .. ".")
  end
  local function leave(side)
    state[side] = nil
    Match.say(block, name .. " left " .. side .. "'s seat.")
  end

  if Seats.has(block, "white", me) then
    leave("white")
    if is_free("black") then take("black") end
  elseif Seats.has(block, "black", me) then
    leave("black")
  elseif is_free("white") then
    take("white")
  elseif is_free("black") then
    take("black")
  else
    Match.say(block, computer and "The other seat is taken." or "Both seats are taken.")
  end
end

return Seats
