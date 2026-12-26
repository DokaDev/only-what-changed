// SPDX-License-Identifier: GPL-2.0-or-later
package draw

import "base:intrinsics"

// Keeps track of what changed: mark boxes, then take out boxes that cover all of it.
// Boxes that come out are never empty and never reach outside of the screen.
Tracker :: union #no_nil {
	List,
	Grid,
}

MAX_LIST :: 64

// Boxes that come out may overlap. That is no problem for drawing: paint starts from the background
// inside of each box, so what is drawn twice looks the same as before. With a limit of 1 this is the one box
// around everything.
List :: struct {
	size:  Point, // of the screen
	limit: int,
	full:  Full,
	count: int,
	boxes: [MAX_LIST]Box,
}

// What to do with a full list and one more box.
Full :: enum {
	Join_Two, // join it with the box where that costs the least
	One_Box, // make everything one box
}

// Two boxes are joined if the box around both has at most this many pixels more than the two together.
// As much as one tile of 16x16. A guess at what a box of its own costs, not measured.
JOIN :: #config(DRAW_JOIN, 256)

// Boxes that come out never overlap: one for each run of marked tiles in a row of tiles.
// With tiles as wide as the screen and one pixel high it is a mark for each line.
Grid :: struct {
	size:  Point, // of the screen
	tile:  Point, // width and height
	tiles: Point,
	words: int, // for one row of tiles
	marks: []u64, // the lowest bit is the leftmost tile
}

@(require_results)
make_list :: proc "contextless" (size: Point, limit: int, full := Full.Join_Two) -> (t: Tracker, ok: bool) {
	if limit < 1 || limit > MAX_LIST {return}
	return List{size = size, limit = limit, full = full}, true
}

// How many words of memory a grid needs.
grid_words :: proc "contextless" (size, tile: Point) -> int {
	tiles := (size + tile - 1) / tile
	return (tiles.x + 63) / 64 * tiles.y
}

@(require_results)
make_grid :: proc "contextless" (size, tile: Point, memory: []u64) -> (t: Tracker, ok: bool) {
	if tile.x < 1 || tile.y < 1 || len(memory) < grid_words(size, tile) {return}
	g := Grid{size = size, tile = tile, tiles = (size + tile - 1) / tile}
	g.words = (g.tiles.x + 63) / 64
	g.marks = memory[:g.words * g.tiles.y]
	t = g
	unmark_all(&t)
	return t, true
}

unmark_all :: proc "contextless" (t: ^Tracker) {
	switch &f in t {
	case List: f.count = 0
	case Grid: for &w in f.marks {w = 0}
	}
}

mark :: proc "contextless" (t: ^Tracker, box: Box) {
	switch &f in t {
	case List: mark_list(&f, box)
	case Grid: mark_grid(&f, box)
	}
}

// for box in next(&tracker, &at), with `at` 0 at first
next :: proc "contextless" (t: ^Tracker, at: ^int) -> (box: Box, ok: bool) {
	switch &f in t {
	case List:
		if at^ >= f.count {return}
		box = f.boxes[at^]
		at^ += 1
		return box, true
	case Grid:
		return next_run(&f, at)
	}
	return
}

// Joins the new box with the one in the list where that adds the fewest pixels, if it adds few or if the list
// is full and the rule says so. The joined box is larger, so it is treated as a new one again: afterwards no two boxes are left that
// would be cheap to join.
@(private)
mark_list :: proc "contextless" (l: ^List, box: Box) {
	b := common(box, {0, l.size})
	if empty(b) {return}
	for {
		best, fewest := -1, max(int)
		for other, i in l.boxes[:l.count] {
			more := area(around(b, other)) - area(b) - area(other)
			if more < fewest {best, fewest = i, more}
		}
		if best < 0 || (fewest > JOIN && l.count < l.limit) {break}
		if fewest > JOIN && l.full == .One_Box {
			for other in l.boxes[:l.count] {b = around(b, other)}
			l.count = 0
			break
		}
		b = around(b, l.boxes[best])
		l.count -= 1
		l.boxes[best] = l.boxes[l.count]
	}
	l.boxes[l.count] = b
	l.count += 1
}

@(private)
mark_grid :: proc "contextless" (g: ^Grid, box: Box) {
	b := common(box, {0, g.size})
	if empty(b) {return}
	from, last := b.from / g.tile, (b.to - 1) / g.tile
	for y in from.y ..= last.y {
		row := g.marks[y * g.words:][:g.words]
		for w in from.x / 64 ..= last.x / 64 {
			bits := max(u64)
			if w == from.x / 64 {bits &= max(u64) << uint(from.x % 64)}
			if w == last.x / 64 {bits &= max(u64) >> uint(63 - last.x % 64)}
			row[w] |= bits
		}
	}
}

// `at` is the number of the tile to go on from, row by row.
@(private)
next_run :: proc "contextless" (g: ^Grid, at: ^int) -> (box: Box, ok: bool) {
	for y in at^ / g.tiles.x ..< g.tiles.y {
		row := g.marks[y * g.words:][:g.words]
		from := find(row, at^ % g.tiles.x, g.tiles.x, 0)
		if from == g.tiles.x {
			at^ = (y + 1) * g.tiles.x
			continue
		}
		to := find(row, from, g.tiles.x, max(u64))
		at^ = y * g.tiles.x + to
		return common({Point{from, y} * g.tile, Point{to, y + 1} * g.tile}, {0, g.size}), true
	}
	return
}

// The first marked tile from `from` on, or `end`. With all bits in `flip`: the first one that is not marked.
@(private)
find :: proc "contextless" (row: []u64, from, end: int, flip: u64) -> int {
	for at := from; at < end; at = (at / 64 + 1) * 64 {
		bits := (row[at / 64] ~ flip) >> uint(at % 64)
		if bits != 0 {return at + int(intrinsics.count_trailing_zeros(bits))} // past `end` nothing is marked
	}
	return end
}

// The smallest box with both inside.
@(private)
around :: proc "contextless" (a, b: Box) -> Box {
	return {
		{min(a.from.x, b.from.x), min(a.from.y, b.from.y)},
		{max(a.to.x, b.to.x), max(a.to.y, b.to.y)},
	}
}

@(private)
area :: proc "contextless" (b: Box) -> int {return (b.to.x - b.from.x) * (b.to.y - b.from.y)}
