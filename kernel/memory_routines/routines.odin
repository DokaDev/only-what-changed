// SPDX-License-Identifier: GPL-2.0-or-later
package memory_routines

import "base:intrinsics"

// The compiler calls these three by name. A package of its own, so that they can be tested as an ordinary program.

// Bytes from which on a rep instruction is used. In write-combining memory it waits until the writes before it
// have left the CPU, about 100 ns for each row of a box, and single writes win up to about this length. In
// ordinary memory rep wins from about 1000 bytes on, by less than half. Measured by tools/boot.sh row-lengths.
// Never movsb or stosb for a whole row: in uncached memory they write each byte by itself.
LONG :: 2048

// Volatile everywhere, else the compiler sees what a loop does and puts a call of the same procedure there.
load :: intrinsics.volatile_load
store :: intrinsics.volatile_store

@(export)
memcpy :: proc "c" (to, from: rawptr, count: uint) -> rawptr {
	rep_movsq :: asm(to, from: rawptr, count: uint) -> (a, b: rawptr, c: uint) [
		to -> a = %rdi, from -> b = %rsi, count -> c = %rcx, #clobber memory,
	] {
		cld
		rep
		movsq
	}
	eights := count / 8
	if count >= LONG {
		_, _, _ = rep_movsq(to, from, eights)
	} else {
		for i in 0 ..< eights {store(&([^]u64)(to)[i], load(&([^]u64)(from)[i]))}
	}
	for i in eights * 8 ..< count {store(&([^]u8)(to)[i], load(&([^]u8)(from)[i]))}
	return to
}

@(export)
memmove :: proc "c" (to, from: rawptr, count: uint) -> rawptr {
	// Also true for every `to` below `from`: the difference wraps around.
	if uintptr(to) - uintptr(from) >= uintptr(count) {return memcpy(to, from, count)}
	// From the end down.
	eights := count / 8
	for i := count; i > eights * 8; i -= 1 {store(&([^]u8)(to)[i - 1], load(&([^]u8)(from)[i - 1]))}
	for i := eights; i > 0; i -= 1 {store(&([^]u64)(to)[i - 1], load(&([^]u64)(from)[i - 1]))}
	return to
}

@(export)
memset :: proc "c" (to: rawptr, value: i32, count: uint) -> rawptr {
	rep_stosq :: asm(to: rawptr, value: u64, count: uint) -> (a: rawptr, c: uint) [
		to -> a = %rdi, value = %rax, count -> c = %rcx, #clobber memory,
	] {
		cld
		rep
		stosq
	}
	eights, all := count / 8, u64(u8(value)) * 0x01010101_01010101
	if count >= LONG {
		_, _ = rep_stosq(to, all, eights)
	} else {
		for i in 0 ..< eights {store(&([^]u64)(to)[i], all)}
	}
	for i in eights * 8 ..< count {store(&([^]u8)(to)[i], u8(value))}
	return to
}
