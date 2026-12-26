// SPDX-License-Identifier: GPL-2.0-or-later
package tests

import "../draw"

SIZES := [?]Point{{1, 1}, {7, 5}, {8, 16}, {16, 16}, {37, 29}, {64, 48}, {131, 77}, {200, 150}}

any_size :: proc(r: ^Random) -> Point {
	if one_in(r, 2) {return SIZES[between(r, 0, len(SIZES) - 1)]}
	return {between(r, 1, 140), between(r, 1, 90)}
}

// The second drawing: every pixel on its own, through the scene from back to front.
// Leaves all colours the pixel has on the way. The last one is what the frame shows.
slow_colours :: proc(s: ^draw.Scene, font: ^Slow_Font, p: Point, way: ^[dynamic]Colour) {
	clear(way)
	append(way, s.background)
	letter := s.letters[p.y / 16 * s.columns + p.x / 8]
	if font[letter][p.y % 16][p.x % 8] {append(way, s.ink)}
	for i in 0 ..< s.count {
		l := s.layers[i]
		if inside(l.box, p) {append(way, slow_mix(way[len(way) - 1], l.colour, l.amount))}
	}
}

slow_frame :: proc(s: ^draw.Scene, font: ^Slow_Font, order: [3]uint) -> []u32 {
	frame := make([]u32, s.size.x * s.size.y)
	way: [dynamic]Colour
	for &v, i in frame {
		slow_colours(s, font, {i % s.size.x, i / s.size.x}, &way)
		v = value_of(order, way[len(way) - 1])
	}
	return frame
}

// First pixel that differs from the frame.
first_wrong :: proc(c: ^Canvas, frame: []u32) -> (p: Point, wrong: bool) {
	for v, i in frame {
		p = {i % c.size.x, i / c.size.x}
		if pixel(c, p)^ != v {return p, true}
	}
	return
}
