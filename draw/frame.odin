// SPDX-License-Identifier: GPL-2.0-or-later
package draw

import "base:intrinsics"

// The ways to get a frame onto the screen: drawn where, drawn how much, copied how much.
// Only the first four read the screen: half transparent layers are mixed with what is there, and Screen_Moved
// moves the pixels.
Way :: enum {
	Screen_All, // everything on the screen itself
	Screen_Changed, // what changed on the screen itself
	Screen_Moved, // the same, but text that moves up is moved on the screen and not drawn
	Screen_Cells, // the same, but text that moves up is drawn only in the cells where the letter is another one
	Memory_All, // everything in ordinary memory, everything copied
	Memory_Changed, // what changed in ordinary memory, the same copied
	Memory_Moved, // the same, but text that moves up is moved in ordinary memory, everything copied
	Memory_Cells, // the same as Memory_Changed, but text that moves up is drawn as in Screen_Cells
	Memory_Compared, // everything in ordinary memory, copied where it differs from the last frame
	Memory_Changed_Compared, // what changed in ordinary memory, of that copied what differs from the last frame
}

ON_SCREEN :: bit_set[Way]{.Screen_All, .Screen_Changed, .Screen_Moved, .Screen_Cells}
DRAW_ALL :: bit_set[Way]{.Screen_All, .Memory_All, .Memory_Compared} // these need no tracker
MOVE :: bit_set[Way]{.Screen_Moved, .Memory_Moved}
BY_CELLS :: bit_set[Way]{.Screen_Cells, .Memory_Cells}
COMPARE :: bit_set[Way]{.Memory_Compared, .Memory_Changed_Compared}

// With COUNT, after each frame:
// pixels drawn             screen.drawn + back.drawn
// written to the screen    screen.drawn + screen.copied
// moved in memory          back.copied
// really changed           changed
// neither old nor new      watch.between, only for the ways that draw on the screen
Screens :: struct {
	screen:  Surface,
	back:    Surface, // ordinary memory to draw in
	shown:   Surface, // ordinary memory with the last frame, to compare with
	cells:   []u8, // the letter each cell shows
	watch:   Watch,
	changed: int,
}

// Equal pixels in a row that end a stretch to be copied. Fewer are copied with it. A guess, not measured.
GAP :: #config(DRAW_GAP, 16)

// `back` and `shown` need width * height pixels, `seen` as many with COUNT and none without, `cells` one for each
// letter that fits on the screen, also in part. MAX_CELLS is always enough.
@(require_results)
make_screens :: proc "contextless" (screen: Surface, back, shown: []u32, cells: []u8, seen: []bool) -> (o: Screens, ok: bool) {
	pixels, letters := screen.size.x * screen.size.y, (screen.size + CELL - 1) / CELL
	if len(back) < pixels || len(shown) < pixels || len(cells) < letters.x * letters.y {return}
	if COUNT && len(seen) < pixels {return}
	o.screen = screen
	o.back = {pixels = back, size = screen.size, pitch = screen.size.x, shift = screen.shift}
	o.shown = {pixels = shown, size = screen.size, pitch = screen.size.x, shift = screen.shift}
	o.cells, o.watch.seen = cells, seen
	return o, true
}

// The first frame, and the one after changing to another way: each way relies on what it left in memory.
first_frame :: proc "contextless" (s: ^Scene, o: ^Screens) {
	all := whole(&o.screen)
	paint(s, &o.back, all)
	copy_box(&o.screen, &o.back, all)
	copy_box(&o.shown, &o.back, all)
	copy(o.cells, s.letters[:s.columns * s.rows])
}

// Brings the scene onto the screen after a step. `c` is what the step changed.
// The boxes that were drawn are still in the tracker afterwards.
frame :: proc "contextless" (way: Way, s: ^Scene, c: Change, t: ^Tracker, o: ^Screens) {
	when COUNT {
		start_counting(way, s, o)
		defer stop_counting(o)
	}
	all := whole(&o.screen)
	to := &o.screen if way in ON_SCREEN else &o.back
	moves := way in MOVE && c.up > 0
	at := 0
	if way in DRAW_ALL {
		paint(s, to, all)
	} else {
		if moves {move_up(to, c.up)}
		mark_changes(way, s, c, t, o)
		for b in next(t, &at) {paint(s, to, b)}
	}
	if way in ON_SCREEN {return}

	when COUNT {o.changed = different(&o.back, &o.screen)}
	if way in DRAW_ALL || moves {
		copy_to_screen(way, o, all)
	} else {
		at = 0
		for b in next(t, &at) {copy_to_screen(way, o, b)}
	}
}

