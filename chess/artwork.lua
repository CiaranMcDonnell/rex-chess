-- Turns the piece drawings in pieces.lua into text that Rex can print.

local DRAWINGS = require("chess.pieces")
local style = rex.tui.style

local Artwork = {}

-- One character in UTF-8: its first byte, then any that continue it.
local UTF8_CHARACTER = "[^\128-\191][\128-\191]*"
-- The drawings have a hex digit for each value, so this is fully white or opaque.
local MAX_LEVEL = 15

local function parse_color(hex)
  local red, green, blue = hex:match("#(%x%x)(%x%x)(%x%x)")
  return { tonumber(red, 16), tonumber(green, 16), tonumber(blue, 16) }
end

-- Lay a gray over a color. The gray is premultiplied by its opacity.
local function blend(gray, opacity, under)
  local hex = "#"
  for _, channel in ipairs(under) do
    local value = gray / MAX_LEVEL * 255 + (1 - opacity / MAX_LEVEL) * channel
    hex = hex .. string.format("%02x", math.max(0, math.min(255, math.floor(value + 0.5))))
  end
  return hex
end

-- The style for four hex digits of a drawing: the gray and opacity of the
-- foreground, then of the background.
local function cell_style(digits, under)
  local levels = {}
  for digit in digits:gmatch("%x") do levels[#levels + 1] = tonumber(digit, 16) end
  return style{ fg = blend(levels[1], levels[2], under), bg = blend(levels[3], levels[4], under) }
end

-- Neighbors with the same colors are joined, so there's less to print.
local function row_spans(characters, colors, under)
  local spans, run, run_digits, index = {}, "", nil, 0
  for character in characters:gmatch(UTF8_CHARACTER) do
    local digits = colors:sub(index * 4 + 1, index * 4 + 4)
    if run_digits and digits ~= run_digits then
      spans[#spans + 1] = cell_style(run_digits, under)(run)
      run = ""
    end
    run, run_digits = run .. character, digits
    index = index + 1
  end
  spans[#spans + 1] = cell_style(run_digits, under)(run)
  return spans
end

local cache = {}

-- The drawing of a piece, or "dot", on a background such as "#8fa5b2": a list
-- of spans for each row. Nil when there's none for squares of this size.
function Artwork.rows(name, width, height, background)
  local size = width .. "x" .. height
  if not DRAWINGS[size] then return nil end

  local key = size .. name .. background
  if not cache[key] then
    local under, rows = parse_color(background), {}
    for y, line in ipairs(DRAWINGS[size][name]) do
      rows[y] = row_spans(line[1], line[2], under)
    end
    cache[key] = rows
  end
  return cache[key]
end

return Artwork
