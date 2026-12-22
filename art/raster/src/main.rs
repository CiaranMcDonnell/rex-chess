//! Turn the vector pieces in art/svg into terminal artwork, chess/pieces.lua. Shades
//! blur at small sizes, so squares up to 10 cells wide use the pixels drawn in
//! art/small.txt, and the next two sizes are cut from the drawings in one solid color.
//!
//! Usage, from the repository:
//!   cargo run --release --manifest-path art/raster/Cargo.toml -- UnicodeData.txt
//! with https://www.unicode.org/Public/16.0.0/ucd/UnicodeData.txt
//!
//! A character cell shows 2 by 4 pixels (an octant) in two colors. For each cell
//! this tries every pattern and keeps the one that, with the best two colors for
//! it, is closest to the drawing. Colors are stored as a gray and an opacity, so
//! the board can blend them with whatever color the square is.

use std::collections::HashMap;
use std::fmt::Write;
use std::{array, env, fs, mem};

use resvg::{tiny_skia, usvg};

/// Square sizes in cells. The board picks the largest that fits its pane.
const SIZES: [(usize, usize); 10] =
    [(4, 2), (6, 3), (8, 4), (9, 5), (10, 5), (12, 6), (14, 7), (16, 8), (18, 9), (20, 10)];
/// The widest square whose pieces are one solid color.
const MAX_SOLID_WIDTH: usize = 14;

/// The drawings, by file name, and the dot that marks a legal move.
const NAMES: [&str; 13] =
    ["wK", "wQ", "wR", "wB", "wN", "wP", "bK", "bQ", "bR", "bB", "bN", "bP", "dot"];
const DOT_SVG: &str = r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 45 45"><circle cx="22.5" cy="22.5" r="5.5" fill="#10202a" fill-opacity="0.6"/></svg>"##;

/// The part of the 45-unit drawing to keep: its margins would waste pixels.
const CROP_START: f32 = 3.0;
const CROP_SIZE: f32 = 39.0;
/// Drawings are rendered this many times larger, then averaged down.
const OVERSAMPLE: usize = 8;

/// Pixels in a character cell.
const CELL_WIDTH: usize = 2;
const CELL_HEIGHT: usize = 4;
const CELL_PIXELS: usize = CELL_WIDTH * CELL_HEIGHT;

/// Typical light and dark squares, to judge how close a pattern looks.
const SQUARE_GRAYS: [f32; 2] = [0.63, 0.48];
/// Fainter pixels than this would show as a haze around the piece.
const MIN_OPACITY: f32 = 0.1;

