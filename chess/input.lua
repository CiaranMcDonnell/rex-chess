-- Keys and mouse clicks.

local Match = require("chess.match")
local Play = require("chess.play")
local Prompts = require("chess.prompts")
local Rules = require("chess.rules")
local Seats = require("chess.seats")

local Input = {}

local FIRST_CURSOR = Rules.square_named("e2")
local MAX_TYPED = 8

-- Directions are { files, ranks }, with white at the bottom.
local ARROWS = { up = { 0, 1 }, down = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }

-- None of these can start a move, so "nf3" and "rd1" can be typed as they are.
local COMMANDS = {
  p = function(block) Prompts.ask(block, "new") end,
  u = function(block) Prompts.ask(block, "undo") end,
  x = function(block) Prompts.ask(block, "resign") end,
  ["="] = function(block) Prompts.ask(block, "draw") end,
  s = Seats.sit,
  m = function(block) block.cache.menu_open = true end,
  v = function(block) block.state.flip = not block.state.flip end,
  y = function(block)
    block:copy(Match.to_pgn(block))
    Match.say_good_news(block, "Copied the game as PGN.")
  end,
}

-- Keys --------------------------------------------------------------------

local function is_escape(key) return key == "escape" or key == "esc" end
local function is_confirm(key) return key == "enter" or key == "space" end

local function menu_key(block, event)
  block.cache.menu_open = false
  for _, item in ipairs(Prompts.computer_menu(block)) do
    if event.text == item.key then return item.run() end
  end
end

local function question_key(block, event)
  if event.text == "y" then
    Prompts.answer(block, true)
  elseif event.text == "n" or is_escape(event.key) then
    Prompts.answer(block, false)
  end
end

local function promotion_key(block, event)
  local piece = event.key == "enter" and "q" or (event.text or ""):lower()
  if piece:match("^[qrbn]$") then
    Prompts.promote_to(block, piece)
  elseif is_escape(event.key) then
    Match.clear_input(block)
  end
end

local function move_cursor(block, arrow)
  local cursor = block.cache.cursor or FIRST_CURSOR
  local direction = block.state.flip and -1 or 1
  local file = Rules.file_of(cursor) + arrow[1] * direction
  local rank = Rules.rank_of(cursor) + arrow[2] * direction
  block.cache.cursor = Rules.square_at(file, rank) or cursor
end

-- A letter is a command, unless it's part of a move being typed.
local function type_text(block, text)
  local cache = block.cache
  if cache.typed == "" and COMMANDS[text] then
    cache.message = nil
    COMMANDS[text](block)
  elseif text:match("[%w=+#%-]") and #cache.typed < MAX_TYPED then
    cache.message = nil
    cache.typed = cache.typed .. text
  end
end

local function board_key(block, event)
  local cache, key, text = block.cache, event.key, event.text
  if ARROWS[key] then
    move_cursor(block, ARROWS[key])
  elseif is_escape(key) then
    Match.clear_input(block)
  elseif key == "backspace" then
    cache.typed = cache.typed:sub(1, -2)
  elseif is_confirm(key) then
    if cache.typed ~= "" then return Play.try_move(block, cache.typed) end
    Play.choose_square(block, cache.cursor or FIRST_CURSOR)
  elseif text and #text == 1 then
    type_text(block, text)
  end
end

function Input.key(block, event)
  local cache = block.cache
  -- The cursor shows while the arrows are in use, and hides on any other key.
  cache.cursor_visible = ARROWS[event.key] ~= nil or (cache.cursor_visible and is_confirm(event.key))
  cache.typed = cache.typed or ""

  if cache.menu_open then return menu_key(block, event) end
  if cache.question then return question_key(block, event) end
  if cache.promoting then return promotion_key(block, event) end
  board_key(block, event)
end

-- Mouse -------------------------------------------------------------------

-- The square at a cell of the pane, or nil.
local function square_under(block, x, y)
  local layout = block.cache.layout
  if not layout then return nil end
  local file = math.floor((x - layout.x) / layout.square_width) + 1
  local rank = 8 - math.floor((y - layout.y) / layout.square_height)
  if block.state.flip then file, rank = 9 - file, 9 - rank end
  return Rules.square_at(file, rank)
end

local function click_promotion(block, square)
  local piece = square and Prompts.promotion_choices(block)[square]
  if piece then return Prompts.promote_to(block, piece) end
  Match.clear_input(block)
end

-- Press the button under the mouse. A click anywhere else closes the menu.
local function click_button(block, event)
  block.cache.menu_open = false
  for _, button in ipairs(block.cache.buttons or {}) do
    if event.y == button.y and event.x >= button.first_x and event.x <= button.last_x then
      return button.run()
    end
  end
end

function Input.mouse(block, event)
  if event.button ~= "left" then return end
  local cache = block.cache
  local square = square_under(block, event.x, event.y)
  cache.cursor_visible = false

  if cache.question or cache.promoting or cache.menu_open then
    cache.pressed = nil
    if event.kind ~= "press" then return end
    if cache.promoting then return click_promotion(block, square) end
    return click_button(block, event)
  end

  if event.kind == "press" then
    cache.pressed = square
    if square then
      cache.typed = ""
      Play.choose_square(block, square)
    end
  elseif event.kind == "release" then
    -- Let go on another square: the piece was dragged there.
    local was_dragged = square and cache.pressed and square ~= cache.pressed
    if was_dragged and cache.selected == cache.pressed then Play.choose_square(block, square) end
    cache.pressed = nil
  end
end

return Input
