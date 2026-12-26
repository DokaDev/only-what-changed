// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

import "base:runtime"
@(require) import "memory_routines"

// What to do before a picture is shown, chosen by tools/boot.sh.
RUN :: #config(RUN, "picture")

// Entered by the loader of first-light. State of the machine: first-light/docs/boot-info.md, section 5.
@(export, link_name = "_start")
start :: proc "sysv" (info: ^Boot_Info) -> ! {
	context = kernel_context()
	init_serial()
	check_boot_info(info)
	init_segments()
	init_exceptions()
	init_memory(info)
	screen := find_screen(info)
	init_frames(screen)

	when RUN == "pictures" {
		check_part_of_screen(&screen)
		init_frames(screen)
		each_combination(check_combination)
		say("kernel: ", frames_checked, " frames are right\n")
	} else when RUN == "memory-types" {
		measure_memory_types(&screen)
	} else when RUN == "row-lengths" {
		measure_row_lengths(&screen)
	} else when RUN == "measure-write-back" {
		measure_frames("write-back", 0, WRITE_BACK_FRAMES)
		measure_tracking()
	} else when RUN == "measure-write-combining" {
		measure_frames("write-combining", 1, WRITE_COMBINING_FRAMES)
	} else when RUN == "measure-uncached" {
		measure_frames("uncached", 3, UNCACHED_FRAMES)
	} else when RUN == "count" {
		count_frames()
	} else when RUN == "page-fault" {
		fault_without_stack()
	} else when RUN != "picture" {
		#panic("no such RUN, see tools/boot.sh")
	}
	end_clock()
	show_picture()
	finish(true)
}

// No allocator, no logger: all that is set is where failed checks end.
kernel_context :: proc "contextless" () -> runtime.Context {
	return {assertion_failure_proc = failed_check}
}

// Bounds checks, assertions and panics. A contextless procedure does not get here, its failed bounds
// checks end in an invalid opcode. So whatever uses an index has a context.
failed_check :: proc(prefix, message: string, at: runtime.Source_Code_Location) -> ! {
	fail(prefix, ": ", message, " at ", at.file_path, ":", int(at.line))
}

fail :: proc(parts: ..Part) -> ! {
	@(static) failing: bool
	if !failing { // else saying it is what failed
		failing = true
		say("KERNEL_ERROR ")
		say(..parts)
		say("\n")
	}
	finish(false)
}

// Ends QEMU through isa-debug-exit: its exit status is twice the value plus one.
finish :: proc(success: bool) -> ! {
	stop :: asm() -> ! [#volatile] {
	.again:
		hlt
		jmp .again
	}
	out8(0xf4, 0x10 if success else 0x11)
	stop()
}
