-- Draws the board, the panel beside it, and the lines under it.

local Artwork = require("chess.artwork")
local Match = require("chess.match")
local Play = require("chess.play")
local Prompts = require("chess.prompts")
local Rules = require("chess.rules")

local style = rex.tui.style

local View = {}

-- Pieces and colors -------------------------------------------------------

-- "art", "symbols" or "letters"; see init.lua.
local PIECE_STYLE = (rex.settings or {}).pieces
local SYMBOLS = { K = "♚", Q = "♛", R = "♜", B = "♝", N = "♞", P = "♟" }

local function piece_text(piece)
  return PIECE_STYLE == "letters" and piece or SYMBOLS[piece:upper()]
end

-- Mid-toned squares, so white and black pieces both stand out on them.
local SQUARE_COLORS = {
  light = "#8fa5b2",
  dark = "#627f8f",
  last_move_light = "#a9a862",
  last_move_dark = "#8a8943",
  selected = "#4f9a6b",
  check = "#c2504a",
  capture = "#b06a58",
  cursor = "#d08a3c",
}

local SQUARE_STYLES = {}
for name, color in pairs(SQUARE_COLORS) do
  SQUARE_STYLES[name] = {
    white_piece = style{ fg = "#ffffff", bg = color, bold = true },
    black_piece = style{ fg = "#0c1116", bg = color, bold = true },
    dot = style{ fg = "#33454f", bg = color },
  }
end

local DIM = style{ dim = true }
local BOLD = style{ bold = true }
local BUTTON = style{ fg = "#0c1116", bg = "#e0a050" }
local CHOSEN_BUTTON = style{ fg = "#0c1116", bg = "#6fc28b", bold = true }
local WARNING = style{ fg = "#e0a050" }
local GOOD = style{ fg = "#6fc28b", bold = true }

-- Layout ------------------------------------------------------------------

-- Square sizes in cells, largest first.
local SQUARE_SIZES = {
  { 20, 10 }, { 18, 9 }, { 16, 8 }, { 14, 7 }, { 12, 6 }, { 10, 5 }, { 9, 5 }, { 8, 4 }, { 6, 3 }, { 4, 2 }, { 2, 1 },
}
local BOARD_X, BOARD_Y = 4, 2
local PANEL_WIDTH = 26
-- The rows that the board leaves for its letters and the text under it, and
-- the columns for its numbers.
local ROWS_AROUND, COLUMNS_AROUND = 5, 4

-- Fit the largest board into the frame. Returns nil if none fits.
local function measure(frame)
  for _, size in ipairs(SQUARE_SIZES) do
    local width, height = size[1], size[2]
    if frame.height >= 8 * height + ROWS_AROUND and frame.width >= 8 * width + COLUMNS_AROUND then
      return {
        x = BOARD_X,
        y = BOARD_Y,
        square_width = width,
        square_height = height,
        right = BOARD_X + 8 * width, -- The first column past the board.
        bottom = BOARD_Y + 8 * height, -- The first row past the board.
        has_panel = frame.width >= 8 * width + 6 + PANEL_WIDTH,
      }
    end
  end
end

-- How far into a square its middle cell is.
local function middle(size) return math.floor((size - 1) / 2) end

-- The board ---------------------------------------------------------------

-- Draw one square: its color, and the piece or the legal-move dot on it.
local function draw_square(frame, layout, x, y, square)
  local width, height = layout.square_width, layout.square_height
  local piece = square.piece ~= "." and square.piece or nil

  local drawing = piece or square.is_target and "dot"
  if drawing and PIECE_STYLE == "art" then
    local rows = Artwork.rows(drawing, width, height, SQUARE_COLORS[square.color])
    if rows then
      for i, spans in ipairs(rows) do frame:print(x, y + i - 1, unpack(spans)) end
      return
    end
  end

  local styles = SQUARE_STYLES[square.color]
  local is_black = piece and not Rules.is_white(piece)
  local piece_style = is_black and styles.black_piece or styles.white_piece
  for row = 0, height - 1 do frame:print(x, y + row, piece_style((" "):rep(width))) end

  local middle_x, middle_y = x + middle(width), y + middle(height)
  if piece then
    frame:print(middle_x, middle_y, piece_style(piece_text(piece)))
  elseif square.is_target then
    frame:print(middle_x, middle_y, styles.dot("•"))
  end
