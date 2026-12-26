# Mistakes on purpose

A single mistake is put into a copy of the code, the tests run, and the result says whether one of them fails. 2026-12-26.

## Drawing code

| Part of `draw/` | Mistakes | Noticed | No effect |
|---|---|---|---|
| surface: filling, mixing, copying, counters | 28 | 28 | 0 |
| font: reading it, drawing text | 11 | 8 | 3 |
| scene: the pictures and their steps | 23 | 22 | 1 |
| tracker: list and grid | 28 | 28 | 0 |
| frame: the ways onto the screen, counters | 33 | 33 | 0 |
| all | 123 | 119 | 4 |

Not noticed, because nothing changes that could be seen:

| Mistake | Why it has no effect |
|---|---|
| a character of the font that is not complete is accepted | The font is part of the program and complete. A test compares all of it with a second reading of the file |
| overflow for text far to the left, at the lower end of the numbers | The difference turns negative. All characters are looked at instead of none, and each is hidden by a shift of more than 8 bits |
| overflow for text far below, at the upper end of the numbers | The lower edge turns negative, so nothing is visible, which is right for that place |
| opaque boxes mixed instead of filled | Mixing with 255 of 255 gives exactly the colour of the box. It only takes longer |

### Holes in the tests

The first complete run had 97 mistakes. 91 were noticed, four had no effect, two showed a hole:

- The moving box did not turn round at the right edge and left the screen for good. The old tests looked at 12 steps only. Now 2000 steps are followed for each size.
- Two boxes of the list were joined up to one pixel less than the limit. No test had two boxes at exactly that distance. Now there is one at the limit and one just past it.

Two more were seen while the list was written, and closed before the run:

- Marks of earlier frames could stay in the tracker. The picture is right then, only too much is drawn. Now the marks after each frame are compared with those of a new tracker.
- Text could move up without new letters below. Drawing and slow drawing agree on that, so no comparison of pixels notices. Now the letters are compared.

Two pieces of code turned out to do nothing and were taken out: a second guard against overflow in the text, and a limit in the search for the end of a run of tiles.

### To repeat

    DEV_CPUS=6 DEV_MEMORY=4g ./dev tests/mistakes.py

With these values it takes about nine minutes.

An argument restricts it to the mistakes with that text in their name. The list of mistakes and the reasons for those without effect are in the script. It fails if any other mistake is not noticed.

## Kernel

A single mistake is put into a copy of the kernel, the scripts or the drawing code, the copy is built and started in QEMU with KVM, and the exit status of `tools/boot.sh` says whether it was noticed. The memory routines are tested as an ordinary program instead. Each mistake was tried against the code of that time, with the run that should notice it. They were not all repeated at the end.

One more was not tried, because its copy did not build: a block of memory that shares a large page with something else while its memory type changes.

| Part | Mistakes | Noticed | Not noticed |
|---|---|---|---|
| start and boot info | 4 | 3 | 1 |
| free memory | 5 | 4 | 1 |
| segments and exceptions | 8 | 8 | 0 |
| success or error at the end | 2 | 2 | 0 |
| screen and checksum | 9 | 9 | 0 |
| copying and filling memory | 11 | 11 | 0 |
| memory types | 10 | 5 | 5 |
| clock | 2 | 2 | 0 |
| comparing the frames | 8 | 6 | 2 |
| drawing code, noticed in the kernel | 9 | 9 | 0 |
| build and link | 7 | 7 | 0 |
| all | 75 | 66 | 9 |

Not noticed:

| Mistake | Why |
|---|---|
| size of the boot info not checked | The loader always hands over the size that is expected |
| end of free memory not checked | There is more memory than any run takes |
| TLB not flushed after a change of the memory type | No difference in the times. This virtual machine does not show it |
| caches not emptied after the change | The same |
| caches left switched off after the change | The same. KVM on AMD clears the bit again, see [screen-memory.md](screen-memory.md) |
| page not taken out before its type changes | The same |
| `movnti` turned into a plain write | Only the times show it, and no check looks at them |
| only the first line of a frame compared | The frames are right. A weaker comparison shows only together with a second mistake |
| no `sfence` at the end of a frame | The CPU that wrote the pixels reads them back right in any case |

The four about the order of changing a memory type need a real machine.

### Holes in the checks

The first complete run had 37 mistakes, and 20 were noticed. Closed since then:

- No run went through the exceptions. Missing gates, a wrong task state, a forgotten exception stack, a wrong error code and success reported after an error stayed unnoticed. Now the run `page-fault` makes a page fault without a usable stack, and only exactly that report counts.
- Copying and filling memory was hardly used. Now it is tested as an ordinary program, with every overlap up to 23 bytes and with lengths around the one where the way changes.
- A wrong distance between the entries of the memory map gave wrong free memory in silence. Now the kernel stops if an entry is not on whole pages.
- Lines are as long as their pixels on this screen, so mixing up the two changed nothing. Now the run `pictures` also draws into a part of the screen, and nothing around it may change.
- Blocks of memory that overlap changed nothing as long as no two were in use at once. Now three are, and `pictures` compares them. `picture` alone does not notice it.
- A clock wrong by half gave wrong times and nothing else. Now the kernel's time is compared with the time outside, 5 % allowed. 6 % is noticed.
- A run that compared no frame at all ended with success. Now the number of frames is checked.

One check looked at the wrong place: whether the direction flag is clear was asked after a copy that never sets it. The copy that needed the flag is gone since then.

The list of mistakes and the script are not part of the repository.
