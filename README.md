# rex-chess

Chess in a [Rex](https://www.superlogical.com/rex) pane. Play a friend who's in the same
session, or play the computer.

I made this to try out the new non-terminal blocks from
[Superlogical](https://www.superlogical.com). It looks like a terminal app, but there's no
terminal, shell or program running in the pane. Rex asks a bit of Lua code to draw the board, and
tells it when you click or press a key.

Blocks are still experimental, so a Rex update could break this.

## What you need

- Rex server 1.1.0-preview.2 or newer
- A Rex app that can show these blocks. It works for me in Rex for Windows, and the Mac app
  supports them from 1.0.2-preview.1.

The installers below get Stockfish for you, so you can play the computer.

## Install

Do this on the machine your Rex server runs on.

**Mac and Linux, with [Homebrew](https://brew.sh)**

```sh
brew tap CiaranMcDonnell/rex-chess https://github.com/CiaranMcDonnell/rex-chess
brew install CiaranMcDonnell/rex-chess/rex-chess
rex-chess
```

**Mac and Linux, without Homebrew**

```sh
curl -fsSL https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.sh | sh
```

**Windows, in PowerShell**

```powershell
irm https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.ps1 | iex
```

Then press `ctrl+space` then `g` in Rex to open a board.

Each of these puts the plugin in Rex's config folder, adds these lines to your `init.lua`, and
reloads Rex. Change the key there if you like.

```lua
require("chess").setup{}
rex.bind("ctrl+space>g", "chess_new")
```

To upgrade, run the same `curl` or `irm` line again, or `brew upgrade rex-chess` and then
`rex config reload`.

To remove it, run the one that matches how you installed it:

```sh
# Homebrew
rex-chess --uninstall && brew uninstall rex-chess

# curl
curl -fsSL https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.sh | sh -s -- --uninstall
```

```powershell
# Windows
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.ps1))) -Uninstall
```

You can also run `install.sh` or `install.ps1` from a copy of this repository. On Mac and Linux, your
edits to that copy then show up in Rex.

## How to play

Click or drag the pieces, or type a move like `e4` or `Nf3` and press enter.

| Key | |
| --- | --- |
| `m` | play the computer |
| `s` | take a seat, so only you can move that color |
| `u` | take back a move |
| `v` | flip the board |
| `=` | offer a draw |
| `x` | resign |
| `p` | new game |
| `y` | copy the game |

You can also run **Chess: New Game…** from Rex's command palette. It lets you pick who to play and
which side you want, or paste a saved game (PGN) to load it. To put it on a key, add a line like
`rex.bind("ctrl+space>n", "chess_new_game")` to your `init.lua`.

If nobody takes a seat, anyone can move either side. Seats stop mix-ups, not cheating.

If the pieces show up as boxes, use `setup{ pieces = "symbols" }`. For sharper pieces, zoom the
text out or make the pane bigger.

## What it uses from the new blocks

- **Its own block type**, added from the Rex config
- **Drawing**, for the board, pieces and buttons
- **Mouse and keyboard events**
- **Saved state**, so a game survives a server restart
- **Rex's own pickers**, for the New Game list
- **Its own commands**, so scripts and AI agents can play too:

```sh
rex block call -b chess move '{"move":"e4"}'
rex block call -b chess state
rex block call -b chess legal_moves '{"from":"g1"}'
rex block call -b chess new '{"computer":"easy","side":"black"}'
rex block call -b chess load '{"pgn":"1. e4 e5 2. Nf3"}'
rex block call -b chess resign '{"side":"white"}'
rex block call -b chess undo
```

When two players have the seats, `new`, `load` and `undo` are refused, so a script can't end their
game.

These blocks can't show images from Lua yet, so the pieces are built out of tiny block characters.

## What's in here

- `chess/` is the plugin, written in Lua. `block.lua` lists what each file does.
- `art/` has the piece drawings, and a small Rust tool that turns them into characters
- `install.sh`, `install.ps1` and `Formula/` are the installers
- `test/` checks the chess rules and reading PGN. Run it with `lua test/rules.lua`.

## Thanks to

Colin M.L. Burnett, who drew the chess pieces in `art/svg`. They came from
[Lichess](https://github.com/lichess-org/lila), which lists them as GPLv2 or later.
