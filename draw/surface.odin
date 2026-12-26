// SPDX-License-Identifier: GPL-2.0-or-later
package draw

import "base:intrinsics"

// Counting takes time, so a build that measures time leaves it out.
COUNT :: #config(DRAW_COUNT, false)

Point :: [2]int
Colour :: [3]u8

// From the first pixel up to the one after the last.
// Kept as two corners and not as corner and size: cutting needs no addition then, so nothing can overflow.
Box :: struct {
	from, to: Point,
}

Surface :: struct {
	pixels: []u32,
	size:   Point,
	pitch:  int, // pixels from one line to the next, may be more than the width
	shift:  [3]u32, // where red, green and blue start in a pixel

	// Only with COUNT.
	drawn:  int, // pixels written by fill, blend and text, each time they are written
	copied: int, // pixels written by copy_box and move_up
	watch:  ^Watch,
}

// Looks at every pixel that is drawn or moved, whether its colour is in the old or in the new frame.
Watch :: struct {
	old, new: ^Surface,
	seen:     []bool, // one for each pixel, lines without unused ends
	between:  int, // pixels that held another colour at least once
}

// For numbers from outside: fails if the lines do not fit into the memory or a colour is not 8 bits wide.
@(require_results)
make_surface :: proc "contextless" (pixels: []u32, size: Point, pitch: int, masks: [3]u32) -> (s: Surface, ok: bool) {
	if size.x <= 0 || size.y <= 0 || pitch < size.x || pitch > len(pixels) / size.y {return}
	s = {pixels = pixels, size = size, pitch = pitch}
	for mask, i in masks {
		s.shift[i] = intrinsics.count_trailing_zeros(mask)
		if mask >> s.shift[i] != 0xff {return {}, false}
	}
	return s, true
}

whole :: proc "contextless" (s: ^Surface) -> Box {return {0, s.size}}

empty :: proc "contextless" (b: Box) -> bool {return b.from.x >= b.to.x || b.from.y >= b.to.y}

// The part two boxes have in common, which may be empty.
common :: proc "contextless" (a, b: Box) -> Box {
	return {
		{max(a.from.x, b.from.x), max(a.from.y, b.from.y)},
		{min(a.to.x, b.to.x), min(a.to.y, b.to.y)},
	}
}

fill :: proc "contextless" (s: ^Surface, clip, box: Box, c: Colour) {
	b := common(common(clip, whole(s)), box)
	if empty(b) {return}
	value := pack(s, c)
	for y in b.from.y ..< b.to.y {
		for &p in line(s, y, b.from.x, b.to.x) {p = value}
		drew(s, y, b.from.x, b.to.x, b.to.x - b.from.x)
	}
}

// Amount 0 leaves what is there, 255 gives the colour alone. Reads the surface, also if it is the screen.
blend :: proc "contextless" (s: ^Surface, clip, box: Box, c: Colour, amount: u8) {
	b := common(common(clip, whole(s)), box)
	if empty(b) {return}
	for y in b.from.y ..< b.to.y {
		for &p in line(s, y, b.from.x, b.to.x) {p = pack(s, mix(unpack(s, p), c, amount))}
		drew(s, y, b.from.x, b.to.x, b.to.x - b.from.x)
	}
}

// The same place on both surfaces, which have to agree on the order of colours.
copy_box :: proc "contextless" (to, from: ^Surface, box: Box) {
	b := common(common(whole(to), whole(from)), box)
	if empty(b) {return}
	for y in b.from.y ..< b.to.y {
		copy(line(to, y, b.from.x, b.to.x), line(from, y, b.from.x, b.to.x))
		when COUNT {to.copied += b.to.x - b.from.x}
	}
}

// Every line takes the place of the one `lines` above it. The last ones stay as they are.
// Reads the surface, also if it is the screen.
move_up :: proc "contextless" (s: ^Surface, lines: int) {
	for y in lines ..< s.size.y {
		copy(line(s, y - lines, 0, s.size.x), line(s, y, 0, s.size.x))
		when COUNT {
			s.copied += s.size.x
			look(s, y - lines, 0, s.size.x)
		}
	}
}

@(private)
line :: #force_inline proc "contextless" (s: ^Surface, y, from, to: int) -> []u32 {
	return s.pixels[y * s.pitch:][from:to]
}

@(private)
pack :: #force_inline proc "contextless" (s: ^Surface, c: Colour) -> u32 {
	return u32(c.r) << s.shift.r | u32(c.g) << s.shift.g | u32(c.b) << s.shift.b
}

@(private)
unpack :: #force_inline proc "contextless" (s: ^Surface, v: u32) -> Colour {
	return {u8(v >> s.shift.r), u8(v >> s.shift.g), u8(v >> s.shift.b)}
}

// Rounded to the nearest value.
@(private)
mix :: #force_inline proc "contextless" (under, over: Colour, amount: u8) -> (c: Colour) {
	a := u32(amount)
	for &v, i in c {v = u8((u32(over[i]) * a + u32(under[i]) * (255 - a) + 127) / 255)}
	return
}

// `n` pixels of this stretch of a line were drawn just now.
@(private)
drew :: #force_inline proc "contextless" (s: ^Surface, y, from, to, n: int) {
	when COUNT {
		s.drawn += n
		look(s, y, from, to)
	}
}

// Only with COUNT, as it reads the surface.
@(private)
look :: proc "contextless" (s: ^Surface, y, from, to: int) {
	w := s.watch
	if w == nil {return}
	old, new := line(w.old, y, from, to), line(w.new, y, from, to)
	seen := w.seen[y * s.size.x:][from:to]
	for v, i in line(s, y, from, to) {
		if v != old[i] && v != new[i] && !seen[i] {
			seen[i] = true
			w.between += 1
		}
	}
}
