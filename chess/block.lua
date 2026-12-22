-- The chess board, as a Rex block. Rex runs this file in the plugin's own
-- process; init.lua only declares it.
--
--   match.lua      the game on the board, and what Rex saves of it
--   rules.lua      the rules of chess, with no Rex in them
--   play.lua       making moves, and the computer's turns
--   seats.lua      who may move which side
--   prompts.lua    the menu, the questions and promotion
--   input.lua      keys and clicks
--   view.lua       drawing, with artwork.lua and the drawings in pieces.lua
--   stockfish.lua  running Stockfish
--
-- picker.lua is the New Game picker. It runs in the config, with init.lua.

local Input = require("chess.input")
local Match = require("chess.match")
local Play = require("chess.play")
local Rules = require("chess.rules")
local Seats = require("chess.seats")
local Stockfish = require("chess.stockfish")
local View = require("chess.view")

-- What the "state" method returns, for scripts.
local function describe(block)
  local game = Match.game(block)
  local result, reason = Match.result(block)
  return {
    fen = Rules.to_fen(game.position),
    turn = Match.side_name(game.position.white),
    check = game.check,
    result = result,
    reason = reason,
    moves = rex.json.array(game.sans),
  }
end

local function run_move(block, args, ctx)
  local san, problem = Play.move(block, args.move, ctx and ctx.client_id)
  if not san then return nil, problem end
  local reply = describe(block)
  reply.san = san
  return reply
end

local BAD_SIDE = "side must be white or black."
local function is_side(side) return side == "white" or side == "black" end

-- Why the computer can't play a side at a level, or nil if it can.
local function computer_problem(level, side)
  if level ~= "off" and not Stockfish.find_level(level) then
    return "The levels are easy, medium, hard, max and off."
  end
  if not is_side(side) then return BAD_SIDE end
  if level ~= "off" and not Stockfish.is_installed() then return "Stockfish isn't installed." end
end

local function set_computer(block, level, side)
  if level ~= "off" then
    Play.add_computer(block, level, side)
  elseif block.state.computer then
    Play.remove_computer(block)
  end
end

local function run_computer(block, args)
  local level, side = args.level, args.side or "black"
  local problem = computer_problem(level, side)
  if problem then return nil, problem end
  set_computer(block, level, side)
  return { computer = block.state.computer }
end

local function run_new(block, args, ctx)
  local level, side = args.computer, args.side or "black"
  if args.side and not level then return nil, "side is the computer's, so it needs computer too." end
  local problem = level and computer_problem(level, side)
  if problem then return nil, problem end
  local allowed, objection = Seats.may_change_game(block, ctx and ctx.client_id)
  if not allowed then return nil, objection end

  Play.new_game(block)
  if level then set_computer(block, level, side) end
  return describe(block)
end

local function run_undo(block, _, ctx)
  local allowed, objection = Seats.may_change_game(block, ctx and ctx.client_id)
  if not allowed then return nil, objection end
  if #block.state.moves == 0 then return nil, "There's no move to take back." end
  Play.take_back(block)
  return describe(block)
end

local function run_load(block, args, ctx)
  local allowed, objection = Seats.may_change_game(block, ctx and ctx.client_id)
  if not allowed then return nil, objection end
  local loaded, problem = Play.load(block, args.pgn)
  if not loaded then return nil, problem end
  Match.say_good_news(block, "Loaded a game.")
  return describe(block)
end

local function run_resign(block, args, ctx)
  local side = args.side
  if not is_side(side) then return nil, BAD_SIDE end
  if Seats.any_taken(block) then Seats.look_up_apps(block) end
  local seat, computer = block.state[side], block.state.computer
  if seat and not Seats.has(block, side, ctx and ctx.client_id) then
    return nil, "Only " .. seat.name .. " can resign for " .. side .. "."
  end
  if computer and computer.side == side then return nil, "The computer plays " .. side .. "." end
  if Match.result(block) then return nil, "The game is already over." end

  Play.stop_thinking(block)
  Match.clear_input(block)
  block.cache.question = nil
  Match.finish(block, side == "white" and "0-1" or "1-0", "resignation")
  return describe(block)
end

local function list_legal_moves(block, args)
  local from = args.from and Rules.square_named(args.from)
  if args.from and not from then return nil, "from must be a square, such as e2." end

  local game, moves = Match.game(block), {}
  if not Match.result(block) then
    for _, move in ipairs(game.legal) do
      if not from or move.from == from then
        moves[#moves + 1] = { san = Rules.to_san(game.position, move, game.legal), uci = Rules.to_uci(move) }
      end
    end
  end
  return { turn = Match.side_name(game.position.white), moves = rex.json.array(moves) }
end

rex.block_type{
  name = "org.rexchess.game",
  title = "Chess",
  description = "A chess game that everyone in the session shares.",
  create = function(block)
    Match.game(block) -- Load a saved game now, so one that's broken is noticed.
    Play.start_computer(block)
  end,
  close = Play.stop_thinking,
  draw = View.draw,
  key = Input.key,
  on = { mouse = Input.mouse },
  events = {
    moved = { san = "string", uci = "string", fen = "string", result = "string?" },
  },
  methods = {
    computer = {
      description = "Have the computer play a side (black by default) at a level: easy, medium, hard, max or off.",
      args = { level = "string", side = "string?" },
      run = run_computer,
    },
    legal_moves = {
      description = "List the moves the side to move can make, or only those of the piece on one square.",
      args = { from = "string?" },
      run = list_legal_moves,
    },
    load = {
      description = "Replace the game with one from PGN, or from just its moves, such as 1. e4 e5 2. Nf3.",
      args = { pgn = "string" },
      run = run_load,
    },
    move = {
      description = "Play a move for the side to move, such as e4, Nf3, O-O or e7e8q.",
      args = { move = "string" },
      run = run_move,
    },
    new = {
      description = "Start a new game. The computer keeps playing if it was, unless computer gives a level or off."
        .. " side is the computer's, black by default.",
      args = { computer = "string?", side = "string?" },
      run = run_new,
    },
    resign = {
      description = "Resign for a side, white or black.",
      args = { side = "string" },
      run = run_resign,
    },
    undo = {
      description = "Take back the last move, and the computer's answer to it.",
      run = run_undo,
    },
    state = {
      description = "Return the position, whose turn it is, and the moves so far.",
      run = describe,
    },
  },
}
