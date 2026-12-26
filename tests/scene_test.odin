// SPDX-License-Identifier: GPL-2.0-or-later
package tests

import "../draw"
import "core:slice"
import "core:strings"
import "core:testing"

@(test)
scenes_from_wrong_numbers :: proc(t: ^testing.T) {
	s, font := new(draw.Scene), new(draw.Font)
	defer {free(s); free(font)}
	M :: draw.MAX_SIZE
	testing.expect(t, draw.start(s, .Typing, M, 0, 1, font))
	testing.expect(t, draw.start(s, .Many, {1, 1}, draw.MAX_COUNT, 1, font))
	testing.expect_value(t, len(draw.step(s).boxes), 2 * draw.MAX_COUNT)
	testing.expect(t, draw.start(s, .Many, {1, 1}, 0, 1, font))
	testing.expect_value(t, len(draw.step(s).boxes), 0)
	for size in ([?]Point{{0, 1}, {1, 0}, {-1, 1}, {1, -1}, {M.x + 1, 1}, {1, M.y + 1}}) {
		testing.expectf(t, !draw.start(s, .Typing, size, 0, 1, font), "size %v accepted", size)
	}
	testing.expect(t, !draw.start(s, .Many, {1, 1}, -1, 1, font))
	testing.expect(t, !draw.start(s, .Many, {1, 1}, draw.MAX_COUNT + 1, 1, font))
	testing.expect(t, draw.start(s, .Text_Up, {1, 1}, 0, 1, font, lines = M.y / 16))
	testing.expect(t, !draw.start(s, .Text_Up, {1, 1}, 0, 1, font, lines = M.y / 16 + 1))
	testing.expect(t, !draw.start(s, .Text_Up, {1, 1}, 0, 1, font, lines = 0))
}

// Any part of any frame: right inside of the clip box, nothing touched outside, the same when drawn again.
@(test)
parts_of_scenes :: proc(t: ^testing.T) {
	s, font, letters := new(draw.Scene), new(draw.Font), slow_font()
	defer {free(s); free(font); free(letters)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator
	for number in 0 ..< 1500 {
		defer free_all(context.temp_allocator)
		r := random_for(SEED + u64(number))
		size, order := any_size(&r), ORDERS[between(&r, 0, len(ORDERS) - 1)]
		picture := draw.Picture(number % len(draw.Picture))
		testing.expect(t, draw.start(s, picture, size, between(&r, 0, 30), next(&r), font, between(&r, 1, 6), one_in(&r, 2)))
		for _ in 0 ..< between(&r, 0, 3) {draw.step(s)}
		frame := slow_frame(s, letters, order)
		c := make_canvas(t, size, size.x + between(&r, 0, 3), order)
		for y in 0 ..< size.y {for x in 0 ..< size.x {pixel(&c, {x, y})^ = 0x01020304}}
		clip := any_box(&r, size)
		if one_in(&r, 2) {
			clip.from = {between(&r, 0, size.x - 1), between(&r, 0, size.y - 1)}
			clip.to = {between(&r, clip.from.x + 1, size.x), between(&r, clip.from.y + 1, size.y)}
		}
		for &v, i in frame {if !inside(clip, {i % size.x, i / size.x}) {v = 0x01020304}}
		for round in 1 ..= 2 {
			draw.paint(s, &c, clip)
			p, wrong := first_wrong(&c, frame)
			if wrong || damaged(&c) != -1 {
				testing.expectf(t, false, "case %d %v size %v pitch %d order %v clip %v, drawn %d times: pixel %v wrong %v, memory %d damaged",
					number, picture, size, c.pitch, order, clip, round, p, wrong, damaged(&c))
				return
			}
		}
	}
}

// What a step says has changed covers all that differs, and each picture changes what it should.
@(test)
steps_of_scenes :: proc(t: ^testing.T) {
	s, again, font, letters := new(draw.Scene), new(draw.Scene), new(draw.Font), slow_font()
	defer {free(s); free(again); free(font); free(letters)}
	testing.expect(t, draw.load_font(font))
	context.allocator = context.temp_allocator
	order := ORDERS[0]
	for number in 0 ..< 600 {
		defer free_all(context.temp_allocator)
		r := random_for(SEED + u64(number))
		size, count, seed := any_size(&r), between(&r, 1, 30), next(&r)
		lines, words := between(&r, 1, 6), one_in(&r, 2)
		picture := draw.Picture(number % len(draw.Picture))
		ok := draw.start(s, picture, size, count, seed, font, lines, words)
		ok &&= draw.start(again, picture, size, count, seed, font, lines, words)
		old := slow_frame(s, letters, order)
		// A single line of words may be empty with both seeds.
		if size.x * size.y > 1000 && (!words || size.y >= 64) {
			ok &&= draw.start(again, picture, size, count, seed + 1, font, lines, words)
			ok &&= !slice.equal(old, slow_frame(again, letters, order))
			ok &&= draw.start(again, picture, size, count, seed, font, lines, words)
		}
		really, new_letters := 0, false
		for number_of_frame in 1 ..= 12 {
			last_line := s.letters[(s.rows - 1) * s.columns:][:s.columns]
			all_letters := s.letters[:s.rows * s.columns]
			last_line_before, letters_before := slice.clone(last_line), slice.clone(all_letters)
			change := draw.step(s)
			_ = draw.step(again)
			new_letters ||= !slice.equal(letters_before, all_letters)
			if picture == .Text_Up && s.columns > 4 && !words {ok &&= !slice.equal(last_line_before, last_line)}
			frame := slow_frame(s, letters, order)
			ok &&= slice.equal(frame, slow_frame(again, letters, order))

			low, high := size, Point{-1, -1} // corners of what really changed
			for v, i in frame {
				p := Point{i % size.x, i / size.x}
				if v != old[i] {
					really += 1
					low = {min(low.x, p.x), min(low.y, p.y)}
					high = {max(high.x, p.x), max(high.y, p.y)}
					covered := false
					for b in change.boxes {covered ||= inside(b, p)}
					ok &&= covered || picture == .Text_Up
				}
				#partial switch picture {
				case .Everything: ok &&= v != old[i]
				case .Two_Corners:
					corner := (p.x < 16 && p.y < 16) || (p.x >= size.x - 16 && p.y >= size.y - 16)
					ok &&= corner == (v != old[i])
				case .Text_Up:
					// Moved, or new at the lower edge, or the panel, or the letters its copy would hide.
					up, panel := lines * 16, s.layers[0].box
					ok &&= p.y + up >= size.y || inside(panel, p) || inside(panel, p + {0, up}) || v == old[i + up * size.x]
				}
			}
			ok &&= change.up == (lines * 16 if picture == .Text_Up else 0)
			#partial switch picture {
			case .Text_Up: ok &&= len(change.boxes) == 0
			case .Typing: ok &&= high.x < 0 || (low / {8, 16} == high / {8, 16} && len(change.boxes) == 1)
			case .Moving_Box: ok &&= len(change.boxes) == 2 && change.boxes[0] != change.boxes[1]
			case .Many: ok &&= len(change.boxes) == 2 * count
			}
			if !ok {
				testing.expectf(t, false, "case %d %v size %v count %d seed %d lines %d words %v frame %d", number, picture, size, count, seed, lines, words, number_of_frame)
				return
			}
			old = frame
		}
		// One letter may follow itself and a box may come to the same place, but not in all frames. A letter that is
		// cut by the edge may have no stroke in the part that is left, so letters are compared and not pixels.
		moves := true
		switch picture {
		case .Typing, .Text_Up: moves = new_letters || s.columns < 4
		case .Many: moves = really > 0 || size.x < 32 || size.y < 32
		case .Moving_Box, .Two_Corners, .Everything: moves = really > 0
		}
		testing.expectf(t, moves, "case %d %v size %v count %d seed %d: nothing changed", number, picture, size, count, seed)
	}
}

