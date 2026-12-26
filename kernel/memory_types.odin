// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

// How the CPU caches a page: three bits of its page table entry pick one of the eight types in the PAT.

Memory_Type :: enum u8 {
	Uncached        = 0,
	Write_Combining = 1,
	Write_Through   = 4,
	Write_Protected = 5,
	Write_Back      = 6,
	Uncached_Minus  = 7, // uncached, but the MTRRs can turn it into write-combining
}

Pat :: distinct [8]Memory_Type
PAT_REGISTER :: 0x277

PRESENT :: 1 << 0
LARGE :: 1 << 7
ADDRESS :: 0x000f_ffff_ffff_f000

read_cr3 :: asm() -> (value: u64) [#volatile] {mov value, %cr3}

read_pat :: proc() -> Pat {
	rdmsr :: asm(register: u32) -> (low, high: u32) [register = %ecx, low = %eax, high = %edx, #volatile] {rdmsr}
	low, high := rdmsr(PAT_REGISTER)
	return transmute(Pat)(u64(high) << 32 | u64(low))
}

// Pages of any other mapping keep their entry, so `pat[0]` has to stay what the loader relies on.
// The order is the one the Intel manual gives for changing the PAT (volume 3, "Programming the PAT"):
// caches off and empty, no translation left over, change, the same again, caches on.
set_memory_type :: proc(block: []u32, pat: Pat, index: u64) {
	CACHE_DISABLE :: 1 << 30
	read_cr0 :: asm() -> (value: u64) [#volatile] {mov value, %cr0}
	write_cr0 :: asm(value: u64) [#volatile, #clobber memory] {mov %cr0, value}
	write_cr3 :: asm(value: u64) [#volatile, #clobber memory] {mov %cr3, value}
	wbinvd :: asm() [#volatile, #clobber memory] {wbinvd}
	wrmsr :: asm(register, low, high: u32) [register = %ecx, low = %eax, high = %edx, #volatile, #clobber memory] {wrmsr}

	first := u64(uintptr(raw_data(block)))
	end := (first + u64(len(block)) * 4 + PAGE - 1) &~ (PAGE - 1)

	cr0 := read_cr0()
	write_cr0(cr0 | CACHE_DISABLE)
	wbinvd()
	write_cr3(read_cr3())

	bits := transmute(u64)pat
	wrmsr(PAT_REGISTER, u32(bits), u32(bits >> 32))
	for at := first; at < end; {
		entry, size := find_entry(at)
		// Does not happen: the loader maps the screen by itself, and take_pixels gives whole large pages.
		if at % size != 0 || at + size > end {
			fail("memory type: a page of ", int(size), " bytes at ", Hex(at), " is shared")
		}
		entry^ = entry^ &~ index_bits(7, size) | index_bits(index, size)
		at += size
	}

	write_cr3(read_cr3())
	wbinvd()
	write_cr0(cr0)

	if read_pat() != pat {fail("memory type: the PAT reads back as ", Hex(transmute(u64)read_pat()))}
	for at := first; at < end; {
		entry, size := find_entry(at)
		if entry^ & index_bits(7, size) != index_bits(index, size) {
			fail("memory type: entry of ", Hex(at), " reads back as ", Hex(entry^))
		}
		at += size
	}
}

// The third bit has another place in the entry of a large page.
index_bits :: proc(index, size: u64) -> u64 {
	return index & 3 << 3 | index >> 2 << (7 if size == PAGE else 12)
}

find_entry :: proc(at: u64) -> (entry: ^u64, size: u64) {
	table := mapped(Phys(read_cr3() & ADDRESS), u64)
	for shift := uint(39); ; shift -= 9 {
		entry = &table[at >> shift & 511]
		if entry^ & PRESENT == 0 {fail("memory type: ", Hex(at), " is not mapped")}
		if shift == 12 || shift < 39 && entry^ & LARGE != 0 {return entry, 1 << shift}
		table = mapped(Phys(entry^ & ADDRESS), u64)
	}
}
