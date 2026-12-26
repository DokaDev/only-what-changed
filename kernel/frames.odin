// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "../draw"
import "base:intrinsics"

WAY_NAMES := [draw.Way]string {
	.Screen_All              = "screen-all",
	.Screen_Changed          = "screen-changed",
	.Screen_Moved            = "screen-moved",
	.Screen_Cells            = "screen-cells",
	.Memory_All              = "memory-all",
	.Memory_Changed          = "memory-changed",
	.Memory_Moved            = "memory-moved",
	.Memory_Cells            = "memory-cells",
	.Memory_Compared         = "memory-compared",
	.Memory_Changed_Compared = "memory-changed-compared",
}

Picture :: struct {
	name:         string,
	kind:         draw.Picture,
	count, lines: int, // boxes of Many, new lines of Text_Up
	words:        bool,
}
PICTURES := [?]Picture {
	{"typing", .Typing, 0, 1, false},
	{"moving-box", .Moving_Box, 0, 1, false},
	{"two-corners", .Two_Corners, 0, 1, false},
	{"many-1", .Many, 1, 1, false},
	{"many-10", .Many, 10, 1, false},
	MANY_100,
	{"many-200", .Many, 200, 1, false},
	{"many-300", .Many, 300, 1, false},
	{"many-500", .Many, 500, 1, false},
	{"many-1000", .Many, 1000, 1, false},
	{"many-4000", .Many, 4000, 1, false},
	TEXT_UP,
	{"text-up-5", .Text_Up, 0, 5, false},
	{"words-up-1", .Text_Up, 0, 1, true},
	{"words-up-5", .Text_Up, 0, 5, true},
	{"everything", .Everything, 0, 1, false},
}
#assert(len(draw.Picture) == 6)
MANY_100 :: Picture{"many-100", .Many, 100, 1, false}
TEXT_UP :: Picture{"text-up-1", .Text_Up, 0, 1, false}

// Without a tile it is a list.
Form :: struct {
	name:  string,
	limit: int,
	full:  draw.Full,
	tile:  draw.Point,
}
FORMS := [?]Form {
	{"one-box", 1, .One_Box, 0},
	{"list-20", 20, .Join_Two, 0},
	{"list-20-or-one", 20, .One_Box, 0},
	{"list-64", 64, .Join_Two, 0},
	GRID_16,
	{"grid-64", 0, .Join_Two, 64},
	{"lines", 0, .Join_Two, {draw.MAX_SIZE.x, 1}},
}

GRID_16 :: Form{"grid-16", 0, .Join_Two, 16}

SEED :: 1

// One of each is enough, and they are too large for the stack.
font: draw.Font
scene: draw.Scene
cells: [draw.MAX_CELLS]u8
tracker: draw.Tracker
marks: [draw.MAX_SIZE.y]u64 // enough for marks of lines, which need the most
screens: draw.Screens
plain: draw.Surface // ordinary memory for a frame drawn from nothing, to compare with

init_frames :: proc(screen: draw.Surface) {
	pixels := screen.size.x * screen.size.y
	seen: []bool
	when draw.COUNT {seen = ([^]bool)(raw_data(take_pixels((pixels + 3) / 4)))[:pixels]}
	ok: bool
	screens, ok = draw.make_screens(screen, take_pixels(pixels), take_pixels(pixels), cells[:], seen)
	if !ok || !draw.load_font(&font) {fail("frames: no start")}
	plain = {pixels = take_pixels(pixels), size = screen.size, pitch = screen.size.x, shift = screen.shift}
}

start_frames :: proc(p: Picture, form: Form) {
	size := screens.screen.size
	started := draw.start(&scene, p.kind, size, p.count, SEED, &font, p.lines, p.words)
	made: bool
	if form.tile == 0 {
		tracker, made = draw.make_list(size, form.limit, form.full)
	} else {
		tracker, made = draw.make_grid(size, form.tile, marks[:])
	}
	if !started || !made {fail("frames: ", p.name, " with ", form.name, " does not start")}
	draw.first_frame(&scene, &screens)
	send_collected_writes()
}

// The scene has made a step already.
show_frame :: proc(way: draw.Way, change: draw.Change) {
	draw.frame(way, &scene, change, &tracker, &screens)
	send_collected_writes()
}

