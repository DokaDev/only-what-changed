/* SPDX-License-Identifier: GPL-2.0-or-later */
/* One segment for each set of rights, each on pages of its own: uefi-elf-loader/docs/boot-info.md, section 4. */
ENTRY(_start)

PHDRS
{
    text PT_LOAD FLAGS(5);
    rodata PT_LOAD FLAGS(4);
    data PT_LOAD FLAGS(6);
}

/* Floating point without its instructions, which nobody has here. Conversions that are never called ask for
   it, and they are in the same object as comparing strings. A call would end in a page fault at address 0. */
PROVIDE(__mulsf3 = 0);
PROVIDE(__gesf2 = 0);

SECTIONS
{
    . = 0xffffffff80000000;
    .text : { *(.text .text.*) } :text
    . = ALIGN(4096);
    .rodata : { *(.rodata .rodata.* .data.rel.ro .data.rel.ro.*) } :rodata
    . = ALIGN(4096);
    .data : { *(.data .data.*) } :data
    .bss : { *(.bss .bss.* COMMON) } :data
    /DISCARD/ : { *(.eh_frame .comment .note.*) }
}
