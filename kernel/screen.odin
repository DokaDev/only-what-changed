// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "../draw"

find_screen :: proc(info: ^Boot_Info) -> draw.Surface {
	if info.flags & FRAMEBUFFER_PRESENT == 0 {fail("screen: none")}
	size, pitch := draw.Point{int(info.fb_width), int(info.fb_height)}, int(info.fb_pitch)
	say("kernel: screen ", size.x, "x", size.y, ", ", int(info.fb_bpp), " bits a pixel, ", pitch, " bytes a line, ",
		int(info.fb_size), " bytes at ", Hex(info.fb_addr), "\n")
	fits := info.fb_bpp == 32 && pitch % 4 == 0 && u64(pitch) * u64(size.y) <= info.fb_size
	if !fits {fail("screen: no such format")}
	pixels := mapped(info.fb_addr, u32)[:pitch / 4 * size.y]
	screen, ok := draw.make_surface(pixels, size, pitch / 4, {info.fb_red_mask, info.fb_green_mask, info.fb_blue_mask})
	if !ok {fail("screen: no such format, masks ", Hex(info.fb_red_mask), " ", Hex(info.fb_green_mask), " ", Hex(info.fb_blue_mask))}
	return screen
}

row :: proc(s: ^draw.Surface, y: int) -> []u32 {
	return s.pixels[y * s.pitch:][:s.size.x]
}

// CRC-32 as in zlib, over red, green and blue of every pixel: the bytes of a screen capture.
checksum :: proc(s: ^draw.Surface) -> u32 {
	sum := ~u32(0)
	for y in 0 ..< s.size.y {
		for pixel in row(s, y) {
			for shift in s.shift {
				sum ~= pixel >> shift & 0xff
				for _ in 0 ..< 8 {sum = sum >> 1 ~ (0xedb88320 if sum & 1 != 0 else 0)}
			}
		}
	}
	return ~sum
}
