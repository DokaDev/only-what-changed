// SPDX-License-Identifier: GPL-2.0-or-later
package tests

import "../draw"
import "core:log"
import "core:slice"
import "core:testing"

// One screen with everything around it, and the slow drawing to compare with.
Run :: struct {
	t:                    ^testing.T,
	way:                  draw.Way,
	form:                 Form,
	scene:                ^draw.Scene,
	letters:              ^Slow_Font,
	canvas, back, shown:  Canvas, // with their patterns. draw gets its own copy of the surfaces
	screens:              draw.Screens,
	tracker:              draw.Tracker,
	old:                  []u32,
	letters_before:       []u8,
}

start_run :: proc(t: ^testing.T, r: ^Random, way: draw.Way, form: Form, scene: ^draw.Scene, letters: ^Slow_Font) -> (run: Run, ok: bool) {
	size, order := scene.size, ORDERS[between(r, 0, len(ORDERS) - 1)]
	run = {t = t, way = way, form = form, scene = scene, letters = letters}
	run.canvas = make_canvas(t, size, size.x + max(between(r, -3, 9), 0), order)
	run.back, run.shown = make_canvas(t, size, size.x, order), make_canvas(t, size, size.x, order)
	seen: []bool
	when draw.COUNT {seen = make([]bool, size.x * size.y)}
	cells := make([]u8, scene.columns * scene.rows)
	run.screens, ok = draw.make_screens(run.canvas.s, run.back.pixels, run.shown.pixels, cells, seen)
	run.tracker = make_tracker(t, size, form)
	draw.first_frame(scene, &run.screens)
	run.old = slow_frame(scene, letters, order)
	run.letters_before = slice.clone(scene.letters[:len(cells)])
	p, wrong := first_wrong(&run.canvas, run.old)
	ok &&= testing.expectf(t, !wrong, "first frame: pixel %v", p)
	return
}

// The scene has made a step already. Brings it onto the screen and checks everything.
check_frame :: proc(run: ^Run, change: draw.Change, name: string, number, frame: int) -> bool {
	defer copy(run.letters_before, run.scene.letters[:len(run.letters_before)])
	draw.frame(run.way, run.scene, change, &run.tracker, &run.screens)
	new := slow_frame(run.scene, run.letters, run.canvas.order)
	defer run.old = new
	p, wrong := first_wrong(&run.canvas, new)
	marks := run.way in draw.DRAW_ALL || right_marks(run, change)
	outside := max(damaged(&run.canvas), damaged(&run.back), damaged(&run.shown))
	counted := !draw.COUNT || right_counts(run, change, new)
	if !wrong && outside == -1 && counted && marks {return true}
	return testing.expectf(run.t, false, "%s %d frame %d: %v %v %v size %v pitch %d order %v: pixel %v wrong %v, memory %d damaged, counts right %v, marks right %v",
		name, number, frame, run.scene.picture, run.way, run.form, run.canvas.size, run.canvas.pitch, run.canvas.order, p, wrong, outside, counted, marks)
}

// The tracker holds what this way has to draw in this frame, no more.
right_marks :: proc(run: ^Run, change: draw.Change) -> bool {
	fresh, size := make_tracker(run.t, run.scene.size, run.form), run.scene.size
	switch {
	case change.up > 0 && run.way in draw.MOVE:
		draw.mark(&fresh, {{0, size.y - change.up}, size})
		for l in run.scene.layers[:run.scene.count] {
			draw.mark(&fresh, {{l.box.from.x, max(l.box.from.y, -5000) - change.up}, l.box.to})
		}
		for b in change.boxes {draw.mark(&fresh, {{b.from.x, max(b.from.y, -5000) - change.up}, b.to})}
	case run.way in draw.BY_CELLS:
		for b in change.boxes {draw.mark(&fresh, b)}
		for letter, i in run.letters_before {
			at := Point{i % run.scene.columns * 8, i / run.scene.columns * 16}
			if letter != run.scene.letters[i] {draw.mark(&fresh, {at, at + {8, 16}})}
		}
	case:
		for b in change.boxes {draw.mark(&fresh, b)}
		if change.up > 0 {draw.mark(&fresh, {0, size})}
	}
	return slice.equal(boxes_of(&fresh), boxes_of(&run.tracker))
}

