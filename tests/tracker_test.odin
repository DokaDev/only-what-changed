// SPDX-License-Identifier: GPL-2.0-or-later
package tests

import "../draw"
import "core:slice"
import "core:testing"

Form :: struct {
	limit: int, // the most boxes in the list, 0 for a grid
	full:  draw.Full,
	tile:  Point,
}

FORMS := [?]Form{
	{limit = 1}, // one box
	{limit = 5},
	{limit = 5, full = .One_Box},
	{limit = draw.MAX_LIST},
	{tile = {1, 1}},
	{tile = {7, 7}},
	{tile = {16, 16}},
	{tile = {8, 16}}, // as large as a letter
	{tile = {200, 3}},
	{tile = {draw.MAX_SIZE.x, 1}}, // lines
}

any_form :: proc(r: ^Random) -> Form {
	if one_in(r, 2) {return FORMS[between(r, 0, len(FORMS) - 1)]}
	if one_in(r, 2) {return {limit = between(r, 1, draw.MAX_LIST), full = draw.Full(between(r, 0, 1))}}
	return {tile = {between(r, 1, 70), between(r, 1, 70)}}
}

make_tracker :: proc(t: ^testing.T, size: Point, form: Form) -> (tracker: draw.Tracker) {
	ok: bool
	if form.limit == 0 {
		memory := make([]u64, draw.grid_words(size, form.tile))
		for &w in memory {w = max(u64)} // memory from the caller may hold anything
		tracker, ok = draw.make_grid(size, form.tile, memory)
	} else {
		tracker, ok = draw.make_list(size, form.limit, form.full)
	}
	testing.expect(t, ok, "tracker refused")
	return
}

boxes_of :: proc(tracker: ^draw.Tracker) -> []Box {
	boxes: [dynamic]Box
	at := 0
	for box in draw.next(tracker, &at) {append(&boxes, box)}
	return boxes[:]
}

@(test)
trackers_from_wrong_numbers :: proc(t: ^testing.T) {
	size := Point{100, 50}
	for limit in ([?]int{-1, 0, draw.MAX_LIST + 1, max(int)}) {
		_, ok := draw.make_list(size, limit)
		testing.expectf(t, !ok, "limit %d accepted", limit)
	}
	memory: [100]u64
	for tile in ([?]Point{{-1, 1}, {0, 1}, {1, -1}, {1, 0}}) {
		_, ok := draw.make_grid(size, tile, memory[:])
		testing.expectf(t, !ok, "tile %v accepted", tile)
	}
	testing.expect_value(t, draw.grid_words(size, 1), 100)
	testing.expect_value(t, draw.grid_words({128, 1}, 2), 1)
	testing.expect_value(t, draw.grid_words({129, 3}, 2), 4)
	testing.expect_value(t, draw.grid_words({129, 3}, {2, 1}), 6)
	_, ok := draw.make_grid(size, 1, memory[:])
	testing.expect(t, ok)
	_, ok = draw.make_grid(size, 1, memory[:99])
	testing.expect(t, !ok, "too little memory accepted")
}

// What comes out covers all marks, as tight as the form allows.
@(test)
marks_and_boxes :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for number in 0 ..< 8000 {
		defer free_all(context.temp_allocator)
		r := random_for(SEED + u64(number))
		size, form := any_size(&r), any_form(&r)
		tracker := make_tracker(t, size, form)
		for round in 0 ..< 3 {
			draw.unmark_all(&tracker)
			ok := testing.expectf(t, len(boxes_of(&tracker)) == 0, "case %d round %d size %v form %v: not empty after unmark_all", number, round, size, form)

			marked := make([]bool, size.x * size.y)
			small := one_in(&r, 2)
			for _ in 0 ..< between(&r, 0, 1 << uint(between(&r, 0, 7))) {
				b := any_box(&r, size)
				if small {
					b.from = {between(&r, -8, size.x), between(&r, -8, size.y)}
					b.to = b.from + {between(&r, 0, 12), between(&r, 0, 12)}
				}
				draw.mark(&tracker, b)
				for y in max(b.from.y, 0) ..< min(b.to.y, size.y) {
					for x in max(b.from.x, 0) ..< min(b.to.x, size.x) {marked[y * size.x + x] = true}
				}
			}

			boxes := boxes_of(&tracker)
			ok &&= right_boxes(size, form, marked, boxes)
			if !ok {
				testing.expectf(t, false, "case %d round %d size %v form %v small %v: wrong boxes %v", number, round, size, form, small, boxes)
				return
			}
		}
	}
}

