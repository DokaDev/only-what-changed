// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "../draw"

// From which length of a row on is a rep instruction faster than single writes? 16 rows below each other, times
// as in measure_types.odin. Decides LONG in memory_routines.
LENGTHS := [?]int{8, 16, 32, 64, 96, 128, 192, 256, 384, 512, 1024, 2048, 5120}
LENGTH_METHODS := [?]Method{.Nothing, .Store_8, .Rep_Stosq, .Rep_Stosb, .Copy_8, .Copy_Movsq, .Copy_Movsb}

// Why is rep slow on short rows in write-combining memory? If it waits until the row before has left the CPU,
// then one row is cheap, and single writes that wait as well are as slow.
ROWS := [?]int{1, 2, 4, 8, 16}
ROW_METHODS := [?]Method{.Nothing, .Store_8, .Store_8_Sent, .Rep_Stosq, .Rep_Stosb}

measure_row_lengths :: proc(screen: ^draw.Surface) {
	init_clock()
	source, memory := screen^, screen^
	source.pixels = take_pixels(len(screen.pixels))
	memory.pixels = take_pixels(len(screen.pixels))

	say("\n")
	table_head("16 rows of", LENGTH_METHODS[:])
	measure_lengths("memory, write-back", &memory, &source, 0)
	measure_lengths("screen, write-combining", screen, &source, 1)
	measure_lengths("screen, uncached", screen, &source, 3)
	say("\n")
	table_head("rows of 32 bytes", ROW_METHODS[:])
	measure_rows("memory, write-back", &memory, &source)
	set_memory_type(screen.pixels, COMMON_PAT, 1)
	measure_rows("screen, write-combining", screen, &source)
	say("\n")
}

measure_lengths :: proc(name: string, to, from: ^draw.Surface, index: u64) {
	set_memory_type(to.pixels, COMMON_PAT, index)
	for length in LENGTHS {
		if length / 4 > to.size.x {break}
		say("| ", name, ", ", length, " bytes |")
		for method in LENGTH_METHODS {measure(method, to, from, {length / 4, 16})}
		say("\n")
	}
}

measure_rows :: proc(name: string, to, from: ^draw.Surface) {
	for rows in ROWS {
		say("| ", name, ", ", rows, " |")
		for method in ROW_METHODS {measure(method, to, from, {8, rows})}
		say("\n")
	}
}