right_counts :: proc(run: ^Run, change: draw.Change, new: []u32) -> bool {
	o, size, order := &run.screens, run.canvas.size, run.canvas.order
	direct, moves := run.way in draw.ON_SCREEN, run.way in draw.MOVE && change.up > 0
	all := []Box{{0, size}}
	clips := all if run.way in draw.DRAW_ALL else boxes_of(&run.tracker)

	drawn, copied, changed, neither := 0, 0, 0, 0
	way: [dynamic]Colour
	for v, i in new {
		p := Point{i % size.x, i / size.x}
		slow_colours(run.scene, run.letters, p, &way)
		times := 0
		for b in clips {times += int(inside(b, p))}
		drawn += times * len(way)
		changed += int(v != run.old[i])
		between := false
		if times > 0 {
			for c in way {between ||= value_of(order, c) != v && value_of(order, c) != run.old[i]}
		}
		if moves && p.y + change.up < size.y {
			copy_of := run.old[i + change.up * size.x]
			between ||= copy_of != v && copy_of != run.old[i]
		}
		neither += int(between)
	}

	// What is copied. Comparing brings the last frame up to date, so a second box finds no difference there.
	shown := slice.clone(run.old)
	for b in (all if moves else clips) {
		if run.way not_in draw.COMPARE {
			copied += (b.to.x - b.from.x) * (b.to.y - b.from.y)
			continue
		}
		for y in b.from.y ..< b.to.y {
			last := -10000 // where the last different pixel was
			for x in b.from.x ..< b.to.x {
				i := y * size.x + x
				if shown[i] == new[i] {continue}
				copied += 1 if x - last > draw.GAP else x - last
				last = x
				shown[i] = new[i]
			}
		}
	}
	moved := size.x * max(size.y - change.up, 0) if moves else 0
	ok := o.changed == changed && o.watch.between == (neither if direct else 0)
	ok &&= o.screen.drawn == (drawn if direct else 0) && o.back.drawn == (0 if direct else drawn)
	ok &&= o.screen.copied == (moved if direct else copied) && o.back.copied == (0 if direct else moved)
	if !ok {
		log.errorf("model: drawn %d copied %d moved %d changed %d neither %d. counted: screen %d %d, back %d %d, changed %d neither %d",
			drawn, copied, moved, changed, neither, o.screen.drawn, o.screen.copied, o.back.drawn, o.back.copied, o.changed, o.watch.between)
	}
	return ok
}

@(test)
screens_with_too_little_memory :: proc(t: ^testing.T) {
	memory: [100]u32
	seen: [100]bool
	s, made := draw.make_surface(memory[:], {7, 10}, 10, {0xff0000, 0xff00, 0xff})
	testing.expect(t, made)
	cells: [1]u8
	try :: proc(t: ^testing.T, s: draw.Surface, back, shown: []u32, cells: []u8, seen: []bool, want: bool, loc := #caller_location) {
		_, ok := draw.make_screens(s, back, shown, cells, seen)
		testing.expect_value(t, ok, want, loc)
	}
	try(t, s, memory[:70], memory[:70], cells[:], seen[:70], true)
	try(t, s, memory[:69], memory[:70], cells[:], seen[:70], false)
	try(t, s, memory[:70], memory[:69], cells[:], seen[:70], false)
	try(t, s, memory[:70], memory[:70], cells[:0], seen[:70], false)
	try(t, s, memory[:70], memory[:70], cells[:], seen[:69], !draw.COUNT)
}

