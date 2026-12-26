// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "base:intrinsics"

Screen :: struct {
	pixels:           []u32,
	width, height:    int,
	pixels_a_line:    int, // the end of a line may lie outside of the picture
	red, green, blue: uint, // lowest bit of each colour
}

find_screen :: proc(info: ^Boot_Info) -> Screen {
	lowest_bit :: proc(mask: u32) -> uint {
		shift := uint(intrinsics.count_trailing_zeros(mask))
		if mask == 0 || mask >> shift != 0xff {fail("screen: colour mask ", Hex(mask))}
		return shift
	}
	if info.flags & FRAMEBUFFER_PRESENT == 0 {fail("screen: none")}
	width, height, pitch := int(info.fb_width), int(info.fb_height), int(info.fb_pitch)
	if info.fb_bpp != 32 || pitch % 4 != 0 || pitch < width * 4 || u64(pitch) * u64(height) > info.fb_size {
		fail("screen: ", int(info.fb_bpp), " bits a pixel, ", pitch, " bytes a line, ", int(info.fb_size), " bytes")
	}
	say("kernel: screen ", width, "x", height, ", ", pitch, " bytes a line, at ", Hex(info.fb_addr), "\n")
	return {
		pixels = mapped(info.fb_addr, u32)[:pitch / 4 * height],
		width = width, height = height, pixels_a_line = pitch / 4,
		red = lowest_bit(info.fb_red_mask), green = lowest_bit(info.fb_green_mask), blue = lowest_bit(info.fb_blue_mask),
	}
}

row :: proc(s: ^Screen, y: int) -> []u32 {
	return s.pixels[y * s.pixels_a_line:][:s.width]
}

// Draws in ordinary memory, copies, reads back, and leaves the comparison from outside to tools/check_screen.py.
show_picture :: proc(screen: ^Screen) {
	picture := screen^
	picture.pixels = mapped(take_memory(len(screen.pixels) * 4), u32)[:len(screen.pixels)]
	for y in 0 ..< picture.height {
		// No two pixels have the same colour up to 4096x4096, so none can stand in for another.
		for &pixel, x in row(&picture, y) {
			pixel = u32(x & 0xff) << picture.red | u32(y & 0xff) << picture.green | u32(x >> 8 << 4 | y >> 8) << picture.blue
		}
		copy(row(screen, y), row(&picture, y))
	}
	for y in 0 ..< picture.height {
		for pixel, x in row(&picture, y) {
			if row(screen, y)[x] != pixel {
				fail("screen: pixel ", x, ",", y, " is ", Hex(row(screen, y)[x]), " instead of ", Hex(pixel))
			}
		}
	}
	say("SCREEN_READY ", picture.width, " ", picture.height, " ", Hex(checksum(&picture)), "\n")
	wait_for('Q')
}

// CRC-32 as in zlib, over red, green and blue of every pixel: the bytes of a screen capture.
checksum :: proc(s: ^Screen) -> u32 {
	sum := ~u32(0)
	for y in 0 ..< s.height {
		for pixel in row(s, y) {
			for shift in ([3]uint{s.red, s.green, s.blue}) {
				sum ~= pixel >> shift & 0xff
				for _ in 0 ..< 8 {sum = sum >> 1 ~ (0xedb88320 if sum & 1 != 0 else 0)}
			}
		}
	}
	return ~sum
}
