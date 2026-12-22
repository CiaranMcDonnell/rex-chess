-- Checks the chess rules. Run from the repository:
--   lua test/rules.lua   (or: rex do test/rules.lua)
package.path = (CHESS_ROOT or ".") .. "/?.lua;" .. package.path
local Rules = require("chess.rules")

local checks = 0
local function expect_equal(got, want, what)
  checks = checks + 1
  if got ~= want then error(what .. ": got " .. tostring(got) .. ", want " .. tostring(want), 0) end
end

-- Play moves separated by spaces, from the usual start or a position given.
local function play(moves, fen)
  local game = Rules.new_game(fen and Rules.parse_fen(fen))
  for text in moves:gmatch("%S+") do
    Rules.play(game, assert(Rules.find_move(game.position, text, game.legal), text))
  end
  return game
end

-- Move generation: count every line of play to a depth, and compare with the
-- published counts at https://www.chessprogramming.org/Perft_Results
local function count_lines(position, depth)
  local legal = Rules.legal_moves(position)
  if depth == 1 then return #legal end
  local total = 0
  for _, move in ipairs(legal) do
    total = total + count_lines(Rules.apply(position, move), depth - 1)
  end
  return total
end

local PERFT = {
  { fen = Rules.START, depth = 3, lines = 8902 },
  { fen = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", depth = 2, lines = 2039 },
  { fen = "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", depth = 4, lines = 43238 },
  { fen = "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", depth = 3, lines = 9467 },
  { fen = "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", depth = 2, lines = 1486 },
}
for _, case in ipairs(PERFT) do
  local position = Rules.parse_fen(case.fen)
  expect_equal(Rules.to_fen(position), case.fen, "FEN")
  expect_equal(count_lines(position, case.depth), case.lines, "perft " .. case.fen)
end

-- How games end
local mate = play("f3 e5 g4 Qh4")
expect_equal(mate.result, "0-1", "fool's mate result")
expect_equal(mate.reason, "checkmate", "fool's mate reason")
expect_equal(mate.sans[4], "Qh4#", "fool's mate notation")

local shuffle = "Nf3 Nf6 Ng1 Ng8 Nf3 Nf6 Ng1"
expect_equal(play(shuffle).result, nil, "before threefold")
expect_equal(play(shuffle .. " Ng8").reason, "threefold repetition", "threefold")

local stalemate = play("e3 a5 Qh5 Ra6 Qxa5 h5 h4 Rah6 Qxc7 f6 Qxd7 Kf7 Qxb7 Qd3 Qxb8 Qh7 Qxc8 Kg6 Qe6")
expect_equal(stalemate.reason, "stalemate", "stalemate")

local bishop_takes_last_pawn = play("d5e4", "8/8/8/3k4/4P3/8/8/3K1b2 b - - 0 1")
expect_equal(bishop_takes_last_pawn.reason, "not enough material", "bare kings and a bishop")

-- Special moves
expect_equal(play("e2e4 e5 nf3 Nc6 Bb5 a6 0-0").sans[7], "O-O", "castling")
expect_equal(play("e4 a6 e5 d5 exd6").taken[1], "p", "en passant")

-- Notation
local function find(fen, text) return Rules.find_move(Rules.parse_fen(fen), text) end
local function san(fen, text) return Rules.to_san(Rules.parse_fen(fen), find(fen, text)) end

expect_equal(san("4k3/8/8/8/8/8/4K3/R6R w - - 0 1", "a1d1"), "Rad1", "disambiguation")
expect_equal(san("3k4/P7/8/8/8/8/8/3K4 w - - 0 1", "a7a8n"), "a8=N", "underpromotion")
expect_equal(select(2, find(Rules.START, "e5")), "illegal", "illegal move")

local BISHOP_OR_B_FILE = "4k3/8/8/B7/8/8/8/BN2K3 w - - 0 1"
expect_equal(Rules.to_uci(find(BISHOP_OR_B_FILE, "B1c3")), "a1c3", "bishop named by rank")
expect_equal(Rules.to_uci(find(BISHOP_OR_B_FILE, "b1c3")), "b1c3", "squares")

-- Reading games
local game, moves, result = Rules.read_pgn([=[
[White "Ann (the \"Rook\") {A}"]
[Result "1-0"]

1. e4 {best; by test} e5 2.Nf3 $1 (2. f4 exf4 (2... d5)) 2... Nc6 ; a comment
3. Bb5 !? a6 4. 0-0 1-0
]=])
expect_equal(table.concat(game.sans, " "), "e4 e5 Nf3 Nc6 Bb5 a6 O-O", "PGN moves")
expect_equal(moves[7], "e1g1", "PGN moves in UCI")
expect_equal(result, "1-0", "PGN result")
expect_equal(#Rules.read_pgn('[White "A"] [Black "B"] 1. e4 e5 *').sans, 2, "PGN on one line")
expect_equal(select(2, Rules.read_pgn("1. e4 e5 2. Ke3")), "2. Ke3 isn't a legal move.", "PGN with an illegal move")
expect_equal(Rules.read_pgn("hello"), nil, "not a PGN")
expect_equal(Rules.read_pgn(""), nil, "an empty PGN")
expect_equal(Rules.read_pgn('[FEN "8/8/8/8/8/8/8/K1k5 w - - 0 1"] 1. Ka2'), nil, "PGN from another position")

print("ok, " .. checks .. " checks")
