// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "../draw"

// One line for each combination, for a script: TIME, TRACK or COUNT, then the columns named in the line with #.
// The frames only depend on SEED, so the runs show the same ones, some runs fewer of them.

// Every write to uncached memory goes out by itself, so there are few frames.
WRITE_BACK_FRAMES :: 41
WRITE_COMBINING_FRAMES :: 21
UNCACHED_FRAMES :: 5

times: [WRITE_BACK_FRAMES]u64
measured: struct {memory: string, frames: int}

// `index` is the entry of COMMON_PAT.
measure_frames :: proc(memory: string, index: u64, frames: int) {
	#assert(!draw.COUNT || RUN == "count") // counting would be measured with it
	measured = {memory, frames}
	init_clock()
	set_memory_type(screens.screen.pixels, COMMON_PAT, index)
	say_setting()
	say("# TIME memory picture way form frames median p10 p90, ns a frame\n")
	each_combination(time_frames)
}

say_setting :: proc() {
	size := screens.screen.size
	say("# seed ", SEED, ", screen ", size.x, "x", size.y, ", gap ", draw.GAP, ", join ", draw.JOIN, "\n")
}

// The other ways differ from Screen_Changed and Memory_Changed only for text that moves up.
same_as_another :: proc(p: Picture, way: draw.Way) -> bool {
	return p.kind != .Text_Up && way in (draw.MOVE | draw.BY_CELLS)
}

// From the change to the last pixel that leaves the CPU. The first frame has written the whole screen before: a
// page that QEMU has marked as not written costs extra, once (docs/screen-memory.md).
time_frames :: proc(p: Picture, way: draw.Way, form: Form) {
	if same_as_another(p, way) {return}
	when RUN == "measure-uncached" {
		if p.count > 1000 {return} // else the boot takes longer than 3 minutes
	}
	start_frames(p, form)
	for &t in times[:measured.frames] {
		change := draw.step(&scene)
		from := ticks()
		show_frame(way, change)
		t = ticks() - from
	}
	say("TIME ", measured.memory, " ", p.name, " ", WAY_NAMES[way], " ", form_name(way, form), " ", measured.frames)
	say_times(times[:measured.frames])
	say("\n")
}

say_times :: proc(times: []u64) {
	n := len(times)
	sort(times)
	say(" ", nanoseconds(times[n / 2]), " ", nanoseconds(times[n / 10]), " ", nanoseconds(times[n - 1 - n / 10]))
}

// Marking and taking out the boxes, nothing drawn: the memory type of the screen has no part in it.
measure_tracking :: proc() {
	say_setting()
	say("# TRACK picture way form frames median p10 p90 boxes, ns a frame, boxes of all frames\n")
	each_combination(time_tracking)
}

time_tracking :: proc(p: Picture, way: draw.Way, form: Form) {
	if way != .Memory_Changed && way != .Memory_Cells && (way != .Memory_Moved || same_as_another(p, way)) {return}
	start_frames(p, form)
	boxes := 0
	for &t in times {
		change := draw.step(&scene)
		from := ticks()
		draw.mark_changes(way, &scene, change, &tracker, &screens)
		boxes += count_boxes()
		t = ticks() - from
	}
	say("TRACK ", p.name, " ", WAY_NAMES[way], " ", form.name, " ", len(times))
	say_times(times[:])
	say(" ", boxes, "\n")
}

count_boxes :: proc() -> (n: int) {
	at := 0
	for _ in draw.next(&tracker, &at) {n += 1}
	return
}

count_frames :: proc() {
	#assert(draw.COUNT || RUN != "count")
	say_setting()
	say("# COUNT picture way form frames drawn written moved changed between boxes, pixels and boxes of all frames\n")
	each_combination(count_pixels)
}

// What the names mean: draw.Screens. One line for each number of frames that is measured.
count_pixels :: proc(p: Picture, way: draw.Way, form: Form) {
	if same_as_another(p, way) {return}
	start_frames(p, form)
	drawn, written, moved, changed, between, boxes: int
	for number in 1 ..= WRITE_BACK_FRAMES {
		show_frame(way, draw.step(&scene))
		s := &screens
		drawn += s.screen.drawn + s.back.drawn
		written += s.screen.drawn + s.screen.copied
		moved += s.back.copied
		changed += s.changed
		between += s.watch.between
		if way not_in draw.DRAW_ALL {boxes += count_boxes()}
		switch number {
		case UNCACHED_FRAMES, WRITE_COMBINING_FRAMES, WRITE_BACK_FRAMES:
			say("COUNT ", p.name, " ", WAY_NAMES[way], " ", form_name(way, form), " ", number, " ", drawn, " ", written,
				" ", moved, " ", changed, " ", between, " ", boxes, "\n")
		}
	}
}