end

-- Returns a function that says what each square looks like: its piece, the
-- name of its color, and whether the piece picked up can go there.
local function square_describer(block)
  local game, cache = Match.game(block), block.cache
  local position, last_move = game.position, game.last_move
  local choices = Prompts.promotion_choices(block)
  local targets = cache.promoting and {} or Play.moves_from(game, cache.selected)
  local checked_king = game.check and Rules.find_king(position, position.white)

  local function color_of(square)
    if choices[square] then return "cursor" end
    if cache.cursor_visible and square == cache.cursor and square ~= cache.selected then return "cursor" end
    if targets[square] and position.board[square] ~= "." then return "capture" end
    if square == cache.selected then return "selected" end
    if square == checked_king then return "check" end

    local shade = (Rules.file_of(square) + Rules.rank_of(square)) % 2 == 1 and "light" or "dark"
    local was_last_move = last_move and (square == last_move.from or square == last_move.to)
    return was_last_move and "last_move_" .. shade or shade
  end

  return function(square)
    local choice = choices[square]
    return {
      piece = choice and Rules.colored(choice, position.white) or position.board[square],
      color = color_of(square),
      is_target = targets[square] ~= nil,
    }
  end
end

local function draw_board(block, frame, layout)
  local flip = block.state.flip
  local describe = square_describer(block)

  for row = 1, 8 do
    local rank = flip and row or 9 - row
    local y = layout.y + (row - 1) * layout.square_height
    frame:print(2, y + middle(layout.square_height), DIM(tostring(rank)))
    for column = 1, 8 do
      local file = flip and 9 - column or column
      local x = layout.x + (column - 1) * layout.square_width
      draw_square(frame, layout, x, y, describe(Rules.square_at(file, rank)))
    end
  end

  for column = 1, 8 do
    local file = flip and 9 - column or column
    local x = layout.x + (column - 1) * layout.square_width + middle(layout.square_width)
    frame:print(x, layout.bottom, DIM(("abcdefgh"):sub(file, file)))
  end
end

-- The panel ---------------------------------------------------------------

local CAPTURE_ORDER = { q = 1, r = 2, b = 3, n = 4, p = 5 }

