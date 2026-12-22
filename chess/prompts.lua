-- What the board asks: the computer menu, yes-or-no questions such as "Start a
-- new game?", and which piece a pawn becomes.

local Match = require("chess.match")
local Play = require("chess.play")
local Rules = require("chess.rules")
local Seats = require("chess.seats")
local Stockfish = require("chess.stockfish")

local Prompts = {}

-- The computer menu -------------------------------------------------------

-- The menu's buttons. Each has the key that presses it, its text, whether it's
-- the choice in force, and what it does.
function Prompts.computer_menu(block)
  local computer = block.state.computer
  local side = computer and computer.side or Match.side_name(not Match.white_to_move(block))

  local items = {}
  for i, level in ipairs(Stockfish.LEVELS) do
    items[i] = {
      key = tostring(i),
      text = level.name,
      chosen = computer and computer.level == level.name,
      run = function() Play.add_computer(block, level.name, side) end,
    }
  end
  if computer then
    items[#items + 1] = {
      key = "w",
      text = "swap sides",
      run = function() Play.add_computer(block, computer.level, Match.other_side(side)) end,
    }
    items[#items + 1] = {
      key = "0",
      text = "off",
      run = function() Play.remove_computer(block) end,
    }
  end
  return items
end

-- Questions ---------------------------------------------------------------

-- What each kind of question says, and what a yes does.
local QUESTIONS = {
  new = {
    text = function() return "Start a new game?" end,
    on_yes = Play.new_game,
  },
  undo = {
    text = function() return "Take back the last move?" end,
    on_yes = Play.take_back,
  },
  draw = {
    text = function() return "Draw offered. Accept?" end,
    on_yes = function(block) Match.finish(block, "1/2-1/2", "agreement") end,
  },
  resign = {
    text = function(white) return Match.side_title(white) .. " resigns?" end,
    on_yes = function(block, question) Match.finish(block, question.white and "0-1" or "1-0", "resignation") end,
  },
}

-- Whether an app plays white, going by the seats: its own, or the empty one
-- when only the other is taken. Nil when the seats don't say.
local function plays_white(block, app)
  local has_white, has_black = Seats.has(block, "white", app), Seats.has(block, "black", app)
  if has_white ~= has_black then return has_white end
  if Seats.any_taken(block) and not Seats.both_taken(block) then return block.state.white == nil end
end

-- Ask a question: "new", "undo", "draw" or "resign".
function Prompts.ask(block, kind)
  local state = block.state
  local is_over, move_count = Match.result(block) ~= nil, #state.moves

  if kind == "undo" and move_count == 0 then return Match.say(block, "There's no move to take back.") end
  if (kind == "resign" or kind == "draw") and is_over then return Match.say(block, "The game is already over.") end
  if kind == "draw" and state.computer then return Match.say(block, "The computer doesn't take draws.") end
  if kind == "new" and (is_over or move_count == 0) then return Play.new_game(block) end

  local white, asker = Match.white_to_move(block), nil
  if Seats.any_taken(block) then
    asker = Seats.look_up_apps(block)
    local is_player = Seats.has(block, "white", asker) or Seats.has(block, "black", asker)
    if Seats.both_taken(block) and not is_player then return Match.say(block, "Only the players can do that.") end
    local seated_white = plays_white(block, asker)
    if seated_white ~= nil then white = seated_white end
  end
  -- Someone may have moved while the seats were looked up.
  if #state.moves ~= move_count then return end
  if state.computer then white = state.computer.side == "black" end

  block.cache.question = {
    kind = kind,
    text = QUESTIONS[kind].text(white),
    white = white, -- The side asking.
    asker = asker,
  }
end

-- Why the app that's typing can't agree to a question, or nil if it can.
local function objection(block, question)
  local app = Seats.look_up_apps(block)
  if not Seats.both_taken(block) then return nil end
  if app == question.asker then return "Your opponent has to answer that." end
  if not Seats.has(block, "white", app) and not Seats.has(block, "black", app) then
    return "Only the players can do that."
  end
end

function Prompts.answer(block, yes)
  local question, state = block.cache.question, block.state

  -- When both seats are taken, the other player has to agree.
  local has_opponent = Seats.both_taken(block) and state.white.id ~= state.black.id
  if yes and has_opponent and question.kind ~= "resign" then
    local problem = objection(block, question)
    if problem then return Match.say(block, problem) end
    -- It may have been answered while the seats were looked up.
    if block.cache.question ~= question then return end
  end

  block.cache.question, block.cache.message = nil, nil
  if yes then QUESTIONS[question.kind].on_yes(block, question) end
end

-- Promotion ---------------------------------------------------------------

-- The squares that offer a piece to promote to: the pawn's new square, then
-- the three behind it.
function Prompts.promotion_choices(block)
  local choices, from_to = {}, block.cache.promoting
  if not from_to then return choices end
  local square = Rules.square_named(from_to:sub(3, 4))
  local towards_middle = Rules.rank_of(square) == 8 and -8 or 8
  for i, piece in ipairs{ "Q", "N", "R", "B" } do
    choices[square + towards_middle * (i - 1)] = piece
  end
  return choices
end

function Prompts.promote_to(block, piece)
  Play.try_move(block, block.cache.promoting .. piece:lower())
end

return Prompts
