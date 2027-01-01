# Plan

## Parts used

The loader, the machine and the font of [uefi-elf-loader](https://github.com/DokaDev/uefi-elf-loader), as a submodule at a fixed commit.

## Ways to get a frame onto the screen

| | Drawn where | Drawn how much | Copied to the screen |
|---|---|---|---|
| 1 | screen | everything | |
| 2 | screen | what changed | |
| 3 | ordinary memory | everything | everything |
| 4 | ordinary memory | what changed | what changed |
| 5 | ordinary memory | everything | what differs from the last frame, found by comparing |
| 6 | ordinary memory | what changed | of that, what differs from the last frame |

What changed is kept in one of these forms:

| | Kept | Expected weakness |
|---|---|---|
| one box | the smallest box around all changes | two small changes in opposite corners make it the whole screen |
| list | a fixed number of boxes, joined when it is full or when joining saves work | time to join. Boxes that overlap are drawn twice |
| grid | one bit for each tile of the screen | a change of one pixel costs a tile |
| lines | the grid with tiles as wide as the screen and one pixel high | a high and narrow box costs whole lines |

Limits to start from for the list: 20 boxes in one of the systems read, 32 in another. Both turn a full list into one box at once. Here a full list joins the two boxes that cost the least, and both are compared.

## Pictures

| Picture | What changes from frame to frame |
|---|---|
| typing | one character |
| moving box | a box, its old and its new place |
| two corners | something small in two opposite corners |
| many | 1 to some thousand small boxes at random places. Looks for the point where drawing everything is cheaper |
| text up | a screen full of text moves up, by one line and by five between two frames |
| everything | every pixel |

A box that lets the picture behind it through is part of some of them. Drawn a second time over itself it gets darker, so whoever draws only a part has to start from the background there.

Text up is done in four ways: everything drawn again, the picture moved up in ordinary memory, the pixels moved on the screen itself, and by characters, on the screen or in ordinary memory. The last one keeps which character each cell shows and draws only the cells where it is another one. It is what most of the text consoles read do ([existing-systems.md](existing-systems.md)). What it saves depends on the text, so there are two: every cell filled at random, and lines of different length with blanks between words.

Not tried: boxes cut into pieces so that none overlap, one form for drawing and another for copying, changes found by the CPU through written pages.

## Checks

- After every frame the screen has to be the same, pixel by pixel, as one drawn from nothing. This holds for every way and every form, also for long runs of random changes.
- Nothing is written outside of the screen, nor into the unused end of a line. Lines that are longer in memory than their pixels are part of the tests, as are sizes that do not divide into tiles.
- The drawing code runs as an ordinary program for this, and again in the kernel. There the picture is also taken from outside, by QEMU, and compared.
- Mistakes are put in on purpose, one at a time, to see whether the checks notice.

## Measurements

Counted, the same on every machine:

- pixels drawn, pixels written to the screen, pixels that really changed
- pixels moved in ordinary memory
- pixels that show for a moment what is neither in the old nor in the new picture

Timed, in the kernel with KVM:

- each way and each form with each picture
- keeping track alone, without drawing
- copying to the screen by the size and the shape of the box: a wide one and a high one with the same number of pixels
- reading from the screen
- all of it with the memory of the screen cached like ordinary memory, with writes collected (write-combining), and not cached. Whether the virtual machine honours the setting has to be tried first

A virtual machine has no real screen memory. Times for the screen say something about this machine only; the counts carry over.