-- The pieces a side has captured, best first.
local function captured_pieces(game, by_white)
  local pieces = {}
  for _, piece in ipairs(game.taken) do
    if Rules.is_white(piece) ~= by_white then pieces[#pieces + 1] = piece end
  end
  table.sort(pieces, function(a, b) return CAPTURE_ORDER[a:lower()] < CAPTURE_ORDER[b:lower()] end)
  for i, piece in ipairs(pieces) do pieces[i] = piece_text(piece) end
  return table.concat(pieces)
end

local function draw_player(block, frame, x, y, white)
  local game = Match.game(block)
  local has_turn = not Match.result(block) and game.position.white == white
  local name = Match.player_name(block, white)
  frame:print(x, y,
    has_turn and GOOD("● ") or "  ",
    BOLD(Match.side_title(white)),
    DIM(name and "  " .. rex.text.truncate(name, PANEL_WIDTH - 10) or ""))
  frame:print(x + 2, y + 1, captured_pieces(game, white))
end

-- The latest moves that fit in a number of rows, numbered, white's then black's.
local function draw_moves(frame, x, y, rows, sans)
  local last = math.ceil(#sans / 2)
  local first = math.max(1, last - rows + 1)
  for number = first, last do
    local white_move, black_move = sans[2 * number - 1], sans[2 * number]
    frame:print(x, y + number - first,
      DIM(("%3d. "):format(number)),
      ("%-8s"):format(white_move),
      black_move or "")
  end
end

local function draw_panel(block, frame, layout)
  local x = layout.right + 3
  local white_on_top = block.state.flip == true
  local lower_player_y = layout.bottom - 2
  draw_player(block, frame, x, layout.y, white_on_top)
  draw_player(block, frame, x, lower_player_y, not white_on_top)

  -- The moves go between the players, with a blank row on each side.
  local rows = lower_player_y - layout.y - 4
  if rows >= 1 then draw_moves(frame, x + 2, layout.y + 3, rows, Match.game(block).sans) end
end

-- Under the board ---------------------------------------------------------

local WINNERS = { ["1-0"] = "White wins", ["0-1"] = "Black wins", ["1/2-1/2"] = "Draw" }
local HELP = "type e4, click, or arrows+enter · m computer · s seat · v flip · u undo · = draw · x resign · p new · y copy"

local function draw_status(block, frame, y)
  local result, reason = Match.result(block)
  if result then
    frame:print(2, y, GOOD(WINNERS[result] .. (reason and " by " .. reason or "") .. "."))
    return
  end
  local game = Match.game(block)
  frame:print(2, y,
    BOLD(Match.side_title(game.position.white) .. " to move"),
    game.check and WARNING("  Check!") or "",
    Play.is_computers_turn(block) and DIM("  The computer is thinking…") or "")
end

-- Draw some text, then buttons after it, on more rows if they need them. The
-- buttons are kept for input.lua to find clicks on. Returns where they end.
local function draw_buttons(block, frame, y, text, items)
  local buttons = {}
  frame:print(2, y, WARNING(text))
  local x = 2 + rex.text.width(text) + 2
  for _, item in ipairs(items) do
    local label = " " .. item.key .. " " .. item.text .. " "
    local width = rex.text.width(label)
    if x + width > frame.width and x > 2 and y < frame.height - 1 then
      x, y = 2, y + 1
    end
    local button_style = item.chosen and CHOSEN_BUTTON or BUTTON
    frame:print(x, y, button_style(label))
    buttons[#buttons + 1] = { y = y, first_x = x, last_x = x + width - 1, run = item.run }
    x = x + width + 1
  end
  block.cache.buttons = buttons
  return x, y
end

-- Draw whatever needs an answer, or what's being typed, or the last message.
-- Returns the last row it used.
local function draw_prompt(block, frame, y)
  local cache = block.cache
  local message = cache.message
  cache.buttons = nil

  if cache.menu_open then
    local _, last_y = draw_buttons(block, frame, y, "Play the computer:", Prompts.computer_menu(block))
    return last_y
  elseif cache.question then
    local x, last_y = draw_buttons(block, frame, y, cache.question.text, {
      { key = "y", text = "yes", run = function() Prompts.answer(block, true) end },
      { key = "n", text = "no", run = function() Prompts.answer(block, false) end },
    })
    frame:print(x, last_y, message and message.text or "")
    return last_y
  elseif cache.promoting then
    frame:print(2, y, WARNING("Click a piece, or press q n r b. Esc cancels."))
  elseif cache.typed and cache.typed ~= "" then
    frame:print(2, y, "Move: ", BOLD(cache.typed), "▏")
  elseif message then
    local message_style = message.good and GOOD or WARNING
    frame:print(2, y, message_style(message.text))
  end
  return y
end

function View.draw(block, frame)
  local layout = measure(frame)
  block.cache.layout = layout -- So input.lua can tell which square was clicked.
  if not layout then
    frame:print(1, 1, "Make this pane bigger to play.")
    return
  end

  draw_board(block, frame, layout)
  if layout.has_panel then draw_panel(block, frame, layout) end
  draw_status(block, frame, layout.bottom + 1)
  local last_y = draw_prompt(block, frame, layout.bottom + 2)
  if frame.height > last_y then frame:print(2, frame.height, DIM(HELP)) end
end

return View
