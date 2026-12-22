-- The rules of chess: legal moves, algebraic notation, and how games end.
-- Plain Lua 5.1 with no Rex in it, so it can be tested on its own.
--
-- Squares are numbered 1 to 64: a1 = 1, b1 = 2, ... h8 = 64.
-- Pieces are FEN letters ("K" is the white king, "k" the black one), and an
-- empty square is ".".
--
-- A position is a table that is never changed once made:
--   board       the piece on each square
--   white       whether it's white's turn
--   castling    the castling rights left, such as "KQkq" or ""
--   en_passant  the square a pawn just skipped over, or nil
--   halfmoves   moves since the last capture or pawn move
--   fullmoves   the move number, starting at 1
--
-- A move is { from = square, to = square }, plus one of these when it applies:
--   promotion   "Q", "R", "B" or "N"
--   castle      "K" or "Q", for the side of the board
--   en_passant  true

local Rules = {}

Rules.START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

local EMPTY = "."
local DRAW = "1/2-1/2"

-- Directions are { files, ranks }.
local KNIGHT_JUMPS = { { 1, 2 }, { 2, 1 }, { 2, -1 }, { 1, -2 }, { -1, -2 }, { -2, -1 }, { -2, 1 }, { -1, 2 } }
local DIAGONALS = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
local STRAIGHTS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local ALL_DIRECTIONS = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Squares and pieces ------------------------------------------------------

local function file_of(square) return (square - 1) % 8 + 1 end
local function rank_of(square) return math.floor((square - 1) / 8) + 1 end

-- The square at a file and rank, or nil when that's off the board.
local function square_at(file, rank)
  if file < 1 or file > 8 or rank < 1 or rank > 8 then return nil end
  return (rank - 1) * 8 + file
end

local function is_white(piece) return piece ~= EMPTY and piece == piece:upper() end
local function is_black(piece) return piece ~= EMPTY and piece == piece:lower() end

-- A piece letter in the case of the side it belongs to.
local function colored(letter, white) return white and letter:upper() or letter:lower() end

Rules.file_of, Rules.rank_of, Rules.square_at = file_of, rank_of, square_at
Rules.is_white, Rules.colored = is_white, colored

function Rules.square_name(square)
  return string.char(("a"):byte() + file_of(square) - 1) .. rank_of(square)
end

-- The square a name such as "e4" means, or nil.
function Rules.square_named(name)
  local file, rank = name:match("^([a-h])([1-8])$")
  return file and square_at(file:byte() - ("a"):byte() + 1, tonumber(rank))
end

-- FEN ---------------------------------------------------------------------

function Rules.parse_fen(fen)
  local rows, turn, castling, en_passant, halfmoves, fullmoves =
    fen:match("^(%S+) (%S+) (%S+) (%S+) ?(%d*) ?(%d*)$")
  assert(rows, "bad FEN")

  -- FEN lists the board from rank 8 down, with a number for a run of empty squares.
  local board, file, rank = {}, 1, 8
  for char in rows:gmatch(".") do
    if char == "/" then
      file, rank = 1, rank - 1
    elseif char:match("%d") then
      for _ = 1, tonumber(char) do
        board[square_at(file, rank)] = EMPTY
        file = file + 1
      end
    else
      board[square_at(file, rank)] = char
      file = file + 1
    end
  end

  return {
    board = board,
    white = turn == "w",
    castling = castling == "-" and "" or castling,
    en_passant = Rules.square_named(en_passant),
    halfmoves = tonumber(halfmoves) or 0,
    fullmoves = tonumber(fullmoves) or 1,
  }
end