// The moving box goes on for ever and never leaves the screen for good.
@(test)
moving_box_turns_round :: proc(t: ^testing.T) {
	s, font := new(draw.Scene), new(draw.Font)
	defer {free(s); free(font)}
	for size, number in SIZES {
		if !testing.expect(t, draw.start(s, .Moving_Box, size, 0, SEED + u64(number), font)) {return}
		for frame in 1 ..= 2000 {
			before := s.layers[1].box
			draw.step(s)
			box := s.layers[1].box
			ok := box.from != before.from && box.to - box.from == before.to - before.from
			// One step past the edge with half of the box, 16 at most.
			for i in 0 ..< 2 {
				middle := (box.from[i] + box.to[i]) / 2
				ok &&= middle >= -17 && middle <= size[i] + 17
			}
			if !testing.expectf(t, ok, "size %v frame %d: from %v to %v", size, frame, before, box) {return}
		}
	}
}

// The second kind of text: lines of different length, words, empty lines.
@(test)
text_with_words :: proc(t: ^testing.T) {
	s, font := new(draw.Scene), new(draw.Font)
	defer {free(s); free(font)}
	testing.expect(t, draw.start(s, .Text_Up, {800, 1600}, 0, SEED, font, words = true))
	longest, shortest, empty_lines, blanks_inside := 0, s.columns, 0, 0
	for row in 0 ..< s.rows {
		line := string(s.letters[row * s.columns:][:s.columns])
		used := len(strings.trim_right(line, " "))
		for l in line {testing.expect(t, l == ' ' || (l >= 'a' && l <= 'z'))}
		if used == 0 {
			empty_lines += 1
			continue
		}
		longest, shortest = max(longest, used), min(shortest, used)
		blanks_inside += strings.count(line[:used], " ")
	}
	testing.expectf(t, longest > 80 && shortest < 20 && empty_lines > 0 && empty_lines < 50 && blanks_inside > 300,
		"longest %d shortest %d empty %d blanks %d", longest, shortest, empty_lines, blanks_inside)
}