// Leaves in the tracker what has to be drawn.
mark_changes :: proc "contextless" (way: Way, s: ^Scene, c: Change, t: ^Tracker, o: ^Screens) {
	// What is in front of the letters was moved with them. The box is its place and the one where its copy went.
	with_copy :: proc "contextless" (b: Box, up: int) -> Box {
		return {{b.from.x, intrinsics.saturating_sub(b.from.y, up)}, b.to}
	}
	unmark_all(t)
	if way in MOVE && c.up > 0 {
		mark(t, {{0, s.size.y - c.up}, s.size})
		for l in s.layers[:s.count] {mark(t, with_copy(l.box, c.up))}
		for b in c.boxes {mark(t, with_copy(b, c.up))}
		return
	}
	for b in c.boxes {mark(t, b)}
	if way in BY_CELLS {
		for &shows, i in o.cells[:s.columns * s.rows] {
			if shows == s.letters[i] {continue}
			shows = s.letters[i]
			mark(t, cell(s, i))
		}
	} else if c.up > 0 {
		mark(t, {0, s.size})
	}
}

@(private)
copy_to_screen :: proc "contextless" (way: Way, o: ^Screens, box: Box) {
	if way not_in COMPARE {
		copy_box(&o.screen, &o.back, box)
		return
	}
	for y in box.from.y ..< box.to.y {
		new, old := line(&o.back, y, 0, box.to.x), line(&o.shown, y, 0, box.to.x)
		x := first_difference(new, old, box.from.x)
		for x < len(new) {
			from, to := x, x + 1
			for x = to; x < len(new) && x - to < GAP; x += 1 {
				if new[x] != old[x] {to = x + 1}
			}
			copy_box(&o.screen, &o.back, {{from, y}, {to, y + 1}})
			copy_box(&o.shown, &o.back, {{from, y}, {to, y + 1}})
			x = first_difference(new, old, x)
		}
	}
}

// Two pixels at a time: most of a frame is equal to the last one.
@(private)
first_difference :: proc "contextless" (a, b: []u32, from: int) -> int {
	two :: #force_inline proc "contextless" (s: []u32, at: int) -> u64 {
		return intrinsics.unaligned_load((^u64)(raw_data(s[at:][:2])))
	}
	at := from
	for at + 1 < len(a) && two(a, at) == two(b, at) {at += 2}
	if at < len(a) && a[at] == b[at] {at += 1}
	return at
}

// The new frame is drawn into ordinary memory first, which a way that draws on the screen leaves alone.
@(private)
start_counting :: proc "contextless" (way: Way, s: ^Scene, o: ^Screens) {
	o.watch.between = 0
	if way in ON_SCREEN {
		paint(s, &o.back, whole(&o.back))
		o.changed = different(&o.back, &o.screen)
		for &v in o.watch.seen {v = false}
		o.watch.old, o.watch.new = &o.shown, &o.back
		o.screen.watch = &o.watch
	}
	for surface in ([3]^Surface{&o.screen, &o.back, &o.shown}) {surface.drawn, surface.copied = 0, 0}
}

@(private)
stop_counting :: proc "contextless" (o: ^Screens) {
	if o.screen.watch == nil {return}
	o.screen.watch = nil
	copy_box(&o.shown, &o.back, whole(&o.back))
}

// Only with COUNT, as it reads the screen.
@(private)
different :: proc "contextless" (a, b: ^Surface) -> (n: int) {
	for y in 0 ..< a.size.y {
		other := line(b, y, 0, b.size.x)
		for v, x in line(a, y, 0, a.size.x) {if v != other[x] {n += 1}}
	}
	return
}