function Rules.to_fen(position)
  local rows = {}
  for rank = 8, 1, -1 do
    local first = square_at(1, rank)
    local row = table.concat(position.board, "", first, first + 7)
    row = row:gsub("%.+", function(run) return tostring(#run) end)
    rows[#rows + 1] = row
  end
  return table.concat({
    table.concat(rows, "/"),
    position.white and "w" or "b",
    position.castling == "" and "-" or position.castling,
    position.en_passant and Rules.square_name(position.en_passant) or "-",
    tostring(position.halfmoves),
    tostring(position.fullmoves),
  }, " ")
end

-- Attacks -----------------------------------------------------------------

-- Whether one of `steps` from the square lands on `piece`.
local function step_hits(board, square, steps, piece)
  local file, rank = file_of(square), rank_of(square)
  for _, step in ipairs(steps) do
    local target = square_at(file + step[1], rank + step[2])
    if target and board[target] == piece then return true end
  end
  return false
end

-- Whether the first piece met in one of `directions` is `slider` or `queen`.
local function slide_hits(board, square, directions, slider, queen)
  local file, rank = file_of(square), rank_of(square)
  for _, direction in ipairs(directions) do
    local distance = 1
    local target = square_at(file + direction[1], rank + direction[2])
    while target and board[target] == EMPTY do
      distance = distance + 1
      target = square_at(file + direction[1] * distance, rank + direction[2] * distance)
    end
    if target and (board[target] == slider or board[target] == queen) then return true end
  end
  return false
end

-- Whether the side given attacks a square.
function Rules.is_attacked(position, square, by_white)
  local board = position.board
  local queen = colored("Q", by_white)
  -- Pawns capture forwards, so look for them one rank back.
  local back = by_white and -1 or 1
  return step_hits(board, square, { { -1, back }, { 1, back } }, colored("P", by_white))
    or step_hits(board, square, KNIGHT_JUMPS, colored("N", by_white))
    or step_hits(board, square, ALL_DIRECTIONS, colored("K", by_white))
    or slide_hits(board, square, DIAGONALS, colored("B", by_white), queen)
    or slide_hits(board, square, STRAIGHTS, colored("R", by_white), queen)
end

function Rules.find_king(position, white)
  local king = colored("K", white)
  for square = 1, 64 do
    if position.board[square] == king then return square end
  end
end

local function king_attacked(position, white)
  return Rules.is_attacked(position, Rules.find_king(position, white), not white)
end

-- Whether the side to move is in check.
function Rules.in_check(position) return king_attacked(position, position.white) end

-- Moves -------------------------------------------------------------------

-- Losing a king's or rook's home square, by moving from it or being captured
-- on it, loses the castling rights that need it. These are patterns for gsub.
local RIGHTS_LOST = {
  [Rules.square_named("a1")] = "Q",
  [Rules.square_named("e1")] = "[KQ]",
  [Rules.square_named("h1")] = "K",
  [Rules.square_named("a8")] = "q",
  [Rules.square_named("e8")] = "[kq]",
  [Rules.square_named("h8")] = "k",
}

-- The position after a move. This doesn't check that the move is legal.
function Rules.apply(position, move)
  local board = {}
  for square = 1, 64 do board[square] = position.board[square] end

  local piece = board[move.from]
  local is_pawn = piece:upper() == "P"
  local is_capture = board[move.to] ~= EMPTY or move.en_passant

  board[move.from] = EMPTY
  board[move.to] = move.promotion and colored(move.promotion, position.white) or piece
  if move.en_passant then
    -- The captured pawn is beside where this one started, not where it landed.
    board[move.to + (position.white and -8 or 8)] = EMPTY
  end
  if move.castle == "K" then
    board[move.to - 1], board[move.to + 1] = board[move.to + 1], EMPTY
  elseif move.castle == "Q" then
    board[move.to + 1], board[move.to - 2] = board[move.to - 2], EMPTY
  end

  local castling = position.castling
  for _, square in ipairs{ move.from, move.to } do
    if RIGHTS_LOST[square] then castling = castling:gsub(RIGHTS_LOST[square], "") end
  end

  local is_double_step = is_pawn and math.abs(move.to - move.from) == 16
  return {
    board = board,
    white = not position.white,
    castling = castling,
    en_passant = is_double_step and (move.from + move.to) / 2 or nil,
    halfmoves = (is_pawn or is_capture) and 0 or position.halfmoves + 1,
    fullmoves = position.white and position.fullmoves or position.fullmoves + 1,
  }
end

local function is_enemy(position, piece)
  if position.white then return is_black(piece) end
  return is_white(piece)
end

-- The functions below pass `add` each move a piece could make, ignoring
-- whether it would leave its own king in check.

local function pawn_moves(position, from, add)
  local board, file, rank = position.board, file_of(from), rank_of(from)
  local forward = position.white and 1 or -1
  local home_rank = position.white and 2 or 7
  local last_rank = position.white and 8 or 1

  local function add_or_promote(to)
    if rank_of(to) ~= last_rank then return add{ from = from, to = to } end
    for _, promotion in ipairs{ "Q", "R", "B", "N" } do
      add{ from = from, to = to, promotion = promotion }
    end
  end

  local one_ahead = square_at(file, rank + forward)
  if one_ahead and board[one_ahead] == EMPTY then
    add_or_promote(one_ahead)
    local two_ahead = rank == home_rank and square_at(file, rank + 2 * forward)
    if two_ahead and board[two_ahead] == EMPTY then add{ from = from, to = two_ahead } end
  end

  for _, sideways in ipairs{ -1, 1 } do
    local to = square_at(file + sideways, rank + forward)
    if to and is_enemy(position, board[to]) then
      add_or_promote(to)
    elseif to and to == position.en_passant then
      add{ from = from, to = to, en_passant = true }
    end
  end
end

local function step_moves(position, from, steps, add)
  local file, rank = file_of(from), rank_of(from)
  for _, step in ipairs(steps) do
    local to = square_at(file + step[1], rank + step[2])
    if to then
      local piece = position.board[to]
      if piece == EMPTY or is_enemy(position, piece) then add{ from = from, to = to } end
    end
  end
end

local function slide_moves(position, from, directions, add)
  local file, rank = file_of(from), rank_of(from)
  for _, direction in ipairs(directions) do
    for distance = 1, 7 do
      local to = square_at(file + direction[1] * distance, rank + direction[2] * distance)
      if not to then break end
      local piece = position.board[to]
      if piece == EMPTY or is_enemy(position, piece) then add{ from = from, to = to } end
      if piece ~= EMPTY then break end
    end
  end
end

local function castling_moves(position, king, add)
  if Rules.in_check(position) then return end
  local board = position.board

  local function may_castle(side) return position.castling:find(colored(side, position.white), 1, true) end
  -- The king can't pass over an attacked square. Landing on one is ruled out
  -- with every other move that leaves the king in check.
  local function is_safe(square) return not Rules.is_attacked(position, square, not position.white) end

  if may_castle("K") and board[king + 1] == EMPTY and board[king + 2] == EMPTY and is_safe(king + 1) then
    add{ from = king, to = king + 2, castle = "K" }
  end
  if may_castle("Q") and board[king - 1] == EMPTY and board[king - 2] == EMPTY and board[king - 3] == EMPTY
    and is_safe(king - 1) then
    add{ from = king, to = king - 2, castle = "Q" }
  end
end

local PIECE_MOVES = {
  P = pawn_moves,
  N = function(position, from, add) step_moves(position, from, KNIGHT_JUMPS, add) end,
  B = function(position, from, add) slide_moves(position, from, DIAGONALS, add) end,
  R = function(position, from, add) slide_moves(position, from, STRAIGHTS, add) end,
  Q = function(position, from, add) slide_moves(position, from, ALL_DIRECTIONS, add) end,
  K = function(position, from, add)
    step_moves(position, from, ALL_DIRECTIONS, add)
    castling_moves(position, from, add)
  end,
}

function Rules.legal_moves(position)
  local legal = {}
  local function add_if_legal(move)
    if not king_attacked(Rules.apply(position, move), position.white) then legal[#legal + 1] = move end
  end
  for square = 1, 64 do
    local piece = position.board[square]
    if piece ~= EMPTY and is_white(piece) == position.white then
      PIECE_MOVES[piece:upper()](position, square, add_if_legal)
    end
  end
  return legal
end

-- Notation ----------------------------------------------------------------

-- A move as chess programs write it, such as "e2e4" or "e7e8q".
function Rules.to_uci(move)
  local promotion = move.promotion and move.promotion:lower() or ""
  return Rules.square_name(move.from) .. Rules.square_name(move.to) .. promotion
end

-- What to add after a piece's letter when another of the same kind could go to
-- the same square: its file if that settles it, or its rank, or both.
local function disambiguation(position, move, legal)
  local ambiguous, shares_file, shares_rank = false, false, false
  for _, other in ipairs(legal) do
    local same_kind = position.board[other.from] == position.board[move.from]
    if other.to == move.to and other.from ~= move.from and same_kind then
      ambiguous = true
      shares_file = shares_file or file_of(other.from) == file_of(move.from)
      shares_rank = shares_rank or rank_of(other.from) == rank_of(move.from)
    end
  end

  local from = Rules.square_name(move.from)
  if not ambiguous then return "" end
  if not shares_file then return from:sub(1, 1) end
  if not shares_rank then return from:sub(2) end
  return from
end

-- A move as people write it, such as "Nf3" or "exd8=Q+". `legal` is the
-- position's legal moves, if they're already known.
function Rules.to_san(position, move, legal)
  legal = legal or Rules.legal_moves(position)
  local kind = position.board[move.from]:upper()
  local is_capture = position.board[move.to] ~= EMPTY or move.en_passant
  local takes = is_capture and "x" or ""
  local to = Rules.square_name(move.to)

  local san
  if move.castle then
    san = move.castle == "K" and "O-O" or "O-O-O"
  elseif kind == "P" then
    local from_file = is_capture and Rules.square_name(move.from):sub(1, 1) or ""
    local promotion = move.promotion and "=" .. move.promotion or ""
    san = from_file .. takes .. to .. promotion
  else
    san = kind .. disambiguation(position, move, legal) .. takes .. to
  end

  local after = Rules.apply(position, move)
  if Rules.in_check(after) then
    local is_mate = #Rules.legal_moves(after) == 0
    san = san .. (is_mate and "#" or "+")
  end
  return san
end

-- Find the legal move that text means: "e4", "Nf3", "nf3", "exd5", "O-O",
-- "0-0", "e8=Q", "e2e4" or "e7e8q". Returns nil and either "ambiguous" or
-- "illegal" when there isn't one.
function Rules.find_move(position, text, legal)
  legal = legal or Rules.legal_moves(position)

  -- A capital B is a bishop, not the b-file: "B1c3" isn't "b1c3".
  if text:match("^[a-h]") then
    for _, move in ipairs(legal) do
      if Rules.to_uci(move) == text:lower() then return move end
    end
  end

  local wanted = text:gsub("[%s+#x=!?]", ""):gsub("0", "O")
  local loose_match, loose_count = nil, 0
  for _, move in ipairs(legal) do
    local san = Rules.to_san(position, move, legal):gsub("[+#x=]", "")
    if san == wanted then return move end
    if san:lower() == wanted:lower() then
      loose_match, loose_count = move, loose_count + 1
    end
  end
  if loose_count == 1 then return loose_match end
  return nil, loose_count > 1 and "ambiguous" or "illegal"
end

-- Games -------------------------------------------------------------------

-- What makes two positions the same for the threefold rule. The en passant
-- square counts only when the capture can really be played.
local function repetition_key(position, legal)
  local en_passant = "-"
  for _, move in ipairs(legal) do
    if move.en_passant then en_passant = Rules.square_name(move.to) end
  end
  return table.concat(position.board) .. (position.white and "w" or "b") .. position.castling .. en_passant
end

-- Whether neither side has the pieces to ever give checkmate: at most one
-- knight or bishop, or only bishops that all stand on the same color.
local function is_dead_position(position)
  local minor_pieces, bishop_colors = 0, {}
  for square = 1, 64 do
    local kind = position.board[square]:upper()
    if kind == "P" or kind == "R" or kind == "Q" then return false end
    if kind == "N" or kind == "B" then minor_pieces = minor_pieces + 1 end
    if kind == "B" then bishop_colors[#bishop_colors + 1] = (file_of(square) + rank_of(square)) % 2 end
  end

  if minor_pieces <= 1 then return true end
  if #bishop_colors ~= minor_pieces then return false end
  for _, color in ipairs(bishop_colors) do
    if color ~= bishop_colors[1] then return false end
  end
  return true
end

-- The result of a game and the reason for it, or nil while it goes on.
local function outcome(game)
  local position = game.position
  if #game.legal == 0 then
    if not game.check then return DRAW, "stalemate" end
    return position.white and "0-1" or "1-0", "checkmate"
  end
  if is_dead_position(position) then return DRAW, "not enough material" end
  if game.times_seen[repetition_key(position, game.legal)] >= 3 then return DRAW, "threefold repetition" end
  if position.halfmoves >= 100 then return DRAW, "the fifty-move rule" end
end

-- Start a game, from a position or the usual one. A game has:
--   position        the position now
--   legal           its legal moves
--   check           whether the side to move is in check
--   last_move       the move that led here, or nil
--   sans            every move so far, as in "Nf3"
--   taken           the pieces captured so far
--   times_seen      how often each position has come up
--   result, reason  such as "1-0" and "checkmate", once it's over
function Rules.new_game(position)
  position = position or Rules.parse_fen(Rules.START)
  local legal = Rules.legal_moves(position)
  return {
    position = position,
    legal = legal,
    check = Rules.in_check(position),
    sans = {},
    taken = {},
    times_seen = { [repetition_key(position, legal)] = 1 },
  }
end

-- Play one of the game's legal moves.
function Rules.play(game, move)
  local before = game.position
  game.sans[#game.sans + 1] = Rules.to_san(before, move, game.legal)
  local taken = move.en_passant and colored("P", not before.white) or before.board[move.to]
  if taken ~= EMPTY then game.taken[#game.taken + 1] = taken end

  game.position = Rules.apply(before, move)
  game.last_move = move
  game.legal = Rules.legal_moves(game.position)
  game.check = Rules.in_check(game.position)

  local key = repetition_key(game.position, game.legal)
  game.times_seen[key] = (game.times_seen[key] or 0) + 1
  game.result, game.reason = outcome(game)
  return game
end

-- The game that a list of UCI moves makes.
function Rules.replay(moves)
  local game = Rules.new_game()
  for _, uci in ipairs(moves) do
    local move = Rules.find_move(game.position, uci, game.legal)
    if not move then error("the saved game has an illegal move: " .. tostring(uci), 0) end
    Rules.play(game, move)
  end
  return game
end

local PGN_RESULTS = { ["1-0"] = "1-0", ["0-1"] = "0-1", ["1/2-1/2"] = DRAW, ["*"] = "*" }

-- Read a game from PGN, or from just its moves. Returns the game, its moves in
-- UCI, and the result written at the end ("*" or nil if there's none). When it
-- can't be read, returns nil and why not.
function Rules.read_pgn(text)
  if text:match('%[%s*FEN%s+"') then return nil, "Only games from the usual starting position can be loaded." end

  -- Take out the tags, comments and side lines, leaving the moves.
  text = text:gsub('%[%s*%w+%s+"[^\n]*"%s*%]', " ")
    :gsub("%b{}", " ")
    :gsub(";[^\n]*", " ")
    :gsub("%b()", " ")

  local game, moves, result = Rules.new_game(), {}, nil
  for word in text:gmatch("%S+") do
    if PGN_RESULTS[word] then
      result = PGN_RESULTS[word]
      break
    end
    word = word:gsub("^%d+%.+", "")
    -- What's left may be a move number, dots, or a remark such as "$1" or "!?".
    local is_move = word ~= "" and word ~= "e.p." and not word:match("^%d+$") and not word:match("^[%.!?]+$")
      and not word:match("^%$%d+$")
    if is_move then
      local move, problem = Rules.find_move(game.position, word, game.legal)
      if not move then
        local number = math.floor(#moves / 2) + 1 .. (game.position.white and ". " or "... ")
        return nil, number .. word .. (problem == "ambiguous" and " could be more than one move." or " isn't a legal move.")
      end
      moves[#moves + 1] = Rules.to_uci(move)
      Rules.play(game, move)
    end
  end
  if #moves == 0 then return nil, "There are no moves in that." end
  return game, moves, result
end

return Rules
