// SPDX-License-Identifier: GPL-2.0-or-later
#+build linux
package memory_routines

import "core:testing"

Bytes :: [LONG + 64]u8

number :: proc(bytes: ^Bytes, first: int) {
	for &b, i in bytes {b = u8(first + i * 7 + i / 256)}
}

// Short ones, and those around the length where the way changes.
any_count :: proc(i: int) -> int {return i if i <= 40 else LONG - 60 + i}
COUNTS :: 40 + 40

// Every distance and direction of overlap, and the bytes around it.
@(test)
memmove_overlapping :: proc(t: ^testing.T) {
	bytes, before: Bytes
	number(&before, 3)
	for from in 0 ..< 24 {
		for to in 0 ..< 24 {
			for i in 0 ..< COUNTS {
				count := any_count(i)
				bytes = before
				memmove(&bytes[to], &bytes[from], uint(count))
				for b, at in bytes {
					want := before[at - to + from] if at >= to && at < to + count else before[at]
					if b != want {
						testing.expectf(t, false, "%d bytes from %d to %d: byte %d", count, from, to, at)
						return
					}
				}
			}
		}
	}
}

@(test)
memcpy_and_memset :: proc(t: ^testing.T) {
	copied, set, before, other: Bytes
	number(&before, 3)
	number(&other, 100)
	for to in 0 ..< 24 {
		for i in 0 ..< COUNTS {
			count := any_count(i)
			copied, set = before, before
			memcpy(&copied[to], &other[5], uint(count))
			memset(&set[to], 0x1a5, uint(count)) // only the lowest byte counts
			for at in 0 ..< len(Bytes) {
				inside := at >= to && at < to + count
				if copied[at] != (other[at - to + 5] if inside else before[at]) || set[at] != (0xa5 if inside else before[at]) {
					testing.expectf(t, false, "%d bytes to %d: byte %d", count, to, at)
					return
				}
			}
		}
	}
}
