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

// For one CPU with interrupts off. Pages of any other mapping keep their entry, so `pat[0]` has to stay what
// the loader relies on. The order of the steps joins two: changing the PAT (Intel volume 3A, 14.12.4, which
// refers to 14.11.8) and giving a page another type (the same 14.12.4, and AMD volume 2, 7.8.7).
set_memory_type :: proc(block: []u32, pat: Pat, index: u64) {
	CACHE_DISABLE :: 1 << 30
	NOT_WRITE_THROUGH :: 1 << 29
	GLOBAL_PAGES :: 1 << 7
	PROCESS_CONTEXTS :: 1 << 17
	read_cr0 :: asm() -> (value: u64) [#volatile] {mov value, %cr0}
	write_cr0 :: asm(value: u64) [#volatile, #clobber memory] {mov %cr0, value}
	write_cr3 :: asm(value: u64) [#volatile, #clobber memory] {mov %cr3, value}
	read_cr4 :: asm() -> (value: u64) [#volatile] {mov value, %cr4}
	wbinvd :: asm() [#volatile, #clobber memory] {wbinvd}
	wrmsr :: asm(register, low, high: u32) [register = %ecx, low = %eax, high = %edx, #volatile, #clobber memory] {wrmsr}

	if read_cr4() & (GLOBAL_PAGES | PROCESS_CONTEXTS) != 0 {
		fail("memory type: writing CR3 does not empty the TLB, CR4 is ", Hex(read_cr4()))
	}
	for_pages(block, .Check, index)

	cr0 := read_cr0() &~ (CACHE_DISABLE | NOT_WRITE_THROUGH)
	write_cr0(cr0 | CACHE_DISABLE)
	wbinvd()
	for_pages(block, .Remove, index)
	write_cr3(read_cr3())
	wbinvd()

	bits := transmute(u64)pat
	wrmsr(PAT_REGISTER, u32(bits), u32(bits >> 32))
	write_cr3(read_cr3())
	wbinvd()
	for_pages(block, .Map, index)
	write_cr0(cr0)

	if read_pat() != pat {fail("memory type: the PAT reads back as ", Hex(transmute(u64)read_pat()))}
	for_pages(block, .Read_Back, index)
}

Page_Step :: enum {Check, Remove, Map, Read_Back}

for_pages :: proc(block: []u32, step: Page_Step, index: u64) {
	first := u64(uintptr(raw_data(block)))
	end := (first + u64(len(block)) * 4 + PAGE - 1) &~ (PAGE - 1)
	for at := first; at < end; {
		entry, size := find_entry(at)
		changed, type := PRESENT | index_bits(7, size), PRESENT | index_bits(index, size)
		switch step {
		case .Check:
			// Does not happen: the loader maps the screen by itself, and take_pixels gives whole large pages.
			if entry^ & PRESENT == 0 || at % size != 0 || at + size > end {
				fail("memory type: the page of ", int(size), " bytes at ", Hex(at), " is shared or missing")
			}
		case .Remove:
			entry^ &~= PRESENT
		case .Map:
			entry^ = entry^ &~ changed | type
		case .Read_Back:
			if entry^ & changed != type {fail("memory type: entry of ", Hex(at), " reads back as ", Hex(entry^))}
		}
		at += size
	}
}

// The third bit has another place in the entry of a large page.
index_bits :: proc(index, size: u64) -> u64 {
	return index & 3 << 3 | index >> 2 << (7 if size == PAGE else 12)
}

// The last entry on the way, also when it is not present: the way there does not need it.
find_entry :: proc(at: u64) -> (entry: ^u64, size: u64) {
	table := mapped(Phys(read_cr3() & ADDRESS), u64)
	for shift := uint(39); ; shift -= 9 {
		entry = &table[at >> shift & 511]
		if shift == 12 || shift < 39 && entry^ & LARGE != 0 {return entry, 1 << shift}
		if entry^ & PRESENT == 0 {fail("memory type: ", Hex(at), " is not mapped")}
		table = mapped(Phys(entry^ & ADDRESS), u64)
	}
}
