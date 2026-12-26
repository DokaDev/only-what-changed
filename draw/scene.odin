// SPDX-License-Identifier: GPL-2.0-or-later
package draw

Picture :: enum {
	Typing, // one character
	Moving_Box, // a box, its old and its new place
	Two_Corners, // a small box in two opposite corners
	Many, // small boxes, each at another random place in every frame
	Text_Up, // a screen full of text moves up by one line or more
	Everything, // every pixel
}

MAX_SIZE :: Point{3840, 2160}
MAX_CELLS :: (MAX_SIZE.x / 8) * (MAX_SIZE.y / 16) // places for letters
MAX_COUNT :: 4096 // boxes of `Many`
SMALL :: 16 // width and height of the boxes of `Two_Corners` and `Many`

Layer :: struct {
	box:    Box,
	colour: Colour,
	amount: u8, // 255 hides what is behind it
}

// All that is needed to draw any part of a frame. From back to front: background, letters, layers.
// Half a megabyte, so it does not belong on a stack.
Scene :: struct {
	picture:          Picture,
	size:             Point,
	font:             ^Font,
	background, ink:  Colour,
	columns, rows:    int, // of letters. The last ones may be cut off by the edge
	letters:          [MAX_CELLS]u8,
	words:            bool, // the kind of text
	lines:            int, // Text_Up: how many come new with each frame
	layers:           [1 + MAX_COUNT]Layer, // the first one is a panel that stays
	count:            int, // of layers
	random:           u64,
	cursor:           int, // Typing: the letter that is next
	speed:            Point, // Moving_Box
	changes:          [2 * MAX_COUNT]Box,
}

// What a step changed. The boxes belong to the scene and hold until the next step.
Change :: struct {
	up:    int, // all letters moved up by this many pixels, new ones came in below. Layers stay where they are
	boxes: []Box, // together they cover every pixel that changed for another reason
}

// The first frame. `count` is only used by `Many`, `lines` only by `Text_Up`. Letters are random in every cell,
// or with `words` in lines of different length with blanks in between. Fails if a number is out of range.
@(require_results)
start :: proc "contextless" (
	s: ^Scene, picture: Picture, size: Point, count: int, seed: u64, font: ^Font, lines := 1, words := false,
) -> (ok: bool) {
	if size.x <= 0 || size.y <= 0 || size.x > MAX_SIZE.x || size.y > MAX_SIZE.y {return}
	if picture == .Many && (count < 0 || count > MAX_COUNT) {return}
	if lines < 1 || lines > MAX_SIZE.y / CELL.y {return}
	s.picture, s.size, s.font, s.random = picture, size, font, seed
	s.lines, s.words = lines, words
	s.background, s.ink = {16, 24, 40}, {200, 210, 220}
	s.columns = (size.x + CELL.x - 1) / CELL.x
	s.rows = (size.y + CELL.y - 1) / CELL.y
	for row in 0 ..< s.rows {new_line(s, row)}

	s.layers[0] = {{size / 2, size / 2 + size / 4 + 1}, {40, 120, 240}, 128}
	s.count = 1
	switch picture {
	case .Typing:
		s.cursor = below(s, s.columns * s.rows)
	case .Moving_Box:
		at := Point{below(s, size.x), below(s, size.y)}
		s.speed = {1 + below(s, 16), 1 + below(s, 16)}
		add_layer(s, {at, at + size / 8 + 1}, 160)
	case .Two_Corners:
		add_layer(s, {0, SMALL}, 255)
		add_layer(s, {size - SMALL, size}, 255)
	case .Many:
		for i in 0 ..< count {add_layer(s, any_small_box(s), 255 if i % 2 == 0 else 128)}
	case .Text_Up, .Everything:
	}
	return true
}

