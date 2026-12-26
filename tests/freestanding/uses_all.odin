// SPDX-License-Identifier: GPL-2.0-or-later
// Built for a machine without an operating system, never run: only what is used gets compiled.
package uses_all

import "../../draw"

@(export)
uses_all :: proc "contextless" (pixels: []u32, font: ^draw.Font, scene: ^draw.Scene) -> bool {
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
	return true
}
