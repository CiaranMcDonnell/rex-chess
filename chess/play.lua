-- Playing moves, for people and for the computer. They're together because each
-- move a person makes sets the computer thinking, and its answer is a move too.

local Match = require("chess.match")
local Rules = require("chess.rules")
local Seats = require("chess.seats")
local Stockfish = require("chess.stockfish")

local Play = {}

-- A short pause, so an instant answer doesn't look like part of your move.
local PAUSE_BEFORE_THINKING = 0.4
local CHECK_INTERVAL = 0.1

local GAME_OVER = "The game is over. Press p to play again."
local COMPUTERS_MOVE = "It's the computer's move."

-- Making a move -----------------------------------------------------------

-- Play a move given as text, for whichever side is to move. Returns its
-- notation, or nil and why not.
local function make_move(block, text)
  local game = Match.game(block)
  if Match.result(block) then return nil, GAME_OVER end

  local move, problem = Rules.find_move(game.position, text, game.legal)
  if not move then
    if problem == "ambiguous" then return nil, text .. " could be more than one move. Say which piece." end
    return nil, text .. " isn't a legal move" .. (game.check and ": the king is in check." or ".")
  end

  local uci = Rules.to_uci(move)
  table.insert(block.state.moves, uci)
  Rules.play(game, move)

  Match.clear_input(block)
  block.cache.question = nil
  block.cache.cursor = move.to

  local san = game.sans[#game.sans]
  block:emit("moved", { san = san, uci = uci, fen = Rules.to_fen(game.position), result = game.result })
  Play.start_computer(block)
  return san
end

-- Play a person's move given as text, if it's their turn. `app` is the app
-- asking; without it, that's the one last typing in the pane. Returns the
-- move's notation, or nil and why not.
function Play.move(block, text, app)
  if Play.is_computers_turn(block) then return nil, COMPUTERS_MOVE end
  if Seats.any_taken(block) then
    local typing = Seats.look_up_apps(block)
    local side = Match.side_name(Match.white_to_move(block))
    local seat = block.state[side]
    if seat and seat.id ~= (app or typing) then
      return nil, "It's " .. seat.name .. "'s move (" .. side .. ")."
    end
  end
  return make_move(block, text)
end

-- The same, but show what went wrong under the board.
function Play.try_move(block, text)
  local san, problem = Play.move(block, text)
  if not san then
    Match.clear_input(block)
    Match.say(block, problem)
  end
end

-- Changing the whole game --------------------------------------------------

-- Drop anything half done on the board, and let the computer move if it's its
-- turn. Call this after changing the game other than by a move.
local function game_changed(block)
  Match.clear_input(block)
  block.cache.question, block.cache.cursor, block.cache.menu_open = nil, nil, false
  Play.start_computer(block)
end

function Play.new_game(block)
  Match.reset(block)
  game_changed(block)
end

function Play.take_back(block)
  Match.remove_last_move(block)
  -- Go back past the computer's move too, to the person's own.
  if Play.is_computers_turn(block) and #block.state.moves > 0 then Match.remove_last_move(block) end
  game_changed(block)
end

-- Put a game from PGN on the board. Returns true, or nil and why not.
function Play.load(block, text)
  local loaded, problem = Match.load(block, text)
  if not loaded then return nil, problem end
  game_changed(block)
  return true
end

-- The legal moves of the piece on a square, by the square each goes to.
function Play.moves_from(game, square)
  local by_target = {}
  for _, move in ipairs(game.legal) do
    if move.from == square then by_target[move.to] = move end
  end
  return by_target
end

-- Pick up the piece on a square, or move the one picked up to it.
function Play.choose_square(block, square)
  local game, cache = Match.game(block), block.cache
  if Match.result(block) then return Match.say(block, GAME_OVER) end
  if Play.is_computers_turn(block) then return Match.say(block, COMPUTERS_MOVE) end

  cache.cursor, cache.message = square, nil
  if cache.selected == square then
    cache.selected = nil
    return
  end

  local move = Play.moves_from(game, cache.selected)[square]
  if move then
    local from_to = Rules.square_name(move.from) .. Rules.square_name(move.to)
    if move.promotion then
      cache.promoting = from_to -- The player picks the piece next.
      return
    end
    return Play.try_move(block, from_to)
  end

  local piece = game.position.board[square]
  if piece ~= "." and Rules.is_white(piece) == game.position.white then
    cache.selected = square
  elseif cache.selected then
    Match.say(block, "That piece can't go to " .. Rules.square_name(square) .. ".")
    cache.selected = nil
  end
end

-- The computer ------------------------------------------------------------

function Play.is_computers_turn(block)
  local computer = block.state.computer
  return computer and not Match.result(block)
    and computer.side == Match.side_name(Match.white_to_move(block))
end

function Play.stop_thinking(block)
  if block.cache.job then block.cache.job.cancelled = true end
  block.cache.job = nil
end

local function computer_gives_up(block, reason)
  block.state.computer = nil
  Match.say(block, "The computer stopped playing: " .. tostring(reason))
  block:redraw()
end

-- Play the job's answer, or look again shortly if it isn't there yet.
local function check_job(block, job)
  if block.cache.job ~= job then return end
  if not job.move and not job.failed then
    block:after(CHECK_INTERVAL, function() check_job(block, job) end)
    return
  end

  block.cache.job = nil
  if job.failed then return computer_gives_up(block, job.failed) end
  local san, problem = make_move(block, job.move)
  if not san then return computer_gives_up(block, problem) end
  block:redraw()
end

-- Let the computer move, if it's its turn. Whatever it was thinking about
-- before is dropped, so call this whenever the game changes.
function Play.start_computer(block)
  local cache = block.cache
  Play.stop_thinking(block)
  cache.request = (cache.request or 0) + 1
  if not Play.is_computers_turn(block) then return end

  local request = cache.request
  block:after(PAUSE_BEFORE_THINKING, function()
    if cache.request ~= request or not Play.is_computers_turn(block) then return end
    -- A copy, because Stockfish reads the moves later, when they may have changed.
    local moves = { unpack(block.state.moves) }
    local level = Stockfish.find_level(block.state.computer.level) or Stockfish.LEVELS[1]
    cache.job = Stockfish.start(moves, level)
    check_job(block, cache.job)
  end)
end

-- Have the computer play a side, "white" or "black", at a level.
function Play.add_computer(block, level_name, side)
  if not Stockfish.is_installed() then
    return Match.say(block, "This needs Stockfish. Run the rex-chess installer again to get it.")
  end
  block.state.computer = { side = side, level = level_name }
  block.state[side] = nil
  block.state.flip = side == "white"
  block.cache.selected = nil
  Match.say_good_news(block, "The computer plays " .. side .. " (" .. level_name .. ").")
  Play.start_computer(block)
end

function Play.remove_computer(block)
  block.state.computer = nil
  Play.stop_thinking(block)
  Match.say(block, "The computer stopped playing.")
end

return Play
