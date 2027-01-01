// SPDX-License-Identifier: GPL-2.0-or-later
package draw

import "base:intrinsics"

CELL :: Point{8, 16}

// One byte for each line of a character, the highest bit is the leftmost pixel. Empty where the font has none.
Font :: [256][16]u8

@(private, rodata)
font_text := #load("../uefi-elf-loader/assets/font/spleen-8x16.bdf", string)

// Takes the font out of its text form, which is part of the program. Fails if a printable character is missing.
@(require_results)
load_font :: proc "contextless" (font: ^Font) -> (ok: bool) {
	CODE :: "ENCODING "
	font^ = {}
	code, row := 0, -1 // row is -1 outside of a bitmap
	printable := 0
	rest := font_text
	for len(rest) > 0 {
		end := 0
		for end < len(rest) && rest[end] != '\n' {end += 1}
		l := rest[:end]
		rest = rest[min(end + 1, len(rest)):]
		switch {
		case len(l) > len(CODE) && l[:len(CODE)] == CODE:
			code = number(l[len(CODE):], 10)
		case l == "BITMAP":
			row = 0
		case l == "ENDCHAR":
			if row == CELL.y && code >= 32 && code < 127 {printable += 1}
			row = -1
		case row >= 0 && row < CELL.y:
			if code >= 0 && code < len(font) {font[code][row] = u8(number(l, 16))}
			row += 1
		}
	}
	return printable == 127 - 32
}

@(private)
number :: proc "contextless" (digits: string, base: int) -> (n: int) {
	for i in 0 ..< len(digits) {
		d := int(digits[i])
		switch digits[i] {
		case '0' ..= '9': d -= '0'
		case 'A' ..= 'F': d -= 'A' - 10
		case: return -1
		}
		n = n * base + d
	}
	return
}

// One line of characters. Pixels between the strokes stay as they are.
text :: proc "contextless" (s: ^Surface, clip: Box, at: Point, letters: []u8, font: ^Font, c: Colour) {
	b := common(clip, whole(s))
	b.from.y = max(b.from.y, at.y)
	// Saturating: a place near the end of the numbers stays outside instead of coming back in from the other side.
	b.to.y = min(b.to.y, intrinsics.saturating_add(at.y, CELL.y))
	if empty(b) {return}
	value := pack(s, c)
	first := max(intrinsics.saturating_sub(b.from.x, at.x), 0) / CELL.x
	for i in first ..< len(letters) {
		x := at.x + i * CELL.x
		if x >= b.to.x {break}
		from, to := max(x, b.from.x), min(x + CELL.x, b.to.x)
		glyph := &font[letters[i]]
		visible := u8(0xff >> uint(from - x)) & u8(0xff << uint(x + CELL.x - to))
		for y in b.from.y ..< b.to.y {
			bits := glyph[y - at.y] & visible
			if bits == 0 {continue}
			for &p, column in line(s, y, from, to) {
				if bits & (0x80 >> uint(from - x + column)) != 0 {p = value}
			}
			drew(s, y, from, to, int(intrinsics.count_ones(bits)))
		}
	}
}
