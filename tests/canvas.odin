// SPDX-License-Identifier: GPL-2.0-or-later
package tests

import "../draw"
import "core:math"
import "core:strconv"
import "core:strings"
import "core:testing"

SEED :: #config(SEED, 20261226)

Point :: draw.Point
Box :: draw.Box
Colour :: draw.Colour

// Where red, green and blue start.
ORDERS := [?][3]uint{{16, 8, 0}, {0, 8, 16}, {24, 16, 8}, {8, 16, 24}, {0, 16, 8}}

Random :: struct {
	state: u64,
}

next :: proc(r: ^Random) -> u64 {
	r.state ~= r.state << 13
	r.state ~= r.state >> 7
	r.state ~= r.state << 17
	return r.state * 0x2545f4914f6cdd1d
}

// from `low` to `high`, both included
between :: proc(r: ^Random, low, high: int) -> int {
	return low + int((next(r) >> 1) % u64(high - low + 1))
}

one_in :: proc(r: ^Random, n: int) -> bool {return between(r, 1, n) == 1}

colour :: proc(r: ^Random) -> Colour {
	v := next(r)
	return {u8(v >> 8), u8(v >> 16), u8(v >> 24)}
}

// A generator for one case, so that a case can be repeated without those before it.
random_for :: proc(seed: u64) -> Random {
	r := Random{seed * 0x9e3779b97f4a7c15 | 1}
	for _ in 0 ..< 4 {next(&r)}
	return r
}

// A surface with memory around it. Memory that is not a pixel holds a pattern that has to stay.
Canvas :: struct {
	using s: draw.Surface,
	memory:  []u32,
	order:   [3]uint,
}

GUARD :: 64

pattern :: proc(i: int) -> u32 {return u32(i) * 0x9e3779b1 ~ 0xa5c3f00f}

make_canvas :: proc(t: ^testing.T, size: Point, pitch: int, order: [3]uint) -> (c: Canvas) {
	c.memory = make([]u32, GUARD + pitch * size.y + GUARD)
	for &v, i in c.memory {v = pattern(i)}
	masks := [3]u32{0xff << order.r, 0xff << order.g, 0xff << order.b}
	ok: bool
	c.s, ok = draw.make_surface(c.memory[GUARD:][:pitch * size.y], size, pitch, masks)
	testing.expect(t, ok, "surface refused")
	c.order = order
	return
}

// First place outside of the pixels that lost its pattern, -1 if there is none.
damaged :: proc(c: ^Canvas) -> int {
	for v, i in c.memory {
		place := i - GUARD
		if place >= 0 && place < c.pitch * c.size.y && place % c.pitch < c.size.x {continue}
		if v != pattern(i) {return i}
	}
	return -1
}

pixel :: proc(c: ^Canvas, p: Point) -> ^u32 {return &c.memory[GUARD + p.y * c.pitch + p.x]}

value_of :: proc(order: [3]uint, c: Colour) -> (v: u32) {
	for part, i in c {v += u32(part) * u32(1 << order[i])}
	return
}

colour_of :: proc(order: [3]uint, v: u32) -> (c: Colour) {
	for &part, i in c {part = u8(v / u32(1 << order[i]) % 256)}
	return
}

inside :: proc(b: Box, p: Point) -> bool {
	return p.x >= b.from.x && p.x < b.to.x && p.y >= b.from.y && p.y < b.to.y
}

slow_mix :: proc(under, over: Colour, amount: u8) -> (c: Colour) {
	for &part, i in c {
		share := f64(amount) / 255
		part = u8(math.floor(f64(under[i]) + (f64(over[i]) - f64(under[i])) * share + 0.5))
	}
	return
}

// The font file read a second time, in another way than draw does it.
slow_font :: proc() -> ^[256][16]string {
	font := new([256][16]string)
	context.allocator = context.temp_allocator
	file := #load("../first-light/assets/font/spleen-8x16.bdf", string)
	for part in strings.split(file, "STARTCHAR ") {
		lines := strings.split_lines(part)
		if len(lines) < 7 + 16 || !strings.has_prefix(lines[1], "ENCODING ") {continue}
		code, _ := strconv.parse_int(lines[1][9:], 10)
		if code > 255 {continue}
		for &row, i in font[code] {row = lines[6 + i]}
	}
	return font
}

// Is pixel p of the character set?
stroke :: proc(font: ^[256][16]string, letter: u8, p: Point) -> bool {
	row := font[letter][p.y]
	if row == "" {return false}
	digit, _ := strconv.parse_int(row[p.x / 4:][:1], 16)
	return digit / (8 >> uint(p.x % 4)) % 2 == 1
}
