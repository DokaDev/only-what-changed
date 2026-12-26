# only-what-changed

Research notes: putting a picture on the screen without a graphics driver, all of it or only what changed, x86_64.
The kernel writes the pixels itself, into the framebuffer the firmware set up.

2026-12-26: started. All ways draw the right picture, as an ordinary program and in the kernel. The memory types of the screen are measured, the ways not yet.

## Questions

- What does a frame cost when everything is drawn again, and what when only the changed part is? From which share of the screen on is it no longer worth it?
- Draw straight into the memory of the screen, or into ordinary memory and copy? What can be seen half drawn in the first case?
- How to keep track of what changed: one box around it, a list of boxes, a grid of marks, or a comparison with the last picture? What does keeping track cost, and how much is copied for nothing?
- Does the way the CPU caches the memory of the screen change the answers?
- Text that moves up by one line changes nearly every pixel. What is the cheapest way to do that?

Not looked at: windows that cover each other, drawing by the graphics card, waiting for the screen to be refreshed, more than one CPU.

## Known before the start

From the notes of [first-light](https://github.com/DokaDev/first-light):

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

## To repeat

Needs podman and make, and the submodule: `git submodule update --init`. `make check` runs the tests, `make boot` starts the kernel in QEMU and compares the screen from outside, `tools/boot.sh tcg` does it without KVM. `tools/boot.sh kvm 256 memory-types` measures the memory types, `row-lengths` in its place single writes against `rep`.

GPL-2.0-or-later.
