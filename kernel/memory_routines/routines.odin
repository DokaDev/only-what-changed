// SPDX-License-Identifier: GPL-2.0-or-later
package memory_routines

// The compiler calls these three by name. A package of its own, so that they can be tested as an ordinary program.

@(export)
memcpy :: proc "c" (to, from: rawptr, count: uint) -> rawptr {
	copy_up :: asm(to, from: rawptr, count: uint) -> (a, b: rawptr, c: uint) [
		to -> a = %rdi, from -> b = %rsi, count -> c = %rcx, #clobber memory,
	] {
		cld
		rep
		movsb
	}
	_, _, _ = copy_up(to, from, count)
	return to
}

@(export)
memmove :: proc "c" (to, from: rawptr, count: uint) -> rawptr {
	copy_down :: asm(to, from: rawptr, count: uint) -> (a, b: rawptr, c: uint) [
		to -> a = %rdi, from -> b = %rsi, count -> c = %rcx, #clobber memory,
	] {
		std
		rep
		movsb
		cld
	}
	// Also true for every `to` below `from`: the difference wraps around.
	if uintptr(to) - uintptr(from) >= uintptr(count) {return memcpy(to, from, count)}
	last := uintptr(count) - 1
	_, _, _ = copy_down(rawptr(uintptr(to) + last), rawptr(uintptr(from) + last), count)
	return to
}

@(export)
memset :: proc "c" (to: rawptr, value: i32, count: uint) -> rawptr {
	fill :: asm(to: rawptr, value: u8, count: uint) -> (a: rawptr, c: uint) [
		to -> a = %rdi, value = %al, count -> c = %rcx, #clobber memory,
	] {
		cld
		rep
		stosb
	}
	_, _ = fill(to, u8(value), count)
	return to
}
