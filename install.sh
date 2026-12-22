#!/bin/sh
# Installs rex-chess on Mac or Linux, for the account that runs it. Run it on the
# machine your Rex server runs on:
#
#   curl -fsSL https://raw.githubusercontent.com/CiaranMcDonnell/rex-chess/main/install.sh | sh
#
# From a copy of the repository, ./install.sh links that copy instead of
# downloading one. Run it again to upgrade, or with --uninstall to remove it.
#
# It puts the plugin in Rex's config folder, adds two lines to init.lua, and
# downloads Stockfish if it isn't installed.

set -eu

PLUGIN_URL=${REX_CHESS_URL:-https://github.com/CiaranMcDonnell/rex-chess/archive/refs/heads/main.tar.gz}
STOCKFISH_URL=https://github.com/official-stockfish/Stockfish/releases/download/sf_19

CONFIG_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/rex
CONFIG_FILE=$CONFIG_DIR/init.lua
PLUGIN=$CONFIG_DIR/chess

MARKER='-- rex-chess'
SETUP_LINE='require("chess").setup{}'
BIND_LINE='rex.bind("ctrl+space>g", "chess_new")'

say() { printf '%s\n' "$*"; }
fail() { printf 'rex-chess: %s\n' "$*" >&2; exit 1; }

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1
}

# Remove an earlier install, but never a folder that isn't this plugin.
remove_plugin() {
  if [ -L "$PLUGIN" ]; then
    rm "$PLUGIN"
  elif [ -e "$PLUGIN" ]; then
    grep -q 'org.rexchess.game' "$PLUGIN/block.lua" 2>/dev/null ||
      fail "$PLUGIN exists and isn't rex-chess, so it was left alone."
    rm -r "$PLUGIN"
  fi
}

# The folder this script is in, if the plugin is there too. There's none when
# the script is piped into sh.
local_copy() {
  [ "$(basename "$0")" = install.sh ] || return 0
  folder=$(cd "$(dirname "$0")" && pwd)
  if [ -f "$folder/chess/block.lua" ]; then say "$folder"; fi
}

install_plugin() {
  mkdir -p "$CONFIG_DIR"
  source=$(local_copy)
  if [ -n "$source" ]; then
    remove_plugin
    ln -s "$source/chess" "$PLUGIN"
    say "Linked $PLUGIN to $source/chess"
    return
  fi

  say "Downloading rex-chess..."
  curl -fsSL "$PLUGIN_URL" -o "$TEMP/plugin.tar.gz"
  mkdir "$TEMP/plugin"
  tar -xzf "$TEMP/plugin.tar.gz" -C "$TEMP/plugin" --strip-components 1
  [ -f "$TEMP/plugin/chess/block.lua" ] || fail "the download has no plugin in it."
  # Keep a Stockfish from last time, rather than download it again.
  if [ ! -L "$PLUGIN" ] && [ -d "$PLUGIN/bin" ]; then cp -R "$PLUGIN/bin" "$TEMP/plugin/chess/bin"; fi
  remove_plugin
  mv "$TEMP/plugin/chess" "$PLUGIN"
  say "Installed $PLUGIN"
}

# These are the places chess/init.lua looks.
has_stockfish() {
  for path in /usr/games /usr/bin /usr/local/bin /opt/homebrew/bin /home/linuxbrew/.linuxbrew/bin "$PLUGIN/bin"; do
    if [ -x "$path/stockfish" ]; then return 0; fi
  done
  return 1
}

