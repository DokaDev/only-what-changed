// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

// Version 0.1 of what the loader hands over: uefi-elf-loader/docs/boot-info.md.
Boot_Info :: struct {
	magic:                                    u64,
	major, minor:                             u16,
	total_size:                               u32,
	flags:                                    u64,
	hhdm_offset:                              u64,
	memmap_addr:                              Phys,
	memmap_count, memmap_stride:              u64,
	fb_addr:                                  Phys,
	fb_size:                                  u64,
	fb_width, fb_height, fb_pitch:            u32,
	fb_bpp, _:                                u16,
	fb_red_mask, fb_green_mask, fb_blue_mask: u32,
	_:                                        u32,
	rsdp_addr:                                Phys,
	kernel_phys_base, kernel_virt_base:       u64,
	kernel_size:                              u64,
	efi_system_table, efi_memmap_addr:        Phys,
	efi_memmap_size:                          u64,
	efi_desc_size, efi_desc_version:          u32,
}
#assert(size_of(Boot_Info) == 168)
#assert(offset_of(Boot_Info, total_size) == 12)
#assert(offset_of(Boot_Info, memmap_addr) == 32)
#assert(offset_of(Boot_Info, fb_addr) == 56)
#assert(offset_of(Boot_Info, fb_bpp) == 84)
#assert(offset_of(Boot_Info, fb_red_mask) == 88)
#assert(offset_of(Boot_Info, rsdp_addr) == 104)
#assert(offset_of(Boot_Info, efi_desc_version) == 164)

FRAMEBUFFER_PRESENT :: 1 // bit of flags

Region :: struct {
	base:   Phys,
	length: u64,
	kind:   u32,
	_:      u32,
}
#assert(size_of(Region) == 24)

USABLE :: 1 // the only kind of region the kernel touches

check_boot_info :: proc(info: ^Boot_Info) {
	if info.magic != 0xeea6e7b41e726fd4 {fail("boot info: magic is ", Hex(info.magic))}
	if info.major != 0 {fail("boot info: version ", int(info.major), ".", int(info.minor))}
	if info.total_size < size_of(Boot_Info) {fail("boot info: only ", int(info.total_size), " bytes")}
	if info.memmap_stride < size_of(Region) || info.memmap_stride % 8 != 0 {
		fail("boot info: memory map entries of ", int(info.memmap_stride), " bytes")
	}
	say("kernel: boot info ", int(info.major), ".", int(info.minor), "\n")
}
