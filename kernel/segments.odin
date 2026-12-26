// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

CODE :: 0x08
DATA :: 0x10
TASK :: 0x18

Table_Pointer :: struct #packed {limit: u16, base: u64}
#assert(size_of(Table_Pointer) == 10)

Task_State :: struct #packed {
	_:      u32,
	rsp:    [3]u64,
	_:      u64,
	ist:    [7]u64,
	_:      u64,
	_:      u16,
	io_map: u16,
}
#assert(size_of(Task_State) == 104)

segments: [5]u64
task_state: Task_State
exception_stack: [16 * 1024]u8

// The task state is there for one thing: exceptions run on a stack of their own.
init_segments :: proc() {
	load_segments :: asm(table: ^Table_Pointer) [#volatile] {lgdt [table]:u64} // the checker wants a size
	load_task :: asm(selector: u16) [#volatile] {ltr selector}
	use_segments :: asm(code: u64, data: u16) [next: u64, #volatile, #align_stack] {
		push code
		lea next, [.next]
		push next
		#byte 0x48, 0xcb // far return
	.next:
		mov %ss, data
		mov %ds, data
		mov %es, data
	}

	task_state.ist[0] = u64(uintptr(&exception_stack)) + size_of(exception_stack)
	task_state.io_map = size_of(Task_State)
	base := u64(uintptr(&task_state))
	segments = {
		0,
		0x00af9b000000ffff, // CODE: 64 bit, kernel only
		0x00cf93000000ffff, // DATA: writable, kernel only
		size_of(Task_State) - 1 | (base & 0xffffff) << 16 | 0x89 << 40 | (base >> 24 & 0xff) << 56,
		base >> 32,
	}
	load_segments(&Table_Pointer{size_of(segments) - 1, u64(uintptr(&segments))})
	use_segments(CODE, DATA)
	load_task(TASK)
}
