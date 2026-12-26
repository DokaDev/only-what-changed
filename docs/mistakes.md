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

An argument restricts it to the mistakes with that text in their name. The list of mistakes and the reasons for those without effect are in the script. It fails if any other mistake is not noticed.
