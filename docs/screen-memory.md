# Screen memory

What the CPU does with memory of the types WB, WC, WT and UC, as far as it matters for a framebuffer, and what is left of it in a virtual machine. Read in manuals and source, retrieved 2026-12-26. Nothing here was tried on a machine.

| Short | Manual | Publication, revision, date |
|---|---|---|
| AMD 1 | [Architecture Programmer's Manual, volume 1](https://docs.amd.com/api/khub/documents/OdDzCKsU4uf~KbI1htdPvA/content) | 24592, 3.25, May 2026 |
| AMD 2 | [the same, volume 2](https://docs.amd.com/api/khub/documents/LNBl5evreogi0r25VIFF2g/content) | 24593, 3.46, October 2026 |
| AMD 3 | [the same, volume 3](https://docs.amd.com/api/khub/documents/BqEoC2FadIAgbrUdEzDJIg/content) | 24594, 3.39, October 2026 |
| Zen 3 | [Software Optimization Guide, EPYC 7003 (zip)](https://docs.amd.com/api/khub/documents/evLVi6~ZqtLjeStmBSVThA/content) | 56665, 3.00, November 2020 |
| Zen 5 | [Software Optimization Guide, Zen5 (zip)](https://docs.amd.com/api/khub/documents/RCLISlZoOyWkKA9SYwLLDQ/content) | 58455, 1.00, August 2024 |
| Intel 1 | [Software Developer's Manual, volume 1](https://cdrdv2.intel.com/v1/dl/getContent/671436) | 253665, 093, September 2026 |
| Intel 3 | [the same, volume 3A](https://cdrdv2.intel.com/v1/dl/getContent/671190) | 253668, 093, September 2026 |
| Intel opt | [Optimization Reference Manual, volume 1](https://cdrdv2.intel.com/v1/dl/getContent/671488) | 248966, 051, October 2026 |
| Fog | [Agner Fog, Instruction tables](https://www.agner.org/optimize/instruction_tables.pdf), measured by the author | 2025-09-20 |

| Source | Commit | Commit date | Read |
|---|---|---|---|
| Linux | [`a79543c`](https://github.com/torvalds/linux/tree/a79543c10b2022bbe6bc557a4c2f945f3b959e9e) | 2026-12-24 | `arch/x86/kvm`, `virt/kvm`, `arch/x86/mm/pat`, `arch/x86/kernel/cpu/cacheinfo.c`, drivers for firmware framebuffers |
| QEMU | [`90f5102`](https://github.com/qemu/qemu/tree/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093) | 2026-12-26 | `hw/display`, `accel/kvm`, `target/i386`, `ui`, `system` |
| EDK2 | [`09876a7`](https://github.com/tianocore/edk2/tree/09876a7a36445b4ee292264c069fb64ec8590a70) | 2026-12-26 | `OvmfPkg`, `MdeModulePkg`, `UefiCpuPkg` |
| Limine | [`6fc3a95`](https://github.com/limine-bootloader/limine/tree/6fc3a9586270de622bf92391b031f7767ee9cd84) | 2026-12-16 | `common/lib/fb.c`, `common/mm` |

`§` is a section number. Sentences starting with "Conclusion:" are not in a manual or in source, sentences starting with "Measured:" come from [measurements.md](measurements.md).

## Summary

- Written to the screen with WC, neighbouring pixels are collected and leave the CPU 64 bytes at a time. With UC each store leaves by itself, in order.
- Reading is never cached with UC and WC.
- WC in the PAT wins over whatever the MTRR says. WB in the PAT leaves the decision to the MTRR.
- KVM on AMD honours the PAT of the guest. The MTRRs of the guest are stored and have no effect. For a guest inside a guest, the PAT of the outer guest counts, unless a switch is set.
- KVM on Intel forces WB unless told otherwise.
- Under KVM the framebuffer of QEMU is ordinary memory. The first write to each 4 KiB page after a display refresh costs an exit from the guest, or an entry in a log on CPUs that keep one.

## The types

| | WB | WT | WC | UC |
|---|---|---|---|---|
| Reads cached | yes | yes | no | no |
| Writes cached | yes | no new lines; memory is always written | no | no |
| Reads ahead of need | yes | yes | yes | no |
| Writes may change order | no | no | yes | no |
| Writes collected | yes | yes, but see below | yes | no |

- AMD: AMD 2 §7.4, tables 7-2 and 7-3. Intel: Intel 3 §14.3, table 14-2. Both agree on the first four rows.
- Collected for WT and WB: "allowed" in AMD 2 table 7-2 and in Intel 3 §14.3. Zen 3 §2.13.3 and Zen 5 §2.13.4 say that their buffers do not combine stores to UC, WP, WT and WB, except with instructions like `movnti`.
- UC- is UC that can be overridden by WC in an MTRR (AMD 2 §7.8.1, Intel 3 §14.3).
- CD is a kind of UC the CPU arrives at by itself, mostly when PAT and MTRR disagree. An access also looks into the caches, writes back a changed line and drops it (AMD 2 §7.4).
- WC+ is WC that also looks into the caches of all CPUs. It appears only with nested paging (AMD 2 §7.4, §15.25.9).
- UC and CD should not be used with x87, MMX, SSE or AVX instructions; they may touch a place more than once (AMD 2 §7.4.3). Intel says the same of UC and leaves it to the implementation (Intel 3 §14.3, note).
- Intel advises WC for framebuffers whenever possible. UC gives very many small transfers, WT pushes nearly everything else out of the caches (Intel 3 §14.3.2).

## The buffers for WC

| CPU | Size of one | Number |
|---|---|---|
| Zen 3 | 64 bytes | 8 lines collected at the same time, 7 from one thread (§2.13.4) |
| Zen 5 | 64 bytes | 12, 11 from one thread if both threads run (§2.13.5) |
| Intel Core | 64 bytes | 8 for each core |
| Intel from Nehalem | 64 bytes | 10 |
| Intel from Ice Lake client | 64 bytes | 12 (Intel opt §3.6.9) |

Size and number are not part of the architecture (AMD 2 §7.5.2, Intel 3 §14.3.1).

- A full buffer goes out as one transfer of 64 bytes. A buffer that is not full goes out in parts: 16 bytes on AMD (Zen 5 §2.13.5), 8 bytes on Intel (Intel 3 §14.3.1).
- Stores need not be neighbours in time. Any store into the 64 bytes of a buffer is collected; a second store to the same place replaces the first (AMD 2 §7.5.2, Intel 3 §14.3.1).
- The order in which buffers go out is not fixed (Intel 3 §14.3.1).
- A partly filled buffer may stay for a long time (Zen 5 §2.13.4).

What empties them:

| | AMD 2 §7.5.2 | Zen 5, table 9 | Intel 3 §14.3 |
|---|---|---|---|
| `sfence` | yes | yes | yes |
| `mfence` | by its description in §7.5.1 | yes | yes |
| serializing instruction, for example `cpuid`, `invlpg`, `mov` to CR3, `iretq` | yes | yes | yes |
| `in`, `out` | yes | yes | not listed |
| `lock`, `xchg` | yes | yes | `lock` |
| interrupt, exception | yes | yes | interrupt |
| read or write of UC memory | yes | yes | yes |
| read of WC memory | not listed | only if it reads from a buffered line | not listed |
| all 64 bytes written | | yes | the CPU may |
| no buffer free | yes | the oldest | the CPU may |
| the CPU sets an accessed or dirty bit in a page table | | yes | not listed |
| leaving or entering a guest | yes, §15.25.9 | | not looked at |

Conclusion:

- A frame drawn with WC ends with `sfence`. Without it the last pixels can stay in a buffer until something else empties it.
- Writing to more than 8 to 12 rows in turn, for example a glyph drawn column by column, sends buffers out before they are full. Drawing row by row avoids that.
- A box whose left or right edge does not lie on 64 bytes, which is 16 pixels of 4 bytes, costs transfers in parts for each row. High, narrow boxes suffer most. The plan's wide and high box of the same size would show it on real screen memory.
- An interrupt in the middle of a row sends a buffer out early. No pixel is lost.

## MTRR and PAT together

The effective type (AMD 2 §7.8.5, table 7-11; Intel 3 §14.5.2.2, table 14-7). Where they differ: AMD / Intel.

| PAT | MTRR UC | MTRR WC | MTRR WT | MTRR WB |
|---|---|---|---|---|
| UC | UC | CD / UC | CD / UC | CD / UC |
| UC- | UC | WC | CD / UC | CD / UC |
| WC | WC | WC | WC | WC |
| WT | UC | CD / UC | WT | WT |
| WB | UC | WC | WT | WB |

- Where Intel says UC and AMD says CD, Intel's CPU also looks into its caches (note 2 of table 14-7).
- After a reset the PAT holds WB, WT, UC-, UC and the same four again, no WC. The index is made of the bits PAT, PCD, PWT of the last page table entry (AMD 2 §7.8.2, table 7-10; Intel 3 §14.12.4, tables 14-11 and 14-12).
- Linux uses WB, WC, UC-, UC, WB, WP, UC-, WT ([memtype.c L333-L345](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/mm/pat/memtype.c#L333-L345)).
- MTRRs with different types inside one 2 MiB page: undefined on AMD (AMD 2 §7.7.4).
- With several CPUs, MTRRs, PAT and CR0.CD must be the same on all (AMD 2 §7.7.5, §7.8.6).

Conclusion: the loader maps with entry 0, WB, so the framebuffer gets exactly the type in the MTRR. With UC there, WC is reached by the PAT alone. A framebuffer cached like ordinary memory on a real PC needs a change of the MTRR.

## The same store in different ways

| | WB | WC | UC |
|---|---|---|---|
| ordinary store | into the cache; a line not there is read first | collected | one by one |
| `rep stos`, `rep movs`, Intel | in groups | in groups | element by element |
| `rep stos`, `rep movs`, AMD | see below | not found | not found |
| `movnti`, Intel | treated as WC: a cached line is thrown out, the store is collected and goes to memory | collected | stays UC |
| `movnti`, AMD | collected (Zen 3 §2.13.3, Zen 5 §2.13.4) | collected | not found |

- Intel: the fast form works in groups of elements and is used only if source and destination are both WB or WC (Intel 1 §7.3.9.3). Conclusion: with UC, `rep stosq` gives one write per 8 bytes, `rep stosb` one per byte. Clearing or copying with the largest element is right there.
- Zen 5 §2.13.6: from the size of the third-level cache on, the string instructions write past the caches through the WC buffers. Below that, lines that are overwritten completely are not read first, in some configurations. The type of memory is not mentioned.
- AMD 3 §1.2.6 advises the largest element for repeated moves. It warns that the repeat prefix can cost time to set up, and that with a variable count a plain loop can sometimes avoid that.
- Short strings on Zen 2 to Zen 5: about one clock cycle per element or less (Fog, pp. 105, 117, 129, 146). These are lowest values; the type of memory is not named.
- The cost of short strings into WC memory: not found, neither in the AMD volumes and guides nor in Fog. Zen 5 §2.13.6 says that all stores before a string instruction become visible before its first one, and all of its own before any later store. The Zen 3 guide says nothing on it.

Conclusion: with WC, becoming visible means leaving the buffer. A string instruction for each short row could then wait every time until the row before has gone out to memory, and plain stores do not. If that is the reason, plain stores with `sfence` after each row are as slow. Measured: they are, and without `sfence` they take less than a quarter of the time.

Further:

- `movnti` on UC or WP memory: the type wins (Intel 1 §10.4.6.2). AMD 2 §7.5.2 lists it among the instructions that write to WC memory.
- `movnti` is weakly ordered and needs `sfence` (AMD 3, `MOVNTI`; Intel 1 §10.4.6.2).
- Reading from WC in blocks of 64 bytes exists as `movntdqa` (Intel 1 §5.10.3). It needs vector registers.

Conclusion: on the framebuffer of QEMU, `movnti` makes ordinary memory behave like WC for writing, without any change to page tables. It can be compared with the PAT way as a check on whether the setting counts.

## Changing the type

### A page

Both makers ask for the same: never two mappings of one page with different kinds of type at the same time, and no leftovers.

| Step | AMD 2 §7.8.7, table 7-12 | Intel 3 §14.12.4 |
|---|---|---|
| 1 | remove the old mapping (P=0) | the same |
| 2 | flush the TLB on every CPU that may have used it, also ahead of need | the same |
| 3 | flush the page from the caches, only for a change from WB, WT or WP to UC or WC | map with the new type |
| 4 | map with the new type | flush the caches; not needed if the CPU watches its own caches, CPUID 1 EDX bit 27 |

- AMD gives the flush of the caches as a step in addition, after the flush of the TLB; whether it has to come before the new mapping is not said. Conclusion: before it is the safe order for both.
- From UC or WC to anything: no flush of the caches (AMD 2 table 7-12).
- An entry that goes from P=0 to P=1 needs no flush of the TLB (Intel 3 §5.10.4.3).
- Global pages: a write to CR3 leaves them in the TLB. `invlpg` for the page or a change of CR4.PGE removes them (AMD 2 §5.5.3, Intel 3 §5.10.4.1).
- Flushing the caches: `clflush` for each line, or `wbinvd` if there are very many (Intel 3 §14.12.4). On AMD `mfence` before and after the `clflush`es keeps them in order with other accesses (AMD 3, `CLFLUSH`).
- Linux does not unmap first. It changes the entry in place, flushes the TLB, then the lines with `clflushopt` ([set_memory.c L2159-L2182](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/mm/pat/set_memory.c#L2159-L2182), [L460-L492](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/mm/pat/set_memory.c#L460-L492)).

Two mappings with different types: AMD allows a mix inside WB, WT, WP and inside UC, WC, but not across; the result is stale data (AMD 2 §7.8.7). Intel does not support any mix, and names WC beside a cached one as the worst: a WC write may not look into the caches (Intel 3 §14.12.4). Conclusion: the loader maps the framebuffer once, at the direct map address. The kernel should change that mapping, not add a second.

### The PAT register

A new value changes every page that uses the entry. All affected TLB entries have to go, global ones too, and the caches where needed. Intel 3 §14.12.4 refers to the procedure for the MTRRs, §14.11.8:

| Step | §14.11.8, some steps joined | Exception |
|---|---|---|
| 1 | all CPUs together, interrupts off | |
| 2 | CR0.CD=1, NW=0 | |
| 3 | `wbinvd` | may be left out if the CPU watches its own caches, but not from WB to UC for the memory of a device |
| 4 | flush the TLB: clear CR4.PGE and PCIDE if set, else write CR3 to itself | |
| 5 | write the register | |
| 6 | flush the caches and the TLB again | the caches: not needed on Pentium 4, Xeon and P6, may be needed on later CPUs |
| 7 | CR0.CD=0, NW=0, then CR4 as before | |
| 8 | wait for all CPUs, interrupts on | |

- AMD: a procedure for the register was not found. PAT and CR0.CD have to be the same on all CPUs (AMD 2 §7.8.6).
- AMD: nothing was found that allows leaving out the flush of the caches. CPUID 1 EDX bit 27, by which Intel's CPUs report that they watch their own caches, is reserved (AMD 3, appendix E).
- Linux leaves out `wbinvd` when the CPU reports that bit, for the MTRRs ([cacheinfo.c L650-L692](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kernel/cpu/cacheinfo.c#L650-L692)). For the PAT alone it writes the register and flushes the TLB, nothing else ([memtype.c L226-L239](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/mm/pat/memtype.c#L226-L239)).
- A PAT entry above 3 needs the PAT bit: bit 7 in a 4 KiB entry, bit 12 in a 2 MiB entry (AMD 2 §7.8.2).
- WC sits in entry 1 in Linux, in entry 4 in SerenityOS ([Processor.cpp L544-L554](https://github.com/SerenityOS/serenity/blob/091b027deb78b7944bb64656d0c5141f3c0b6fa2/Kernel/Arch/x86_64/Processor.cpp#L544-L554)), in entry 7 in ToaruOS ([main.c L271-L286](https://github.com/klange/toaruos/blob/60b54503807a38ae1f0692d44cf8b569301febbc/kernel/arch/x86_64/main.c#L271-L286)), in entry 5 in the Limine protocol.

Conclusion: the register is best written once, at the start, before any page uses an entry that changes. After that only page entries change, and the steps for a page are enough.

## Under KVM

### AMD

- With nested paging the guest has a PAT of its own, in the field `g_pat` of the control block. The type from it is combined with the type of the outer page tables, then with the MTRRs of the real machine. There are no guest MTRRs in hardware (AMD 2 §15.25.9).
- KVM leaves the outer type at entry 0 and insists that this is WB ([x86.c L7099-L7110](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/x86.c#L7099-L7110)). The hook that would set another one ([spte.c L246-L248](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/mmu/spte.c#L246-L248)) was found only for Intel. A write of the guest to its PAT goes into `g_pat` ([svm.c L3073-L3081](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/svm.c#L3073-L3081)).
- The guest's MTRRs are checked and stored ([mtrr.c L96-L109](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/mtrr.c#L96-L109)). No use of the stored values was found outside this file.
- `wbinvd` in the guest leaves the guest and is then skipped, unless a device that accesses memory past the caches is passed through ([svm.c L1187](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/svm.c#L1187), [x86.c L2553-L2556](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/x86.c#L2553-L2556), [L5495-L5516](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/x86.c#L5495-L5516)).
- CR0.CD set by the guest is cleared again by default ([svm.c L1842-L1848](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/svm.c#L1842-L1848)).

From tables 15-19 and 15-20 of AMD 2, outer type WB and real MTRR WB:

| Guest PAT | WB | WT | WC | UC-, UC |
|---|---|---|---|---|
| Effective | WB | WT | WC+ | CD |

Conclusion:

- All three types of the plan can be had in a guest on AMD, by the PAT. WC+ and CD also look into the caches, so times differ from a real screen.
- What the guest's firmware put into the MTRRs does not count. A framebuffer the firmware marked UC is still WB for the guest if the page table says WB.
- Reading the PAT register back proves nothing: KVM returns what was stored. Only times, or a count, show whether it works.
- Every exit from the guest empties the WC buffers.
- For the flush of the caches when the type changes, `clflush` on each line works in a guest, `wbinvd` does nothing. Whether a kernel does these steps right cannot be seen in such a guest: leaving them out changed nothing in the times.

### A guest inside a guest, AMD

- By default the inner guest runs with the PAT of the outer one ([nested.c L778-L783](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/nested.c#L778-L783)). The documentation calls this old behaviour that does not match the architecture ([api.rst L8837-L8849](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/Documentation/virt/kvm/api.rst?plain=1#L8837-L8849)).
- With the quirk `KVM_X86_QUIRK_NESTED_SVM_SHARED_PAT` disabled, and nested paging used for the inner guest, its own PAT counts ([svm.h L659-L667](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/svm.h#L659-L667)). The switch was found in v7.2 and not in v7.1. Linux 6.12 has no choice: its source notes that the two should be merged ([nested.c L532-L539](https://github.com/torvalds/linux/blob/adc218676eef25575469234709c2d87185ca223a/arch/x86/kvm/svm/nested.c#L532-L539)).

Conclusion: the version of Linux that counts here is the one on the real machine, not the one in the outer guest. The bits PAT, PCD, PWT in the inner guest's page tables pick an entry of the outer guest's table. If the outer guest is Linux, PWT alone (entry 1) means WC and PWT with PCD (entry 3) means UC, whatever the inner guest wrote into its own PAT. An inner guest that puts WC into entry 1 and uses that gets WC either way. WC in entry 4, 5, 6 or 7 does not work there. Measured: entry 1 was WC and entry 3 UC also with a table in the inner guest that said the opposite.

### Intel

- KVM forces WB unless a device that accesses memory past the caches is passed through ([vmx.c L7668-L7693](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/vmx/vmx.c#L7668-L7693)). The quirk `KVM_X86_QUIRK_IGNORE_GUEST_PAT` can be disabled, if the CPU watches its own caches. The reason given is guests that map the video memory as UC and become slow ([api.rst L8807-L8827](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/Documentation/virt/kvm/api.rst?plain=1#L8807-L8827)).
- QEMU has the option `honor-guest-pat` for it. It starts as off ([kvm-all.c L4287](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/accel/kvm/kvm-all.c#L4287)); its help text says auto ([kvm.c L7166-L7172](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/target/i386/kvm/kvm.c#L7166-L7172)).

### Without KVM

QEMU's own CPU stores the PAT and returns it ([misc_helper.c L196-L198](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/target/i386/tcg/system/misc_helper.c#L196-L198), [L356-L358](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/target/i386/tcg/system/misc_helper.c#L356-L358)). No other use was found in `target/i386`. Conclusion: types have no effect there.

## The framebuffer of QEMU under KVM

- The video memory of the standard VGA device is ordinary memory of the QEMU process ([vga.c L2265-L2266](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/hw/display/vga.c#L2265-L2266)), given to the guest as a memory window of the PCI device ([vga-pci.c L253](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/hw/display/vga-pci.c#L253)). A write of the guest does not leave the guest.
- To know what to show, QEMU asks for written pages from the start ([vga.c L2298](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/hw/display/vga.c#L2298), [L1486-L1489](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/hw/display/vga.c#L1486-L1489)), which sets the flag for KVM's log ([kvm-all.c L801-L803](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/accel/kvm/kvm-all.c#L801-L803)).
- At each refresh it fetches and clears the log for the visible part ([vga.c L1697-L1701](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/hw/display/vga.c#L1697-L1701)). Every row of pixels that touches a written page is passed on as changed, full width ([L1716-L1748](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/hw/display/vga.c#L1716-L1748)).
- Clearing makes KVM protect these pages against writing again, in units of 4 KiB; larger pages are split. On CPUs that log written pages by themselves, the dirty bit is cleared instead ([mmu.c L1477-L1522](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/mmu/mmu.c#L1477-L1522)).
- Without such a log in the CPU, the next write to such a page leaves the guest. KVM makes the page writable, notes it and goes back ([mmu.c L3905-L3921](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/mmu/mmu.c#L3905-L3921), [L3797-L3798](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/mmu/mmu.c#L3797-L3798)).
- The log of the CPU is called PML. AMD: CPUID Fn8000_000A ECX bit 4 (AMD 2 §15.25.16). KVM uses it if present ([svm.c L5844](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/svm.c#L5844)). It is off while an inner guest runs ([nested.c L903-L908](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/arch/x86/kvm/svm/nested.c#L903-L908)).
- A refresh comes every 30 ms with a display, up to 3 s apart when idle ([console.h L39-L40](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/include/ui/console.h#L39-L40), [console.c L100-L124](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/ui/console.c#L100-L124)). VNC slows down in steps of 50 ms while nothing changes, and does not ask at all without a viewer ([vnc.c L3269-L3306](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/ui/vnc.c#L3269-L3306)). The timer runs only if a display wants it ([console.c L131-L144](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/ui/console.c#L131-L144)). A picture taken through QEMU's control connection starts a refresh too ([ui-qmp-cmds.c L352](https://github.com/qemu/qemu/blob/90f510207ed9b3dbef2ac81bd89fcbe0e8b07093/ui/ui-qmp-cmds.c#L352)).

Conclusion:

| Screen, 4 bytes per pixel | Pages of 4 KiB, at most one exit each after a refresh |
|---|---|
| 1280x800 | 1000 |
| 1920x1080 | 2025 |
| 3840x2160 | 8100 |

- In a guest inside a guest each of these exits first goes to the real machine's KVM, then to the outer guest's, and back the same way. It costs more there.
- The cost depends on how many pages are touched after a refresh, not on how many pixels. A row of 1920 pixels is 7680 bytes, so a box one pixel wide and 1080 high touches 1080 of the 2025 pages.
- Times of the first frame after a refresh are not comparable with the following ones. For timing: no display, no VNC, no picture taken while the clock runs, and one full write of the screen beforehand. Then no write costs an exit while the clock runs.
- The copy in ordinary memory is not logged unless something else asks for it. Part of the difference between drawing on the screen and drawing in ordinary memory comes from the log, not from the memory.

## What firmware does with the framebuffer

| | Type | Source |
|---|---|---|
| OVMF in QEMU | UC by MTRR from the start of the 32-bit window of PCI devices to 4 GiB, and from 640 KiB to 1 MiB. Everything else WB | [MemDetect.c L1306-L1332](https://github.com/tianocore/edk2/blob/09876a7a36445b4ee292264c069fb64ec8590a70/OvmfPkg/Library/PlatformInitLib/MemDetect.c#L1306-L1332) |
| OVMF, driver for the VGA device | WC by MTRR, but only with a build option that is off by default | [Gop.c L140-L154](https://github.com/tianocore/edk2/blob/09876a7a36445b4ee292264c069fb64ec8590a70/OvmfPkg/QemuVideoDxe/Gop.c#L140-L154), [OvmfPkg.dec L506-L509](https://github.com/tianocore/edk2/blob/09876a7a36445b4ee292264c069fb64ec8590a70/OvmfPkg/OvmfPkg.dec#L506-L509) |
| EDK2, driver for the PCI host bridge | UC unless the platform asks for WB or WC | [PciHostBridge.c L697-L711](https://github.com/tianocore/edk2/blob/09876a7a36445b4ee292264c069fb64ec8590a70/MdeModulePkg/Bus/Pci/PciHostBridgeDxe/PciHostBridge.c#L697-L711) |
| a Lenovo laptop, 2014 | UC by MTRR. WC through the page tables made booting 60 % shorter | [FreeBSD r268624](https://lists.freebsd.org/pipermail/svn-src-head/2014-July/060460.html) |
| a machine with Intel graphics, 2011 | UC mapping by the kernel. 5.8 s from the framebuffer driver to the graphics driver, 1.7 s with WC | [Linux `3c004b4`](https://github.com/torvalds/linux/commit/3c004b4f7eab239e726c6dde0f6cfca46a96956b) |
| a PC with a Quadro FX580 in a VESA mode | no MTRR for it and UC: 1.48 s for a test. WC by MTRR: 0.148 s | [FreeBSD forum](https://forums.freebsd.org/threads/46723/) |

Not found: a survey of real PCs, or a rule that firmware has to follow. The UEFI specification was not read for this.

- EDK2 sets the types through the MTRRs, not the PAT ([CpuDxe.c L355-L394](https://github.com/tianocore/edk2/blob/09876a7a36445b4ee292264c069fb64ec8590a70/UefiCpuPkg/CpuDxe/CpuDxe.c#L355-L394)).
- Linux does not rely on the firmware: it maps such framebuffers WC if the memory map allows it, then UC, WT, WB ([efidrm.c L262-L295](https://github.com/torvalds/linux/blob/a79543c10b2022bbe6bc557a4c2f945f3b959e9e/drivers/gpu/drm/sysfb/efidrm.c#L262-L295)).
- Limine maps the framebuffer WC for its own drawing, by the PAT on UEFI and by a free MTRR on BIOS ([fb.c L59-L78](https://github.com/limine-bootloader/limine/blob/6fc3a9586270de622bf92391b031f7767ee9cd84/common/lib/fb.c#L59-L78)). Its protocol hands it to the kernel as WC in PAT entry 5 ([PROTOCOL.md, Caching](https://github.com/limine-bootloader/limine-protocol/blob/877c2d4c50e170575f8b8e7fbf7b8fa89b1dc157/PROTOCOL.md#caching)).
- WC has a price for others: on a machine with two Xeon processors, the other cores of the same processor became ten times slower or more while one wrote to the framebuffer, which is why Linux has the option `nowc` ([patch](https://patchwork.kernel.org/project/linux-fbdev/patch/20170718060909.5280-1-airlied@redhat.com/)) and FreeBSD one for the type ([`8dff0b6`](https://github.com/freebsd/freebsd-src/commit/8dff0b6761407357c5bb42ee799c5c9f465557a3)).

Conclusion: on a real PC the loader's mapping most likely ends as UC, because the firmware marks the window of PCI devices that way. In QEMU with KVM it is WB.
