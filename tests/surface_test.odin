// SPDX-License-Identifier: GPL-2.0-or-later
package tests

import "../draw"
import "core:log"
import "core:testing"

// Coordinates near the surface, at its edges, far outside, and at the ends of the number range.
any_place :: proc(r: ^Random, size: int) -> int {
	switch between(r, 0, 9) {
	case 0: return min(int) + between(r, 0, 20)
	case 1: return max(int) - between(r, 0, 20)
	case 2: return (1 << uint(between(r, 30, 62))) * (between(r, 0, 1) * 2 - 1) + between(r, -20, 20)
	case 3: return 0
	case 4: return size
	}
	return between(r, -30, size + 30)
}

any_box :: proc(r: ^Random, size: Point) -> Box {
	return {
		{any_place(r, size.x), any_place(r, size.y)},
		{any_place(r, size.x), any_place(r, size.y)},
	}
}

@(test)
font_is_complete :: proc(t: ^testing.T) {
	font: draw.Font
	testing.expect(t, draw.load_font(&font))
	again := slow_font()
	defer free(again)
	for glyph, code in font {
		for bits, y in glyph {
			for x in 0 ..< 8 {
				testing.expectf(t, (bits >> uint(7 - x)) & 1 == 1 == stroke(again, u8(code), {x, y}), "character %d pixel %d,%d", code, x, y)
			}
		}
	}
	testing.expect(t, font['A'] != {})
}

@(test)
surfaces_from_wrong_numbers :: proc(t: ^testing.T) {
	memory: [100]u32
	good := [3]u32{0xff0000, 0xff00, 0xff}
	try :: proc(t: ^testing.T, pixels: []u32, size: Point, pitch: int, masks: [3]u32, want: bool, loc := #caller_location) {
		_, ok := draw.make_surface(pixels, size, pitch, masks)
		testing.expect_value(t, ok, want, loc)
	}
	try(t, memory[:], {10, 10}, 10, good, true)
	try(t, memory[:], {7, 10}, 10, good, true)
	try(t, memory[:99], {10, 10}, 10, good, false)
	try(t, memory[:], {10, 10}, 9, good, false)
	try(t, memory[:], {10, 11}, 10, good, false)
	try(t, memory[:], {0, 10}, 10, good, false)
	try(t, memory[:], {10, 0}, 10, good, false)
	try(t, memory[:], {-1, 10}, 10, good, false)
	try(t, memory[:], {10, -1}, 10, good, false)
	try(t, memory[:], {10, 1 << 61}, 1 << 61, good, false)
	try(t, memory[:], {10, 10}, 10, {0xff0000, 0, 0xff}, false)
	try(t, memory[:], {10, 10}, 10, {0x3ff00000, 0xff00, 0xff}, false)
	try(t, memory[:], {10, 10}, 10, {0xf80000, 0xff00, 0xff}, false)
	try(t, memory[:], {10, 10}, 10, {0xff0000, 0xff00, 0x7e}, false)
}

// Any drawing at any place under any clip box: each pixel is computed on its own from the one before.
@(test)
drawing_one_by_one :: proc(t: ^testing.T) {
	log.infof("seed %d", SEED)
	font, letters_font := new(draw.Font), slow_font()
	defer {free(font); free(letters_font)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator

	for number in 0 ..< 6000 {
		r := random_for(SEED + u64(number))
		size := Point{between(&r, 1, 70), between(&r, 1, 50)}
		pitch := size.x + max(between(&r, -5, 9), 0)
		order := ORDERS[between(&r, 0, len(ORDERS) - 1)]
		c, other := make_canvas(t, size, pitch, order), make_canvas(t, size, size.x + between(&r, 0, 3), order)
		for y in 0 ..< size.y {
			for x in 0 ..< size.x {
				pixel(&c, {x, y})^ = u32(next(&r))
				pixel(&other, {x, y})^ = u32(next(&r))
			}
		}
		before := make([]u32, len(c.memory))
		for round in 0 ..< 5 {
			copy(before, c.memory)
			clip, box := any_box(&r, size), any_box(&r, size)
			if one_in(&r, 3) {clip = {0, size}}
			at := Point{any_place(&r, size.x), any_place(&r, size.y)}
			if one_in(&r, 2) {at = {between(&r, -90, size.x), between(&r, -20, size.y)}}
			letters := make([]u8, between(&r, 0, 20))
			for &l in letters {l = u8(next(&r) >> 9)}
			paint, amount := colour(&r), u8(next(&r) >> 11)
			lines := between(&r, 1, size.y + 2)

			what := between(&r, 0, 4)
			drawn, copied := c.drawn, c.copied
			switch what {
			case 0: draw.fill(&c, clip, box, paint)
			case 1: draw.blend(&c, clip, box, paint, amount)
			case 2: draw.text(&c, clip, at, letters, font, paint)
			case 3: draw.copy_box(&c, &other, box)
			case 4: draw.move_up(&c, lines)
			}
			drawn, copied = c.drawn - drawn, c.copied - copied

			for y in 0 ..< size.y {
				for x in 0 ..< size.x {
					p := Point{x, y}
					old := before[GUARD + y * pitch + x]
					want, written := old, false
					switch what {
					case 0:
						written = inside(clip, p) && inside(box, p)
						if written {want = value_of(order, paint)}
					case 1:
						written = inside(clip, p) && inside(box, p)
						if written {want = value_of(order, slow_mix(colour_of(order, old), paint, amount))}
					case 2:
						for letter, i in letters {
							// wider numbers, nothing overflows in them
							px, py := i128(x) - i128(at.x) - i128(i) * 8, i128(y) - i128(at.y)
							if px < 0 || px > 7 || py < 0 || py > 15 || !inside(clip, p) {continue}
							if stroke(letters_font, letter, {int(px), int(py)}) {want, written = value_of(order, paint), true}
						}
					case 3:
						written = inside(box, p)
						if written {want = pixel(&other, p)^}
					case 4:
						written = y + lines < size.y
						if written {want = before[GUARD + (y + lines) * pitch + x]}
					}
					if written && draw.COUNT {
						if what < 3 {drawn -= 1} else {copied -= 1}
					}
					if pixel(&c, p)^ != want {
						testing.expectf(t, false, "case %d round %d what %d: size %v pitch %d order %v clip %v box %v at %v letters %d lines %d: pixel %v is %x, not %x",
							number, round, what, size, pitch, order, clip, box, at, len(letters), lines, p, pixel(&c, p)^, want)
						return
					}
				}
			}
			ok := testing.expectf(t, damaged(&c) == -1 && damaged(&other) == -1, "case %d round %d what %d: memory %d is not a pixel and changed", number, round, what, damaged(&c))
			ok &&= testing.expectf(t, drawn == 0 && copied == 0, "case %d round %d what %d: counted %d drawn, %d copied too many", number, round, what, drawn, copied)
			if !ok {return}
		}
		free_all(context.temp_allocator)
	}
}