install_stockfish() {
  if has_stockfish; then return; fi

  case "$(uname -s) $(uname -m)" in
    Darwin*)
      build=macos-universal
      checksum=a1f0e3bcc5a6927a11fe6fc8e54a779754645f3c2bae2cf13420fd1957adaa77 ;;
    'Linux x86_64')
      build=linux-x86-64-universal
      checksum=9defc0d4e55d49c65a6d042f3e571a39fcea499ade6dbe741b53b8c65e03611f ;;
    'Linux aarch64' | 'Linux arm64')
      build=linux-arm64-universal
      checksum=fe26cfd1d9db4c8af3d21e24d9ff34cacb31c1f940085a7583da11796f2bac01 ;;
    *)
      say "There's no Stockfish download for this machine. Install it yourself to play the computer."
      return ;;
  esac

  say "Downloading Stockfish (80 MB)..."
  curl -fSL --progress-bar "$STOCKFISH_URL/stockfish-$build.tar.gz" -o "$TEMP/stockfish.tar.gz"
  [ "$(sha256 "$TEMP/stockfish.tar.gz")" = "$checksum" ] || fail "the Stockfish download is damaged. Try again."
  tar -xzf "$TEMP/stockfish.tar.gz" -C "$TEMP"

  if ! echo quit | "$TEMP/stockfish/stockfish-$build" >/dev/null 2>&1; then
    say "The Stockfish download doesn't run on this machine. Install it yourself to play the computer."
    return
  fi
  mkdir -p "$PLUGIN/bin"
  mv "$TEMP/stockfish/stockfish-$build" "$PLUGIN/bin/stockfish"
  # Its license asks for a copy to come with it.
  mv "$TEMP/stockfish/Copying.txt" "$PLUGIN/bin/stockfish-license.txt"
}

add_to_config() {
  if grep -Eq "^[^-]*require *\(? *[\"']chess[\"']" "$CONFIG_FILE" 2>/dev/null; then return; fi
  # The blank line also ends a last line that has no line break.
  printf '\n%s\n%s\n%s\n' "$MARKER" "$SETUP_LINE" "$BIND_LINE" >>"$CONFIG_FILE"
  say "Added rex-chess to $CONFIG_FILE"
}

remove_from_config() {
  [ -f "$CONFIG_FILE" ] || return 0
  # A blank line is held back until the next line shows whether it's the one
  # that add_to_config put before the marker.
  LC_ALL=C awk -v marker="$MARKER" -v setup="$SETUP_LINE" -v bind="$BIND_LINE" '
    $0 == marker { blank = 0; next }
    blank { print ""; blank = 0 }
    $0 == "" { blank = 1; next }
    $0 != setup && $0 != bind { print }
    END { if (blank) print "" }
  ' "$CONFIG_FILE" >"$TEMP/init.lua"
  # Write into the file, in case it's a link to somewhere else.
  cat "$TEMP/init.lua" >"$CONFIG_FILE"
}

# Fails, having said why, when Rex is left without the change.
reload_rex() {
  if ! command -v rex >/dev/null; then
    say "Rex isn't on this machine's PATH. Once it is, run: rex config reload"
    return 1
  elif ! rex config reload; then
    say "Rex didn't reload. Fix any problem above, then run: rex config reload"
    return 1
  fi
}

# An older Rex server reloads without an error, but leaves chess out.
check_chess_loaded() {
  if rex actions | grep -q '^chess_new '; then return; fi
  version=$(rex server status | sed -n 's/^version: //p')
  say "Installed, but your Rex server didn't load chess. It needs version 1.1.0-preview.2 or later,"
  say "and the one running is ${version:-unknown}. Update Rex and restart its server, then run: rex config reload"
  return 1
}

[ -z "${REX_CONFIG:-}" ] || say "REX_CONFIG is set, so Rex may not read $CONFIG_FILE."
TEMP=$(mktemp -d)
trap 'rm -rf "$TEMP"' EXIT

case "${1:-}" in
  '')
    install_plugin
    install_stockfish
    add_to_config
    if reload_rex && check_chess_loaded; then
      say "Done. Press ctrl+space then g in Rex to open a board."
    fi ;;
  --uninstall)
    remove_from_config
    remove_plugin
    reload_rex || true
    say "Removed rex-chess." ;;
  *)
    fail "unknown option $1. The only one is --uninstall." ;;
esac
