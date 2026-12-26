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
}

start_run :: proc(t: ^testing.T, r: ^Random, way: draw.Way, form: Form, scene: ^draw.Scene, letters: ^Slow_Font) -> (run: Run, ok: bool) {
	size, order := scene.size, ORDERS[between(r, 0, len(ORDERS) - 1)]
	run = {t = t, way = way, form = form, scene = scene, letters = letters}
	run.canvas = make_canvas(t, size, size.x + max(between(r, -3, 9), 0), order)
	run.back, run.shown = make_canvas(t, size, size.x, order), make_canvas(t, size, size.x, order)
	seen: []bool
	when draw.COUNT {seen = make([]bool, size.x * size.y)}
	run.screens, ok = draw.make_screens(run.canvas.s, run.back.pixels, run.shown.pixels, seen)
	run.tracker = make_tracker(t, size, form)
	draw.first_frame(scene, &run.screens)
	run.old = slow_frame(scene, letters, order)
	p, wrong := first_wrong(&run.canvas, run.old)
	ok &&= testing.expectf(t, !wrong, "first frame: pixel %v", p)
	return
}

// The scene has made a step already. Brings it onto the screen and checks everything.
check_frame :: proc(run: ^Run, change: draw.Change, name: string, number, frame: int) -> bool {
	draw.frame(run.way, run.scene, change, &run.tracker, &run.screens)
	new := slow_frame(run.scene, run.letters, run.canvas.order)
	defer run.old = new
	p, wrong := first_wrong(&run.canvas, new)
	// The tracker holds the changes of this frame, no more.
	marks := true
	if run.way == .Screen_Changed || run.way == .Memory_Changed || run.way == .Memory_Moved {
		fresh := make_tracker(run.t, run.scene.size, run.form)
		for b in (change.rest if run.way == .Memory_Moved && change.up > 0 else change.boxes) {draw.mark(&fresh, b)}
		marks = slice.equal(boxes_of(&fresh), boxes_of(&run.tracker))
	}
	outside := max(damaged(&run.canvas), damaged(&run.back), damaged(&run.shown))
	counted := !draw.COUNT || right_counts(run, change, new)
	if !wrong && outside == -1 && counted && marks {return true}
	return testing.expectf(run.t, false, "%s %d frame %d: %v %v %v size %v pitch %d order %v: pixel %v wrong %v, memory %d damaged, counts right %v, marks right %v",
		name, number, frame, run.scene.picture, run.way, run.form, run.canvas.size, run.canvas.pitch, run.canvas.order, p, wrong, outside, counted, marks)
}

right_counts :: proc(run: ^Run, change: draw.Change, new: []u32) -> bool {
	o, size := &run.screens, run.canvas.size
	all := []Box{{0, size}}
	boxes := boxes_of(&run.tracker)
	moved := run.way == .Memory_Moved && change.up > 0
	direct, clips := false, all
	switch run.way {
	case .Screen_All: direct = true
	case .Screen_Changed: direct, clips = true, boxes
	case .Memory_All, .Memory_Compared:
	case .Memory_Changed, .Memory_Moved: clips = boxes
	}
	copies := all if moved else clips

	drawn, copied, neither, different := 0, 0, 0, 0
	way: [dynamic]Colour
	last := -1000 // where the last different pixel was, as a number of a pixel
	for v, i in new {
		p := Point{i % size.x, i / size.x}
		if p.x == 0 {last = -1000}
		slow_colours(run.scene, run.letters, p, &way)
		times := 0
		for b in clips {times += int(inside(b, p))}
		drawn += times * len(way)
		for b in copies {copied += int(inside(b, p))}
		if times > 0 {
			for c in way {
				if value := value_of(run.canvas.order, c); value != v && value != run.old[i] {
					neither += 1
					break
				}
			}
		}
		if v != run.old[i] {
			different += 1 if i - last > draw.GAP else i - last
			last = i
		}
	}
	if run.way == .Memory_Compared {copied = different}
	ok := o.watch.between == (neither if direct else 0)
	ok &&= o.screen.drawn == (drawn if direct else 0) && o.back.drawn == (0 if direct else drawn)
	ok &&= o.screen.copied == (0 if direct else copied)
	ok &&= o.back.copied == (size.x * max(size.y - change.up, 0) if moved else 0)
	if !ok {
		log.errorf("model: drawn %d copied %d neither %d. counted: screen %d %d, back %d %d, neither %d", drawn, copied, neither,
			o.screen.drawn, o.screen.copied, o.back.drawn, o.back.copied, o.watch.between)
	}
	return ok
}