// Else the last pixels written to write-combining memory may stay in the CPU for a while.
send_collected_writes :: asm() [#volatile, #clobber memory] {sfence}

check_frame :: proc(p: Picture, way: draw.Way, form: Form, number: int) {
	draw.paint(&scene, &plain, draw.whole(&plain))
	for y in 0 ..< plain.size.y {
		on_screen, right := row(&screens.screen, y), row(&plain, y)
		if equal(on_screen, right) {continue}
		for pixel, x in right {
			if on_screen[x] == pixel {continue}
			fail("frames: ", p.name, " ", WAY_NAMES[way], " ", form_name(way, form), " frame ", number, " pixel ", x, ",", y,
				" is ", Hex(on_screen[x]), " instead of ", Hex(pixel))
		}
	}
}

// Two pixels at a time and without a bounds check for each: comparing pixel by pixel takes as long as drawing.
equal :: proc(a, b: []u32) -> bool {
	assert(len(a) == len(b))
	twos := len(a) / 2
	p, q := ([^]u64)(raw_data(a)), ([^]u64)(raw_data(b))
	for i in 0 ..< twos {
		if intrinsics.unaligned_load(&p[i]) != intrinsics.unaligned_load(&q[i]) {return false}
	}
	return len(a) % 2 == 0 || a[len(a) - 1] == b[len(b) - 1]
}

each_combination :: proc(run: proc(p: Picture, way: draw.Way, form: Form)) {
	for p in PICTURES {
		for _, way in WAY_NAMES {
			for form, i in FORMS {
				if i > 0 && way in draw.DRAW_ALL {break} // no tracker, so no form
				run(p, way, form)
			}
		}
	}
}

form_name :: proc(way: draw.Way, form: Form) -> string {return "none" if way in draw.DRAW_ALL else form.name}

frames_checked: int

check_pictures :: proc(screen: ^draw.Surface) {
	check_part_of_screen(screen)
	init_frames(screen^)
	each_combination(check_combination)

	// So that a run which leaves something out does not pass: pictures up to many-100, ways with one form and
	// with all, and each way on the part of the screen.
	PICTURES_CHECKED :: 11
	ways, one_form := len(draw.Way), card(draw.DRAW_ALL)
	combinations := PICTURES_CHECKED * (one_form + (ways - one_form) * len(FORMS)) + ways
	say("kernel: ", frames_checked, " frames are right\n")
	if frames_checked != combinations * FRAMES_CHECKED {fail("frames: ", combinations * FRAMES_CHECKED, " should have been checked")}
}

FRAMES_CHECKED :: 20 // of each combination

check_combination :: proc(p: Picture, way: draw.Way, form: Form) {
	if p.count > 100 {return} // would take many minutes without KVM
	start_frames(p, form)
	check_frame(p, way, form, 0)
	for number in 1 ..= FRAMES_CHECKED {
		show_frame(way, draw.step(&scene))
		check_frame(p, way, form, number)
		frames_checked += 1
	}
}

// Lines that are longer than their pixels: a surface that is a part of the screen. Around it nothing may change.
check_part_of_screen :: proc(screen: ^draw.Surface) {
	AT :: draw.Point{24, 40}
	AROUND :: 0x00123456
	part := screen^
	part.pixels = screen.pixels[AT.y * screen.pitch + AT.x:]
	part.size = {517, 331} // no multiple of a letter or a tile
	for &pixel in screen.pixels {pixel = AROUND}
	init_frames(part)
	for _, way in WAY_NAMES {check_combination(TEXT_UP, way, GRID_16)}
	for pixel, i in screen.pixels {
		at := draw.Point{i % screen.pitch, i / screen.pitch} - AT
		inside := at.x >= 0 && at.x < part.size.x && at.y >= 0 && at.y < part.size.y
		if !inside && pixel != AROUND {fail("frames: pixel ", at.x, ",", at.y, " outside of a part of the screen is ", Hex(pixel))}
	}
}

// Leaves a picture on the screen and the comparison from outside to tools/check_boot.py.
show_picture :: proc() {
	start_frames(MANY_100, GRID_16)
	for number in 1 ..= FRAMES_CHECKED {
		show_frame(.Memory_Changed, draw.step(&scene))
		check_frame(MANY_100, .Memory_Changed, GRID_16, number)
	}
	say("SCREEN_READY ", plain.size.x, " ", plain.size.y, " ", Hex(checksum(&plain)), "\n")
	wait_for('Q')
}
