# partial-redraw

Research notes: putting a picture on the screen without a graphics driver, all of it or only what changed, x86_64.
The kernel writes the pixels itself, into the framebuffer the firmware set up.

2026-12-26: finished, as far as it goes in a virtual machine. All ways draw the right picture, as an ordinary program and in the kernel, and their times are measured.

## Questions

- What does a frame cost when everything is drawn again, and what when only the changed part is? From which share of the screen on is it no longer worth it?
- Draw straight into the memory of the screen, or into ordinary memory and copy? What can be seen half drawn in the first case?
- How to keep track of what changed: one box around it, a list of boxes, a grid of marks, or a comparison with the last picture? What does keeping track cost, and how much is copied for nothing?
- Does the way the CPU caches the memory of the screen change the answers?
- Text that moves up by one line changes nearly every pixel. What is the cheapest way to do that?

Not looked at: windows that cover each other, drawing by the graphics card, waiting for the screen to be refreshed, more than one CPU.

## Known before the start

From the notes of [uefi-elf-loader](https://github.com/DokaDev/uefi-elf-loader):

- The loader hands over the address of the framebuffer, width, height, bytes per line and where each colour sits in a pixel. A line may be longer in memory than its pixels.
- It maps the framebuffer like ordinary memory and leaves it to the firmware to have it marked as not cached. In QEMU it is ordinary memory.
- 3840x2160 has about 8.3 million pixels. How long filling them takes on a real machine is not known.

What is to be tried and how: [plan.md](docs/plan.md).

## From reading

- 13 sources were read. The window systems draw in ordinary memory and copy. The small text consoles draw straight to the screen.
- What changed is kept as one box, as a list or region of boxes, as marked lines, or per character cell. Some small consoles keep nothing.
- No system compares whole pictures. The one that compares pixels does it in tiles of 16x16, only where something was marked.
- Text that moves up: four text consoles draw only the characters that are not the same as before at that place. Two kernel consoles move the pixels on the screen, one of them only as an option, and with that read from it.
- The firmware of a PC most likely leaves the memory of the screen uncached: every write goes out by itself. A kernel can have writes collected instead (write-combining) by changing its page table entries. Reading is slow in both cases.
- In a virtual machine the memory of the screen is ordinary memory. On AMD the type a kernel asks for in its page tables counts there too.

Sources: [existing-systems.md](docs/existing-systems.md), [screen-memory.md](docs/screen-memory.md).

## From trying

- Drawing in ordinary memory and copying what changed is the way to start with. It is the fastest or close to it for nearly every picture, however the memory of the screen is cached, and nothing is seen half drawn.
- Drawing only what changed stops being worth it when a third to two fifths of the screen is written. With small boxes at random places that is between 200 and 300 boxes, where only 9 to 14 % of the pixels really change. On an uncached screen it is still worth it with 1000 boxes.
- For up to ten small changes a short list of boxes is best, for one or two hundred a grid of 16x16. One box around everything is enough as long as only one thing changes.
- Comparing with the last picture only helps on an uncached screen.
- Drawing on the screen itself is as fast until something is mixed with the pixels below. Then the screen has to be read, and reading all of it takes about 60 ms if it is not cached like ordinary memory. When everything is drawn again, more than a quarter of the screen shows wrong pixels for a moment.
- Text that moves up: move the picture in ordinary memory, draw the new line, copy everything. On an uncached screen write only the characters or pixels that differ.
- Writing short rows with `rep` takes four to five times as long as with plain writes when writes are collected.
- Checks: 11640 frames compared pixel by pixel in the kernel, and the tests as an ordinary program. 185 of 198 mistakes put in on purpose were noticed. The other 13 with their reasons: [mistakes.md](docs/mistakes.md).

## Measurements

1280x800, in µs. Screen: write-combining, the type a kernel would choose on a PC. In a virtual machine, on one AMD CPU.

| Picture | All, on the screen | All, in memory, copied | What changed, in memory, copied |
|---|---|---|---|
| one letter | 15763 | 2140 | 0.7 |
| moving box | 20122 | 1957 | 78 |
| 100 small boxes | 19400 | 2557 | 882 |
| 300 small boxes | 24001 | 2029 | 2045 |
| everything | 15670 | 1910 | 1877 |

All of them, with the forms, the other memory types and the counts: [measurements.md](docs/measurements.md).

## Open

- Times on a real PC. The memory of a real screen sits behind a bus, and here it is ordinary memory with another type.
- Whether the order of steps when a memory type is changed is right. This virtual machine does not show a mistake there.
- Copying boxes that are high and narrow against wide ones with as many pixels.
- What is seen while a copy is under way: the upper part new, the lower one old.
- Larger screens. All times are for 1280x800.

## To repeat

Needs podman and make, and the submodule: `git submodule update --init`. `make check` runs the tests, `make boot` starts the kernel in QEMU and compares the screen from outside, `tools/boot.sh tcg` does it without KVM. The measuring boots are listed in [measurements.md](docs/measurements.md).

GPL-2.0-or-later.