@(test)
screens_with_too_little_memory :: proc(t: ^testing.T) {
	memory: [100]u32
	seen: [100]bool
	s, made := draw.make_surface(memory[:], {7, 10}, 10, {0xff0000, 0xff00, 0xff})
	testing.expect(t, made)
	try :: proc(t: ^testing.T, s: draw.Surface, back, shown: []u32, seen: []bool, want: bool, loc := #caller_location) {
		_, ok := draw.make_screens(s, back, shown, seen)
		testing.expect_value(t, ok, want, loc)
	}
	try(t, s, memory[:70], memory[:70], seen[:70], true)
	try(t, s, memory[:69], memory[:70], seen[:70], false)
	try(t, s, memory[:70], memory[:69], seen[:70], false)
	try(t, s, memory[:70], memory[:70], seen[:69], !draw.COUNT)
}

// Every way with every form, every picture and every size.
every_combination :: proc(t: ^testing.T, picture: draw.Picture) {
	scene, font, letters := new(draw.Scene), new(draw.Font), slow_font()
	defer {free(scene); free(font); free(letters)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator
	number := 0
	for way in draw.Way {
		for form in FORMS {
			for size in SIZES {
				defer free_all(context.temp_allocator)
				number += 1
				r := random_for(SEED + u64(picture) * 1000 + u64(number))
				ok := draw.start(scene, picture, size, between(&r, 1, 40), next(&r), font)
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
		// Each way with another picture, the moving one with the picture that moves.
		picture := draw.Picture.Text_Up if way == .Memory_Moved else draw.Picture(number % 4)
		ok := draw.start(scene, picture, size, 20, next(&r), font)
		run: Run
		if ok {run, ok = start_run(t, &r, way, FORMS[2 + number], scene, letters)}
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
		size := any_size(&r)
		ok := draw.start(scene, .Typing, size, 0, next(&r), font)
		scene.count = between(&r, 0, 12)
		for &l in scene.layers[:scene.count] {l = any_layer(&r, size)}
		run: Run
		if ok {run, ok = start_run(t, &r, draw.Way(between(&r, 0, len(draw.Way) - 1)), any_form(&r), scene, letters)}
		if !testing.expectf(t, ok, "random %d: no start", number) {return}

		all := [1]Box{{0, size}}
		for frame in 1 ..= (200 if number % 100 == 0 else 6) {
			n := 0
			change: draw.Change
			for _ in 0 ..< between(&r, 0, 6) {
				if scene.count > 0 && one_in(&r, 2) {
					l := &scene.layers[between(&r, 0, scene.count - 1)]
					changes[n] = l.box
					l^ = any_layer(&r, size)
					changes[n + 1] = l.box
					n += 2
				} else {
					i := between(&r, 0, scene.columns * scene.rows - 1)
					scene.letters[i] = u8(next(&r) >> 13)
					at := Point{i % scene.columns * 8, i / scene.columns * 16}
					changes[n] = {at, at + {8, 16}}
					n += 1
				}
			}
			change.boxes = changes[:n]
			if one_in(&r, 5) {
				// All letters one line up, on top of what changed already.
				count := scene.columns * scene.rows
				copy(scene.letters[:count], scene.letters[scene.columns:count])
				for i in count - scene.columns ..< count {scene.letters[i] = u8(next(&r) >> 13)}
				change.up = 16
				for &b in changes[:n] {
					// A letter that changed is one line higher now, a layer is not: both places.
					b = {{max(b.from.x, 0), max(b.from.y, 0) - 16}, {b.to.x, b.to.y}}
				}
				changes[n] = {{0, size.y - 16}, size}
				n += 1
				for l in scene.layers[:scene.count] {
					changes[n] = {{l.box.from.x, max(l.box.from.y, 0) - 16}, l.box.to}
					n += 1
				}
				change.rest = changes[:n]
				change.boxes = all[:]
			}
			if !check_frame(&run, change, "random", number, frame) {return}
		}
	}
}

any_layer :: proc(r: ^Random, size: Point) -> draw.Layer {
	return {any_box(r, size), colour(r), 255 if one_in(r, 3) else u8(next(r) >> 17)}
}
