// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "base:intrinsics"

// Does the memory type of the screen count in this machine, and how much? Prints a Markdown table:
// median (10th to 90th percentile) in nanoseconds, of 15 to 1001 runs, as many as fit into 200 ms.

// Linux uses this order. A hypervisor below may run the guest with its own PAT, and if that is Linux,
// this one is right in both cases.
COMMON_PAT :: Pat{.Write_Back, .Write_Combining, .Uncached_Minus, .Uncached, .Write_Back, .Write_Protected, .Uncached_Minus, .Write_Through}
// The types measured are at other places here: tells whose PAT counts.
OTHER_PAT :: Pat{.Write_Back, .Uncached, .Write_Through, .Write_Combining, .Write_Back, .Write_Protected, .Uncached_Minus, .Uncached}

Method :: enum {Nothing, Store_4, Store_8, Rep_Stosq, Movnti, Copy_Movsq, Copy_Movnti, Read_8}
METHOD_NAMES := [Method]string {
	.Nothing     = "nothing",
	.Store_4     = "write 4 bytes",
	.Store_8     = "write 8 bytes",
	.Rep_Stosq   = "rep stosq",
	.Movnti      = "movnti",
	.Copy_Movsq  = "copy, rep movsq",
	.Copy_Movnti = "copy, movnti",
	.Read_8      = "read 8 bytes",
}

measure_memory_types :: proc(screen: ^Screen) {
	init_clock()
	say("kernel: PAT at start ", Hex(transmute(u64)read_pat()), "\n\n")

	source, memory := screen^, screen^
	source.pixels = take_pixels(len(screen.pixels))
	memory.pixels = take_pixels(len(screen.pixels))

	say("| written or read |")
	for name in METHOD_NAMES {say(" ", name, " |")}
	say("\n|---|")
	for _ in METHOD_NAMES {say("---|")}
	say("\n")
	measure_type("memory, write-back", &memory, &source, COMMON_PAT, 0)
	measure_type("screen, write-back", screen, &source, COMMON_PAT, 0)
	measure_type("screen, write-through", screen, &source, COMMON_PAT, 7)
	measure_type("screen, write-combining", screen, &source, COMMON_PAT, 1)
	measure_type("screen, uncached", screen, &source, COMMON_PAT, 3)
	measure_type("other PAT, entry 7: uncached", screen, &source, OTHER_PAT, 7)
	measure_type("other PAT, entry 2: write-through", screen, &source, OTHER_PAT, 2)
	measure_type("other PAT, entry 3: write-combining", screen, &source, OTHER_PAT, 3)
	measure_type("other PAT, entry 1: uncached", screen, &source, OTHER_PAT, 1)
	say("\n")
	set_memory_type(screen.pixels, COMMON_PAT, 1) // the picture shown at the end is written this way
}

measure_type :: proc(name: string, to, from: ^Screen, pat: Pat, index: u64) {
	set_memory_type(to.pixels, pat, index)
	say("| ", name, ", whole |")
	for _, method in METHOD_NAMES {measure(method, to, from, {to.width, to.height})}
	say("\n| ", name, ", 8x16 pixels |")
	for _, method in METHOD_NAMES {measure(method, to, from, {8, 16})}
	say("\n")
}

measure :: proc(method: Method, to, from: ^Screen, size: [2]int) {
	@(static) times: [1001]u64
	places := [2]int{to.width, to.height} / size
	run_all(.Store_4, to, from, {to.width, to.height}, 0) // the first touch of a page costs extra
	run_all(.Read_8, from, from, {to.width, to.height}, 0)
	runs := 0
	for begin := ticks(); runs < 15 || runs < len(times) && ticks() - begin < 200 * ticks_a_ms; runs += 1 {
		// Another place every time, so that a character is not still in the nearest cache.
		place := [2]int{runs * 37 % places.x, runs * 11 % places.y} * size
		first := place.y * to.pixels_a_line + place.x
		start := ticks()
		run_all(method, to, from, size, first)
		times[runs] = ticks() - start
	}
	sort(times[:runs])
	say(" ", nanoseconds(times[runs / 2]), " (", nanoseconds(times[runs / 10]), " to ", nanoseconds(times[runs - 1 - runs / 10]), ") |")
}

run_all :: proc(method: Method, to, from: ^Screen, size: [2]int, first: int) {
	VALUE :: 0x00808080_00808080
	eights := size.x / 2 // of two pixels
	for y in 0 ..< size.y {
		at := first + y * to.pixels_a_line
		target := raw_data(to.pixels[at:][:size.x])
		source := ([^]u64)(raw_data(from.pixels[at:][:size.x]))
		switch method {
		case .Nothing:
		case .Store_4:     store(target, VALUE & 0xffffffff, size.x)
		case .Store_8:     store(([^]u64)(target), VALUE, eights)
		case .Rep_Stosq:   _, _ = rep_stosq(target, VALUE, uint(eights))
		case .Movnti:      store_movnti(([^]u64)(target), VALUE, eights)
		case .Copy_Movsq:  _, _, _ = rep_movsq(target, source, uint(eights))
		case .Copy_Movnti: copy_movnti(([^]u64)(target), source, eights)
		case .Read_8:      load_8(([^]u64)(target), eights)
		}
	}
}

// Volatile, else the compiler makes one call to memset out of the loop.
store :: proc "contextless" (to: [^]$T, value: T, count: int) {
	for i in 0 ..< count {intrinsics.volatile_store(&to[i], value)}
}

load_8 :: proc "contextless" (from: [^]u64, count: int) {
	for i in 0 ..< count {_ = intrinsics.volatile_load(&from[i])}
}

// movnti comes with SSE2, but uses none of its registers. Without the attribute it becomes a plain mov.
@(enable_target_feature="sse2")
store_movnti :: proc "contextless" (to: [^]u64, value: u64, count: int) {
	for i in 0 ..< count {intrinsics.non_temporal_store(&to[i], value)}
}

@(enable_target_feature="sse2")
copy_movnti :: proc "contextless" (to, from: [^]u64, count: int) {
	for i in 0 ..< count {intrinsics.non_temporal_store(&to[i], from[i])}
}

rep_stosq :: asm(to: rawptr, value: u64, count: uint) -> (a: rawptr, c: uint) [
	to -> a = %rdi, value = %rax, count -> c = %rcx, #clobber memory,
] {
	cld
	rep
	stosq
}

rep_movsq :: asm(to, from: rawptr, count: uint) -> (a, b: rawptr, c: uint) [
	to -> a = %rdi, from -> b = %rsi, count -> c = %rcx, #clobber memory,
] {
	cld
	rep
	movsq
}
