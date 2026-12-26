// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

Phys :: distinct u64

PAGE :: 4096
LARGE_PAGE :: 512 * PAGE

direct_map: u64
unused: struct {next, end: Phys}

// The loader maps all memory at one fixed distance.
mapped :: proc(at: Phys, $T: typeid) -> [^]T {
	return ([^]T)(uintptr(u64(at) + direct_map))
}

// Free memory is the largest usable region; the smaller ones are not needed.
init_memory :: proc(info: ^Boot_Info) {
	direct_map = info.hhdm_offset
	for i in 0 ..< info.memmap_count {
		region := mapped(info.memmap_addr + Phys(i * info.memmap_stride), Region)[0]
		if region.base % PAGE != 0 || region.length % PAGE != 0 {
			fail("memory map: entry ", int(i), " is ", Hex(region.base), ", ", Hex(region.length), " bytes")
		}
		if region.kind == USABLE && region.length > u64(unused.end - unused.next) {
			unused = {region.base, region.base + Phys(region.length)}
		}
	}
	say("kernel: free memory ", Hex(unused.next), " to ", Hex(unused.end), "\n")
}

// Never given back. Whole large pages, so that a block can get a memory type of its own: the result
// may be longer than asked for.
take_pixels :: proc(count: int) -> []u32 {
	size := Phys(count * 4 + LARGE_PAGE - 1) &~ (LARGE_PAGE - 1)
	block := (unused.next + LARGE_PAGE - 1) &~ (LARGE_PAGE - 1)
	if block + size > unused.end {fail("no free memory for ", count, " pixels")}
	unused.next = block + size
	return mapped(block, u32)[:size / 4]
}
