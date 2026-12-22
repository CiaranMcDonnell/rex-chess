-- The New Game picker, in Rex's own command palette. This runs in Rex's config,
-- not in the block: only an action can open the palette.

local Stockfish = require("chess.stockfish")

local Picker = {}

local CREATOR, FLAVOR = "org.rexchess", "org.rexchess.game"

local function is_board(block_id)
  if not block_id then return false end
  local reply = rex.session.list_blocks{}
  for _, block in ipairs(reply and reply.blocks or {}) do
    if block.block_id == block_id then return block.flavor == FLAVOR end
  end
  return false
end

local function call(block_id, method, args)
  args.block_id = block_id
  local reply, err = rex.block.call(CREATOR, method, args)
  if not reply then error("chess: " .. tostring(err), 0) end
  return reply
end

-- Pass on the answer to a question. It's nil if the person closed it, and an
-- error if no app could ask them.
local function answer(value, why, detail)
  if value == nil and why ~= "cancelled" and why ~= "timeout" then
    error("chess: no Rex app could show the New Game list (" .. tostring(detail or why) .. ")", 0)
  end
  return value
end

-- What to do, as a method of the board and its arguments. Nil if the person
-- changed their mind.
local function ask(title, has_computer)
  local items = { { id = "people", title = "Two players", subtitle = "Everyone in this session", icon = "person" } }
  if has_computer then
    for _, level in ipairs(Stockfish.LEVELS) do
      items[#items + 1] = { id = level.name, title = "Computer: " .. level.name, icon = "gear" }
    end
  end
  items[#items + 1] = { id = "load", title = "Load a saved game…", subtitle = "Paste PGN or moves", icon = "document" }

  local choice = answer(rex.ui.pick{ title = title, placeholder = "Who do you want to play?", items = items })
  if not choice then return end
  if choice == "people" then return "new", { computer = "off" } end
  if choice == "load" then
    local pgn = answer(rex.ui.input{ title = "Load a game", placeholder = "1. e4 e5 2. Nf3 …", confirm = "Load" })
    if not pgn then return end
    return "load", { pgn = pgn }
  end

  local computers_side = answer(rex.ui.pick{
    title = "Which side do you want?",
    items = { { id = "black", title = "White" }, { id = "white", title = "Black" } },
  })
  if not computers_side then return end
  return "new", { computer = choice, side = computers_side }
end

-- Ask, then set up the board the person is on, or open one with `open_board`.
function Picker.run(ctx, open_board, has_computer)
  local board = is_board(ctx.block_id) and ctx.block_id or nil
  local title = "New chess game"
  if board then
    local state = call(board, "state", {})
    if #state.moves > 0 and not state.result then title = "New chess game (ends this one)" end
  end

  local method, args = ask(title, has_computer)
  if not method then return end
  board = board or open_board(ctx).block_id
  call(board, method, args)
end

return Picker
