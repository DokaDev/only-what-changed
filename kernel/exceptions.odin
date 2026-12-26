// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

// No exception is expected and interrupts stay off, so every entry ends the machine and none returns.

Gate :: struct {
	low, selector: u16,
	ist, kind:     u8,
	middle:        u16,
	high, _:       u32,
}
#assert(size_of(Gate) == 16)

Exception :: struct {vector, error, rip, cs, flags, rsp, ss: u64}

WITH_ERROR_CODE :: 1 << 8 | 0x1f << 10 | 1 << 17 | 1 << 21 | 1 << 29 | 1 << 30 // one bit for each vector

gates: [32]Gate

init_exceptions :: proc() {
	load_gates :: asm(table: ^Table_Pointer) [#volatile] {lidt [table]:u64}
	set_gates(0)
	load_gates(&Table_Pointer{size_of(gates) - 1, u64(uintptr(&gates))})
}

// Calls itself at compile time: the entry needs its vector as a constant, a loop has none.
set_gates :: proc($VECTOR: i32) {
	entry :: proc "naked" () {
		when WITH_ERROR_CODE >> uint(VECTOR) & 1 == 0 {push_number(0)}
		push_number(VECTOR)
		enter_exception()
	}
	at := u64(uintptr(rawptr(entry)))
	gates[VECTOR] = {
		low = u16(at), middle = u16(at >> 16), high = u32(at >> 32),
		selector = CODE, ist = 1, kind = 0x8e, // interrupt gate, kernel only
	}
	when VECTOR < len(gates) - 1 {set_gates(VECTOR + 1)}
}

push_number :: asm($number: i32) [#volatile, #align_stack] {push number}
enter_exception :: asm() -> ! [#volatile, #align_stack] {
	cld
	mov %rdi, %rsp
	and %rsp, -16
	call exception
}

exception :: proc "sysv" (e: ^Exception) -> ! {
	read_cr2 :: asm() -> (address: u64) [#volatile] {mov address, %cr2}
	context = kernel_context()
	fail("exception ", int(e.vector), ", error code ", Hex(e.error), ", rip ", Hex(e.rip), ", rsp ", Hex(e.rsp),
		", cr2 ", Hex(read_cr2()))
}

// For tools/check_boot.py: arrives in exception() only if the entry brings its own stack.
fault_without_stack :: asm() -> ! [#volatile, #align_stack] {
	mov %rsp, 16
	push 1 // to address 8
.again:
	jmp .again
}