// The next frame.
step :: proc "contextless" (s: ^Scene) -> (c: Change) {
	n := 0
	switch s.picture {
	case .Typing:
		s.letters[s.cursor] = any_letter(s)
		changed(s, &n, cell(s, s.cursor))
		s.cursor = (s.cursor + 1) % (s.columns * s.rows)
	case .Moving_Box:
		l := &s.layers[1]
		changed(s, &n, l.box)
		// Turns round when half of it is outside.
		half := (l.box.to - l.box.from) / 2
		for &v, i in s.speed {
			if l.box.from[i] + half[i] < 0 {v = abs(v)}
			if l.box.from[i] + half[i] >= s.size[i] {v = -abs(v)}
		}
		l.box = {l.box.from + s.speed, l.box.to + s.speed}
		changed(s, &n, l.box)
	case .Two_Corners:
		for &l in s.layers[1:3] {
			l.colour = another_colour(s, l.colour)
			changed(s, &n, l.box)
		}
	case .Many:
		for &l in s.layers[1:s.count] {
			changed(s, &n, l.box)
			l.box = any_small_box(s)
			changed(s, &n, l.box)
		}
	case .Text_Up:
		stay := max(s.rows - s.lines, 0)
		copy(s.letters[:stay * s.columns], s.letters[(s.rows - stay) * s.columns:])
		for row in stay ..< s.rows {new_line(s, row)}
		c.up = s.lines * CELL.y
	case .Everything:
		s.background = another_colour(s, s.background)
		s.ink = another_colour(s, s.ink)
		changed(s, &n, {0, s.size})
	}
	c.boxes = s.changes[:n]
	return
}

// Draws what the box shows of the scene, from the background up. Twice gives the same as once.
paint :: proc "contextless" (s: ^Scene, to: ^Surface, clip: Box) {
	b := common(clip, {0, s.size})
	if empty(b) {return}
	fill(to, b, b, s.background)
	for row in b.from.y / CELL.y ..= (b.to.y - 1) / CELL.y {
		text(to, b, {0, row * CELL.y}, s.letters[row * s.columns:][:s.columns], s.font, s.ink)
	}
	for l in s.layers[:s.count] {
		if l.amount == 255 {fill(to, b, l.box, l.colour)} else {blend(to, b, l.box, l.colour, l.amount)}
	}
}

// The place of a letter.
@(private)
cell :: proc "contextless" (s: ^Scene, letter: int) -> Box {
	at := Point{letter % s.columns, letter / s.columns} * CELL
	return {at, at + CELL}
}

@(private)
new_line :: proc "contextless" (s: ^Scene, row: int) {
	line := s.letters[row * s.columns:][:s.columns]
	if !s.words {
		for &l in line {l = any_letter(s)}
		return
	}
	// One in eight is empty. Letters from a to z, every sixth a blank.
	length := 0 if below(s, 8) == 0 else 1 + below(s, s.columns)
	for &l, i in line {l = u8('a' + below(s, 26)) if i < length && below(s, 6) > 0 else ' '}
}

@(private)
changed :: proc "contextless" (s: ^Scene, n: ^int, box: Box) {
	s.changes[n^] = box
	n^ += 1
}

@(private)
add_layer :: proc "contextless" (s: ^Scene, box: Box, amount: u8) {
	s.layers[s.count] = {box, another_colour(s, {}), amount}
	s.count += 1
}

@(private)
any_small_box :: proc "contextless" (s: ^Scene) -> Box {
	at := Point{below(s, s.size.x), below(s, s.size.y)} - SMALL / 2
	return {at, at + SMALL}
}

@(private)
any_letter :: proc "contextless" (s: ^Scene) -> u8 {return u8('!' + below(s, 94))}

// Far enough from the old one in each part to be another colour behind a half transparent layer as well.
@(private)
another_colour :: proc "contextless" (s: ^Scene, old: Colour) -> Colour {
	return old + {u8(64 + below(s, 128)), u8(64 + below(s, 128)), u8(64 + below(s, 128))}
}

@(private)
below :: proc "contextless" (s: ^Scene, n: int) -> int {
	s.random += 0x9e3779b97f4a7c15
	v := s.random
	v = (v ~ v >> 30) * 0xbf58476d1ce4e5b9
	v = (v ~ v >> 27) * 0x94d049bb133111eb
	return int((v ~ v >> 31) % u64(n))
}
