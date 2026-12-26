// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

ticks_a_ms: u64
started: u64

// Everything before is done when the time is taken and nothing after has begun. mfence also waits for
// writes the CPU still collects.
ticks :: proc "contextless" () -> u64 {
	read :: asm() -> (low, high: u32) [low = %eax, high = %edx, #volatile, #clobber memory] {
		mfence
		lfence
		rdtsc
		lfence
	}
	low, high := read()
	return u64(high) << 32 | u64(low)
}

nanoseconds :: proc(t: u64) -> int {
	return int(t * 1_000_000 / ticks_a_ms)
}

// Counts ticks while channel 2 of the old timer chip counts down 50 ms.
init_clock :: proc() {
	HERTZ :: 1193182
	COUNT :: HERTZ / 20
	runs: [5]u64
	for &run in runs {
		out8(0x61, in8(0x61) &~ 2 | 1) // let it count, loudspeaker off
		out8(0x43, 0xb0) // channel 2, low byte then high byte, output goes high at zero
		out8(0x42, COUNT & 0xff)
		out8(0x42, COUNT >> 8)
		from := ticks()
		for in8(0x61) & 0x20 == 0 {}
		run = ticks() - from
	}
	sort(runs[:])
	ticks_a_ms = runs[2] * HERTZ / COUNT / 1000
	say("CLOCK_START ", int(ticks_a_ms / 1000), " ticks a us, ", int(ticks_a_ms), " a ms, 5 runs differ by ", int(runs[4] - runs[0]), " in ", int(runs[2]), "\n")
	started = ticks()
}

// tools/check_boot.py compares this with the time outside. Nothing to say in a run without the clock.
end_clock :: proc() {
	if started != 0 {say("CLOCK_END ", nanoseconds(ticks() - started), " ns\n")}
}

sort :: proc(list: []u64) {
	for value, i in list {
		at := i
		for ; at > 0 && list[at - 1] > value; at -= 1 {list[at] = list[at - 1]}
		list[at] = value
	}
}
