// SPDX-License-Identifier: GPL-2.0-or-later
package draw

import "base:intrinsics"

// The ways to get a frame onto the screen: drawn where, drawn how much, copied how much.
Way :: enum {
	Screen_All, // everything on the screen itself
	Screen_Changed, // what changed on the screen itself
	Memory_All, // everything in ordinary memory, everything copied
	Memory_Changed, // what changed in ordinary memory, the same copied
	Memory_Compared, // everything in ordinary memory, copied where it differs from the last frame
	Memory_Moved, // like Memory_Changed, but a picture that moves up is moved in ordinary memory and not drawn
}

// With COUNT, after each frame:
// pixels drawn            screen.drawn + back.drawn
// written to the screen   screen.drawn + screen.copied
// moved in memory         back.copied
// neither old nor new     watch.between, only for the ways that draw on the screen
Screens :: struct {
	screen: Surface,
	back:   Surface, // ordinary memory to draw in
	shown:  Surface, // ordinary memory with the last frame, to compare with
	watch:  Watch,
}

// Equal pixels in a row that end a stretch to be copied. Fewer are copied with it. A guess, not measured.
GAP :: 16

// `back` and `shown` need width * height pixels, `seen` as many with COUNT and none without.
@(require_results)
make_screens :: proc "contextless" (screen: Surface, back, shown: []u32, seen: []bool) -> (o: Screens, ok: bool) {
	pixels := screen.size.x * screen.size.y
	if len(back) < pixels || len(shown) < pixels || (COUNT && len(seen) < pixels) {return}
	o.screen = screen
	o.back = {pixels = back, size = screen.size, pitch = screen.size.x, shift = screen.shift}
	o.shown = {pixels = shown, size = screen.size, pitch = screen.size.x, shift = screen.shift}
	o.watch.seen = seen
	return o, true
}

// The first frame, and the one after changing to another way: each way relies on what it left in memory.
first_frame :: proc "contextless" (s: ^Scene, o: ^Screens) {
	all := whole(&o.screen)
	paint(s, &o.back, all)
	copy_box(&o.screen, &o.back, all)
	copy_box(&o.shown, &o.back, all)
}

// Brings the scene onto the screen after a step. `c` is what the step changed.
// `t` is only used by the ways that draw what changed. The boxes they drew are still in it afterwards.
frame :: proc "contextless" (way: Way, s: ^Scene, c: Change, t: ^Tracker, o: ^Screens) {
	when COUNT {
		start_counting(way, s, o)
		defer stop_counting(o)
	}
	all := whole(&o.screen)
	at := 0
	switch way {
	case .Screen_All:
		paint(s, &o.screen, all)
	case .Screen_Changed:
		mark_only(t, c.boxes)
		for b in next(t, &at) {paint(s, &o.screen, b)}
	case .Memory_All:
		paint(s, &o.back, all)
		copy_box(&o.screen, &o.back, all)
	case .Memory_Changed, .Memory_Moved:
		moved := way == .Memory_Moved && c.up > 0
		if moved {move_up(&o.back, c.up)}
		mark_only(t, c.rest if moved else c.boxes)
		for b in next(t, &at) {paint(s, &o.back, b)}
		if moved {
			copy_box(&o.screen, &o.back, all)
			return
		}
		at = 0
		for b in next(t, &at) {copy_box(&o.screen, &o.back, b)}
	case .Memory_Compared:
		paint(s, &o.back, all)
		copy_different(o)
	}
}

@(private)
copy_different :: proc "contextless" (o: ^Screens) {
	for y in 0 ..< o.back.size.y {
		new, old := line(&o.back, y, 0, o.back.size.x), line(&o.shown, y, 0, o.back.size.x)
		x := first_difference(new, old, 0)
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

// A way that draws on the screen leaves the memory alone, so the old and the new frame can be kept there.
@(private)
start_counting :: proc "contextless" (way: Way, s: ^Scene, o: ^Screens) {
	o.watch.between = 0
	if way == .Screen_All || way == .Screen_Changed {
		paint(s, &o.back, whole(&o.back))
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