// Every way with every form, every picture and every size.
every_combination :: proc(t: ^testing.T, picture: draw.Picture) {
	scene, font, letters := new(draw.Scene), new(draw.Font), slow_font()
	defer {free(scene); free(font); free(letters)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator
	number := 0
	for way in draw.Way {
		for form, i in FORMS {
			if i > 0 && way in draw.DRAW_ALL {break} // these ask for no form
			for size in SIZES {
				defer free_all(context.temp_allocator)
				number += 1
				r := random_for(SEED + u64(picture) * 1000 + u64(number))
				lines := 1 if one_in(&r, 2) else between(&r, 2, 6)
				ok := draw.start(scene, picture, size, between(&r, 1, 40), next(&r), font, lines, one_in(&r, 2))
				run: Run
				if ok {run, ok = start_run(t, &r, way, form, scene, letters)}
				if !testing.expectf(t, ok, "%v %d: no start", picture, number) {return}
				for frame in 1 ..= 5 {
					if !check_frame(&run, draw.step(scene), "combination", number, frame) {return}
				}
			}
		}
	}
}

@(test)
typing :: proc(t: ^testing.T) {every_combination(t, .Typing)}
@(test)
moving_box :: proc(t: ^testing.T) {every_combination(t, .Moving_Box)}
@(test)
two_corners :: proc(t: ^testing.T) {every_combination(t, .Two_Corners)}
@(test)
many :: proc(t: ^testing.T) {every_combination(t, .Many)}
@(test)
text_up :: proc(t: ^testing.T) {every_combination(t, .Text_Up)}
@(test)
everything :: proc(t: ^testing.T) {every_combination(t, .Everything)}

// Sizes as real screens have them, few because the slow drawing takes its time.
@(test)
large_screens :: proc(t: ^testing.T) {
	scene, font, letters := new(draw.Scene), new(draw.Font), slow_font()
	defer {free(scene); free(font); free(letters)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator
	for way in draw.Way {
		number := int(way)
		defer free_all(context.temp_allocator)
		r := random_for(SEED + u64(number))
		size := draw.MAX_SIZE if way == .Memory_Changed else Point{1366, 768}
		// Each way with another picture, those for text that moves with that.
		picture := draw.Picture.Text_Up if way in (draw.MOVE + draw.BY_CELLS) else draw.Picture(number % 4)
		ok := draw.start(scene, picture, size, 20, next(&r), font, 5, true)
		run: Run
		if ok {run, ok = start_run(t, &r, way, FORMS[number % len(FORMS)], scene, letters)}
		if !testing.expectf(t, ok, "large %d: no start", number) {return}
		for frame in 1 ..= 2 {
			if !check_frame(&run, draw.step(scene), "large", number, frame) {return}
		}
	}
}

// Scenes that no picture has: layers at any place, one over the other, changed at random. Some runs are long.
@(test)
random_changes :: proc(t: ^testing.T) {
	log.infof("seed %d", SEED)
	scene, font, letters := new(draw.Scene), new(draw.Font), slow_font()
	defer {free(scene); free(font); free(letters)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator
	changes: [100]Box
	for number in 0 ..< 1500 {
		defer free_all(context.temp_allocator)
		r := random_for(SEED + u64(number))
		size, words := any_size(&r), one_in(&r, 2)
		ok := draw.start(scene, .Typing, size, 0, next(&r), font, words = words)
		scene.count = between(&r, 0, 12)
		for &l in scene.layers[:scene.count] {l = any_layer(&r, size)}
		run: Run
		if ok {run, ok = start_run(t, &r, draw.Way(between(&r, 0, len(draw.Way) - 1)), any_form(&r), scene, letters)}
		if !testing.expectf(t, ok, "random %d: no start", number) {return}

		cells := scene.columns * scene.rows
		for frame in 1 ..= (200 if number % 100 == 0 else 6) {
			change: draw.Change
			if one_in(&r, 4) {
				new_ones := min(between(&r, 1, 6), scene.rows) * scene.columns
				change.up = new_ones / scene.columns * 16
				copy(scene.letters[:cells - new_ones], scene.letters[new_ones:cells])
				for &l in scene.letters[cells - new_ones:cells] {l = any_letter(&r, words)}
			}
			n := 0
			for _ in 0 ..< between(&r, 0, 6) {
				if scene.count > 0 && one_in(&r, 2) {
					l := &scene.layers[between(&r, 0, scene.count - 1)]
					changes[n] = l.box
					l^ = any_layer(&r, size)
					changes[n + 1] = l.box
					n += 2
				} else {
					i := between(&r, 0, cells - 1)
					scene.letters[i] = any_letter(&r, words)
					at := Point{i % scene.columns * 8, i / scene.columns * 16}
					changes[n] = {at, at + {8, 16}}
					n += 1
				}
			}
			change.boxes = changes[:n]
			if !check_frame(&run, change, "random", number, frame) {return}
		}
	}
}

any_letter :: proc(r: ^Random, words: bool) -> u8 {
	if words {return ' ' if one_in(r, 3) else u8(between(r, 'a', 'e'))}
	return u8(next(r) >> 13)
}

any_layer :: proc(r: ^Random, size: Point) -> draw.Layer {
	return {any_box(r, size), colour(r), 255 if one_in(r, 3) else u8(next(r) >> 17)}
}