const HEADER: &str = "\
-- Made by art/raster from the drawings in art/svg. Don't edit.
--
-- Artwork by square size, then piece (FEN letter, or \"dot\"). Each row is its characters
-- and, for each one, four hex digits: gray and opacity of its foreground, then of its
-- background. The grays are premultiplied.

return {
";

#[derive(Clone, Copy, Default)]
struct Shade {
    /// Premultiplied by the opacity.
    gray: f32,
    opacity: f32,
}

impl Shade {
    const CLEAR: Shade = Shade { gray: 0.0, opacity: 0.0 };

    /// How it looks on a square of the gray given.
    fn over(self, square: f32) -> f32 {
        self.gray + (1.0 - self.opacity) * square
    }

    fn without_haze(self) -> Shade {
        if self.opacity < MIN_OPACITY { Shade::CLEAR } else { self }
    }
}

/// Which pixels of a cell are in the foreground. Bit 0 is the top left pixel, bit 1
/// the top right, and so on down.
type Pattern = u8;

fn is_foreground(pattern: Pattern, pixel: usize) -> bool {
    pattern >> pixel & 1 == 1
}

/// A pattern from the way Unicode names it: its pixels, numbered from 1.
fn parse_pattern(digits: &str) -> Pattern {
    digits.bytes().fold(0, |pattern, digit| pattern | 1 << (digit - b'1'))
}

/// The character for each pattern that has one.
fn load_characters(unicode_data: &str) -> HashMap<Pattern, char> {
    // Patterns that older block characters already had.
    let mut characters: HashMap<Pattern, char> = [
        ("", ' '),
        ("1234", '▀'),
        ("5678", '▄'),
        ("1357", '▌'),
        ("2468", '▐'),
        ("57", '▖'),
        ("68", '▗'),
        ("13", '▘'),
        ("24", '▝'),
        ("135678", '▙'),
        ("1368", '▚'),
        ("123457", '▛'),
        ("123468", '▜'),
        ("2457", '▞'),
        ("245678", '▟'),
        ("78", '▂'),
        ("345678", '▆'),
    ]
    .into_iter()
    .map(|(digits, character)| (parse_pattern(digits), character))
    .collect();

    for line in unicode_data.lines() {
        let mut fields = line.split(';');
        let (Some(code), Some(name)) = (fields.next(), fields.next()) else { continue };
        if let Some(digits) = name.strip_prefix("BLOCK OCTANT-") {
            let code = u32::from_str_radix(code, 16).expect("a code point in hex");
            let character = char::from_u32(code).expect("a valid code point");
            characters.insert(parse_pattern(digits), character);
        }
    }
    characters
}

/// The hand-drawn pieces, by name such as "K12": the letter, then the pixels across.
fn parse_hand_drawn(text: &str) -> HashMap<String, Vec<bool>> {
    let mut pieces = HashMap::<String, Vec<bool>>::new();
    let mut name = "";
    for line in text.lines() {
        if line.starts_with(['.', '#']) {
            let pixels = pieces.get_mut(name).expect("a name before the pixels");
            pixels.extend(line.chars().map(|c| c == '#'));
        } else {
            name = line;
            pieces.insert(name.to_string(), Vec::new());
        }
    }
    pieces
}

/// Render a drawing at `width` by `height` pixels.
fn render(svg: &str, width: usize, height: usize) -> Vec<Shade> {
    let tree = usvg::Tree::from_str(svg, &usvg::Options::default()).expect("a valid SVG");
    let (big_width, big_height) = (width * OVERSAMPLE, height * OVERSAMPLE);
    let mut pixmap =
        tiny_skia::Pixmap::new(big_width as u32, big_height as u32).expect("a size above zero");
    let transform = tiny_skia::Transform::from_scale(
        big_width as f32 / CROP_SIZE,
        big_height as f32 / CROP_SIZE,
    )
    .pre_translate(-CROP_START, -CROP_START);
    resvg::render(&tree, transform, &mut pixmap.as_mut());

    let mut totals = vec![Shade::CLEAR; width * height];
    for (i, pixel) in pixmap.pixels().iter().enumerate() {
        let (x, y) = (i % big_width / OVERSAMPLE, i / big_width / OVERSAMPLE);
        let total = &mut totals[y * width + x];
        // The drawings are gray, so any one channel will do.
        total.gray += pixel.green() as f32;
        total.opacity += pixel.alpha() as f32;
    }
    let scale = 255.0 * (OVERSAMPLE * OVERSAMPLE) as f32;
    totals.iter().map(|t| Shade { gray: t.gray / scale, opacity: t.opacity / scale }).collect()
}

/// Paint a hand-drawn piece onto a square `width` by `height` pixels, with an empty
/// margin at each side.
fn paint_hand_drawn(
    drawn: &[bool],
    width: usize,
    height: usize,
    margin: usize,
    ink: Shade,
) -> Vec<Shade> {
    let drawn_width = width - 2 * margin;
    let mut pixels = vec![Shade::CLEAR; width * height];
    for (i, _) in drawn.iter().enumerate().filter(|(_, is_ink)| **is_ink) {
        pixels[i / drawn_width * width + margin + i % drawn_width] = ink;
    }
    pixels
}

/// The pixels of a piece, or of the dot, for a square `columns` by `rows` cells.
fn piece_pixels(
    name: &str,
    columns: usize,
    rows: usize,
    art: &str,
    hand_drawn: &HashMap<String, Vec<bool>>,
) -> Vec<Shade> {
    let (width, height) = (columns * CELL_WIDTH, rows * CELL_HEIGHT);
    if name == "dot" {
        return render(DOT_SVG, width, height);
    }

    let (color, letter) = name.split_at(1);
    let ink = Shade { gray: if color == "w" { 1.0 } else { 0.07 }, opacity: 1.0 };
    // 10 cells use the drawings for 9, with a cell's worth of space shared around.
    let margin = if columns == 10 { 1 } else { 0 };
    if let Some(drawn) = hand_drawn.get(&format!("{letter}{}", width - 2 * margin)) {
        return paint_hand_drawn(drawn, width, height, margin, ink);
    }

    let render_file = |file: &str| {
        let path = format!("{art}/svg/{file}.svg");
        render(&read(&path), width, height)
    };
    if columns > MAX_SOLID_WIDTH {
        return render_file(name);
    }
    // The black drawings have their details as light lines, which become gaps.
    render_file(&format!("b{letter}"))
        .iter()
        .map(|p| {
            let is_ink = p.opacity > 0.5 && p.gray < p.opacity * 0.45;
            if is_ink { ink } else { Shade::CLEAR }
        })
        .collect()
}

/// The average of the pixels in a pattern's foreground, or in its background.
fn average(cell: &[Shade; CELL_PIXELS], pattern: Pattern, foreground: bool) -> Shade {
    let (mut total, mut count) = (Shade::CLEAR, 0.0f32);
    for (i, pixel) in cell.iter().enumerate() {
        if is_foreground(pattern, i) == foreground {
            total.gray += pixel.gray;
            total.opacity += pixel.opacity;
            count += 1.0;
        }
    }
    let count = count.max(1.0);
    Shade { gray: total.gray / count, opacity: total.opacity / count }
}

/// The pattern that looks closest to a cell, with its foreground and background.
fn closest_pattern(cell: &[Shade; CELL_PIXELS]) -> (Pattern, Shade, Shade) {
    let mut best = (0, Shade::CLEAR, Shade::CLEAR);
    let mut best_error = f32::MAX;
    // A pattern and its opposite are the same with the colors swapped, so half will do.
    for pattern in 0..128 {
        let foreground = average(cell, pattern, true);
        let background = average(cell, pattern, false);
        let mut error = 0.0;
        for (i, pixel) in cell.iter().enumerate() {
            let shown = if is_foreground(pattern, i) { foreground } else { background };
            for square in SQUARE_GRAYS {
                error += (pixel.over(square) - shown.over(square)).powi(2);
            }
        }
        // On a near tie, keep the earlier one.
        if error + 1e-5 < best_error {
            best_error = error;
            best = (pattern, foreground, background);
        }
    }
    best
}

/// The character for a cell, with its foreground and background.
fn fit_character(
    cell: &[Shade; CELL_PIXELS],
    characters: &HashMap<Pattern, char>,
) -> (char, Shade, Shade) {
    let (pattern, mut foreground, mut background) = closest_pattern(cell);
    let character = characters.get(&pattern).copied().unwrap_or_else(|| {
        mem::swap(&mut foreground, &mut background);
        characters[&!pattern]
    });
    if character == ' ' {
        foreground = background;
    }
    (character, foreground.without_haze(), background.without_haze())
}

/// The key of a drawing in pieces.lua: its FEN letter, or "dot".
fn lua_key(name: &str) -> String {
    match name.split_at(1) {
        ("w", letter) => letter.to_string(),
        ("b", letter) => letter.to_lowercase(),
        _ => name.to_string(),
    }
}

/// One row of cells as Lua: its characters, then their colors.
fn lua_row(pixels: &[Shade], columns: usize, row: usize, characters: &HashMap<Pattern, char>) -> String {
    let (mut text, mut colors) = (String::new(), String::new());
    for column in 0..columns {
        let cell = array::from_fn(|i| {
            let x = column * CELL_WIDTH + i % CELL_WIDTH;
            let y = row * CELL_HEIGHT + i / CELL_WIDTH;
            pixels[y * columns * CELL_WIDTH + x]
        });
        let (character, foreground, background) = fit_character(&cell, characters);
        text.push(character);
        for level in [foreground.gray, foreground.opacity, background.gray, background.opacity] {
            write!(colors, "{:x}", (level * 15.0).round() as u8).unwrap();
        }
    }
    format!("{{ \"{text}\", \"{colors}\" }}")
}

fn read(path: &str) -> String {
    fs::read_to_string(path).unwrap_or_else(|error| panic!("can't read {path}: {error}"))
}

fn main() {
    let unicode_data = env::args().nth(1).expect("give the path of UnicodeData.txt");
    let repository = concat!(env!("CARGO_MANIFEST_DIR"), "/../..");
    let art = format!("{repository}/art");
    let characters = load_characters(&read(&unicode_data));
    let hand_drawn = parse_hand_drawn(&read(&format!("{art}/small.txt")));

    // Writing to a String can't fail, so these unwraps never panic.
    let mut lua = String::from(HEADER);
    for (columns, rows) in SIZES {
        writeln!(lua, "  [\"{columns}x{rows}\"] = {{").unwrap();
        for name in NAMES {
            let pixels = piece_pixels(name, columns, rows, &art, &hand_drawn);
            writeln!(lua, "    {} = {{", lua_key(name)).unwrap();
            for row in 0..rows {
                writeln!(lua, "      {},", lua_row(&pixels, columns, row, &characters)).unwrap();
            }
            writeln!(lua, "    }},").unwrap();
        }
        writeln!(lua, "  }},").unwrap();
    }
    lua.push_str("}\n");

    let output = format!("{repository}/chess/pieces.lua");
    fs::write(&output, lua).unwrap_or_else(|error| panic!("can't write {output}: {error}"));
}
