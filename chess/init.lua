-- rex-chess for Rex: a chess game in a pane that everyone in the session shares.
--
-- In init.lua:
--
--   require("chess").setup{}
--   rex.bind("ctrl+space>g", "chess_new")
--
-- setup options:
--   pieces  "art" (drawn to fill the squares, default), "symbols" (♞) or "letters" (N)
--   engine  the path of Stockfish, to play the computer. Without it, the places
--           in STOCKFISH_PATHS below are tried.

local Picker = require("chess.picker")

local Chess = {}

local FLAVOR = "org.rexchess.game"
-- Windows paths may have backslashes.
local THIS_FOLDER = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*[/\\])") or ""

-- Rex raises an error for a path that isn't absolute on the system it's running
-- on, so Windows gets a list of its own.
local ON_WINDOWS = THIS_FOLDER:sub(1, 1) ~= "/"

-- install.sh checks the same places before it downloads Stockfish.
local STOCKFISH_PATHS = ON_WINDOWS and {
  THIS_FOLDER .. "bin\\stockfish.exe",
} or {
  "/usr/games/stockfish",
  "/usr/bin/stockfish",
  "/usr/local/bin/stockfish",
  "/opt/homebrew/bin/stockfish",
  "/home/linuxbrew/.linuxbrew/bin/stockfish",
  THIS_FOLDER .. "bin/stockfish",
}

local function find_stockfish()
  for _, path in ipairs(STOCKFISH_PATHS) do
    if rex.fs.exists(path) then return path end
  end
end

-- Open a board beside the current pane, or in a tab of its own when asked to
-- with { placement = "tab" } or when there's no current pane.
function Chess.open(ctx, args)
  local layout = { block = { flavor = FLAVOR, label = "chess" } }
  local in_tab = (args and args.placement == "tab") or not ctx.block_id

  local result, err
  if in_tab then
    result, err = rex.session.new_window{ layout = layout, window_label = "Chess" }
  else
    result, err = rex.session.new_split{
      anchor_id = ctx.block_id,
      direction = "horizontal",
      side = "after",
      ratio = 0.5,
      layout = layout,
    }
  end
  if not result then error("chess: " .. tostring(err), 0) end
  return { block_id = result.block_ids and result.block_ids[1] }
end

function Chess.setup(options)
  options = options or {}
  if not rex.plugin then
    rex.log("warn", "chess: this needs Rex server 1.1.0-preview.2 or later")
    return Chess
  end

  rex.plugin{
    name = "chess",
    module = "chess.block",
    settings = {
      pieces = options.pieces or "art",
      engine = options.engine or find_stockfish(),
    },
  }
  rex.action{
    name = "chess_new",
    title = "Chess: New Board",
    category = "Games",
    keywords = "chess game play",
    description = "Open a chess board that everyone in this session can play on.",
    args = { placement = "string?" },
    run = Chess.open,
  }
  rex.action{
    name = "chess_new_game",
    title = "Chess: New Game…",
    category = "Games",
    keywords = "chess play computer stockfish load pgn",
    description = "Choose who to play, or load a saved game, on this board or a new one.",
    run = function(ctx) Picker.run(ctx, Chess.open, (options.engine or find_stockfish()) ~= nil) end,
  }
  return Chess
end

return Chess
