// SPDX-License-Identifier: GPL-2.0-or-later
// Built for a machine without an operating system, never run: only what is used gets compiled.
package uses_all

import "../../draw"

@(export)
uses_all :: proc "contextless" (pixels: []u32, font: ^draw.Font, scene: ^draw.Scene, way: draw.Way) -> bool {
	s, ok := draw.make_surface(pixels, {64, 48}, 70, {0xff0000, 0xff00, 0xff})
	back := s
	if !ok || !draw.load_font(font) {return false}
	draw.fill(&s, draw.whole(&s), {{1, 2}, {3, 4}}, 7)
	draw.blend(&s, draw.whole(&s), {{1, 2}, {3, 4}}, 7, 128)
	draw.text(&s, draw.whole(&s), {5, 6}, {'a'}, font, 9)
	draw.copy_box(&back, &s, draw.whole(&s))
	draw.move_up(&back, 16)
	if !draw.start(scene, .Text_Up, s.size, 0, 1, font) {return false}
	draw.step(scene)
	draw.paint(scene, &back, draw.whole(&back))
	words: [64]u64
	if draw.grid_words(s.size, 16) > len(words) {return false}
	list, _ := draw.make_list(s.size, 4)
	grid, _ := draw.make_grid(s.size, 16, words[:])
	for t in ([2]^draw.Tracker{&list, &grid}) {
		draw.unmark_all(t)
		draw.mark(t, {{1, 2}, {30, 40}})
		at := 0
		for box in draw.next(t, &at) {draw.copy_box(&s, &back, box)}
	}
	memory: [2][64 * 48]u32
	cells: [8 * 3]u8
	seen: [64 * 48]bool
	screens, made := draw.make_screens(s, memory[0][:], memory[1][:], cells[:], seen[:])
	if !made {return false}
	draw.first_frame(scene, &screens)
	draw.frame(way, scene, draw.step(scene), &grid, &screens)
	return true
}