right_boxes :: proc(size: Point, form: Form, marked: []bool, boxes: []Box) -> bool {
	any_mark :: proc(size: Point, marked: []bool, b: Box) -> bool {
		for y in b.from.y ..< b.to.y {
			for x in b.from.x ..< b.to.x {if marked[y * size.x + x] {return true}}
		}
		return false
	}
	times := make([]int, len(marked)) // how many boxes cover a pixel
	for b in boxes {
		if b.from.x < 0 || b.from.y < 0 || b.to.x > size.x || b.to.y > size.y {return false}
		if b.from.x >= b.to.x || b.from.y >= b.to.y {return false}
		for y in b.from.y ..< b.to.y {
			for x in b.from.x ..< b.to.x {times[y * size.x + x] += 1}
		}
	}
	for m, i in marked {if m && times[i] == 0 {return false}}

	if form.limit == 0 {
		// Exactly the tiles with a mark, each once, and no two boxes side by side that could be one.
		tile := form.tile
		first_of_tile :: proc(i: int, size, tile: Point) -> int {
			return i / size.x / tile.y * tile.y * size.x + i % size.x / tile.x * tile.x
		}
		want := make([]int, len(marked)) // by the first pixel of each tile
		for m, i in marked {if m {want[first_of_tile(i, size, tile)] = 1}}
		for n, i in times {
			if n != want[first_of_tile(i, size, tile)] {return false}
		}
		for a in boxes {
			if a.from.y / tile.y != (a.to.y - 1) / tile.y {return false}
			for b in boxes {if a.to.x == b.from.x && a.from.y == b.from.y {return false}}
		}
		return true
	}
	if len(boxes) > form.limit {return false}
	for a, i in boxes {
		// A mark at each edge, otherwise the box is too large.
		if !any_mark(size, marked, {a.from, {a.from.x + 1, a.to.y}}) {return false}
		if !any_mark(size, marked, {a.from, {a.to.x, a.from.y + 1}}) {return false}
		if !any_mark(size, marked, {{a.to.x - 1, a.from.y}, a.to}) {return false}
		if !any_mark(size, marked, {{a.from.x, a.to.y - 1}, a.to}) {return false}
		for b in boxes[:i] {
			wide := max(a.to.x, b.to.x) - min(a.from.x, b.from.x)
			high := max(a.to.y, b.to.y) - min(a.from.y, b.from.y)
			two := (a.to.x - a.from.x) * (a.to.y - a.from.y) + (b.to.x - b.from.x) * (b.to.y - b.from.y)
			if wide * high <= two + draw.JOIN {return false}
		}
	}
	return true
}

// The list by hand: what is joined, and with which.
@(test)
joining :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	defer free_all(context.temp_allocator)
	SIZE :: Point{4000, 2000}
	far := [?]Box{{{0, 0}, {10, 10}}, {{1500, 0}, {1510, 10}}, {{0, 1500}, {10, 1510}}}
	list := make_tracker(t, SIZE, {limit = 3})
	for b in far {draw.mark(&list, b)}
	testing.expect_value(t, len(boxes_of(&list)), 3)

	// So far away that the box around both has exactly JOIN pixels more than the two: joined. One further: not.
	APART :: draw.JOIN / 16
	for more in 0 ..= 1 {
		list = make_tracker(t, SIZE, {limit = 3})
		draw.mark(&list, {{0, 0}, {10, 16}})
		draw.mark(&list, {{10 + APART + more, 0}, {20 + APART + more, 16}})
		testing.expect_value(t, len(boxes_of(&list)), 1 + more)
	}

	// Full: the new box goes to the nearest one, or all become one.
	for full in draw.Full {
		list = make_tracker(t, SIZE, {limit = 3, full = full})
		for b in far {draw.mark(&list, b)}
		draw.mark(&list, {{2500, 0}, {2510, 10}})
		boxes := boxes_of(&list)
		if full == .One_Box {
			testing.expect(t, slice.equal(boxes, []Box{{{0, 0}, {2510, 1510}}}))
			continue
		}
		testing.expect_value(t, len(boxes), 3)
		testing.expectf(t, slice.contains(boxes, Box{{1500, 0}, {2510, 10}}), "boxes %v", boxes)
	}
}
