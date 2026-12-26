// SPDX-License-Identifier: GPL-2.0-or-later
#+build linux
package memory_routines

import "core:testing"

Bytes :: [80]u8

numbered :: proc(first: int) -> (bytes: Bytes) {
	for &b, i in bytes {b = u8(first + i * 7)}
	return
}

// Every distance and direction of overlap, and the bytes around it.
@(test)
memmove_overlapping :: proc(t: ^testing.T) {
	for from in 0 ..< 32 {
		for to in 0 ..< 32 {
			for count in 0 ..= 40 {
				bytes, before := numbered(3), numbered(3)
				memmove(&bytes[to], &bytes[from], uint(count))
				for b, i in bytes {
					want := before[i - to + from] if i >= to && i < to + count else before[i]
					if !testing.expectf(t, b == want, "%d bytes from %d to %d: byte %d", count, from, to, i) {return}
				}
			}
		}
	}
	flags :: asm() -> (value: u64) [#volatile, #align_stack] {
		pushfq
		pop value
	}
	bytes := numbered(3)
	memmove(&bytes[1], &bytes[0], 8) // from the end down
	testing.expect(t, flags() & 0x400 == 0, "the direction flag stays set")
}

@(test)
memcpy_and_memset :: proc(t: ^testing.T) {
	for to in 0 ..< 32 {
		for count in 0 ..= 40 {
			copied, set, before, other := numbered(3), numbered(3), numbered(3), numbered(100)
			memcpy(&copied[to], &other[5], uint(count))
			memset(&set[to], 0x1a5, uint(count)) // only the lowest byte counts
			for i in 0 ..< len(Bytes) {
				inside := i >= to && i < to + count
				if !testing.expectf(t, copied[i] == (other[i - to + 5] if inside else before[i]), "memcpy, %d bytes to %d: byte %d", count, to, i) {return}
				if !testing.expectf(t, set[i] == (0xa5 if inside else before[i]), "memset, %d bytes to %d: byte %d", count, to, i) {return}
			}
		}
	}
}
