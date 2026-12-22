-- The game on a board: its position, its result, and the message under it.
--
-- `block` is always the Rex block. Rex saves block.state, which holds:
--   moves             the game so far, as UCI moves
--   result, why       set when it ended by resignation or agreement, or a loaded
--                     game had a result; then there's no why
--   white, black      who has each seat, as { id = client, name = text }
--   computer          { side = "black", level = "easy" } while it plays
--   flip              whether black is at the bottom
-- block.cache holds what can be worked out again, or doesn't matter after a
-- restart: the position, the cursor, and the question or message on screen.

local Rules = require("chess.rules")

local Match = {}

function Match.side_name(white) return white and "white" or "black" end
function Match.side_title(white) return white and "White" or "Black" end
function Match.other_side(side) return side == "white" and "black" or "white" end

function Match.game(block)
  if not block.cache.game then
    block.state.moves = block.state.moves or {}
    block.cache.game = Rules.replay(block.state.moves)
  end
  return block.cache.game
end

function Match.white_to_move(block) return Match.game(block).position.white end

-- The result and the reason for it, or nil while the game goes on.
function Match.result(block)
  local game = Match.game(block)
  if block.state.result then return block.state.result, block.state.why end
  return game.result, game.reason
end

-- End the game for a reason that isn't on the board.
function Match.finish(block, result, reason)
  block.state.result, block.state.why = result, reason
end

function Match.reset(block)
  block.state.moves = {}
  block.state.result, block.state.why = nil, nil
  block.cache.game = nil
end

-- Put a game from PGN on the board. Returns true, or nil and why not.
function Match.load(block, text)
  local game, moves, result = Rules.read_pgn(text)
  if not game then return nil, moves end

  Match.reset(block)
  block.state.moves, block.cache.game = moves, game
  -- A result the board doesn't show was agreed, resigned or lost on time. PGN
  -- doesn't say which.
  if not game.result and result ~= "*" then Match.finish(block, result, nil) end
  return true
end

function Match.remove_last_move(block)
  table.remove(block.state.moves)
  block.state.result, block.state.why = nil, nil
  block.cache.game = nil
end

-- Show a message under the board.
function Match.say(block, text) block.cache.message = { text = text } end
function Match.say_good_news(block, text) block.cache.message = { text = text, good = true } end

-- Forget a half-made move, and any message.
function Match.clear_input(block)
  local cache = block.cache
  cache.selected, cache.promoting, cache.message = nil, nil, nil
  cache.typed = ""
end

function Match.player_name(block, white)
  local side = Match.side_name(white)
  local computer, seat = block.state.computer, block.state[side]
  if computer and computer.side == side then return "Computer (" .. computer.level .. ")" end
  return seat and seat.name
end

-- The game as PGN, for pasting into an analysis site.
function Match.to_pgn(block)
  local result = Match.result(block) or "*"
  local function tag(name, value) return "[" .. name .. ' "' .. value:gsub('[\\"]', "") .. '"]\n' end

  local words = {}
  for i, san in ipairs(Match.game(block).sans) do
    local is_white = i % 2 == 1
    words[#words + 1] = is_white and (i + 1) / 2 .. ". " .. san or san
  end
  words[#words + 1] = result

  return tag("White", Match.player_name(block, true) or "?")
    .. tag("Black", Match.player_name(block, false) or "?")
    .. tag("Result", result)
    .. "\n" .. table.concat(words, " ") .. "\n"
end

return Match
