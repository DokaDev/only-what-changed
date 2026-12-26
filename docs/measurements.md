# Measurements

At commit 55d4b2a on 2026-12-26, in the kernel, with KVM on an AMD CPU, a guest inside a guest, one core. Nothing else was started beside it. Screen 1280x800 with 4 bytes a pixel, no display connected.

- A number is the mean of the medians of two boots. In each boot a median comes from 41 frames with the screen cached like ordinary memory (write-back), 21 with writes collected (write-combining), 5 uncached.
- Half of all medians differ by less than 8, 3 and 2 % between the two boots, in this order. Nine of ten differ by less than 34, 18 and 8 %. Single ones differ by up to 85 %. Numbers that are close to each other are not ranked here.
- A frame is timed from the change of the picture to the last pixel that has left the CPU: keeping track, drawing, comparing and copying.
- The clock of the kernel and the time outside differ by less than 0.05 % in every boot.

The pictures and the ways are described in [plan.md](plan.md). The boxes are 16x16 pixels, and each one changes its old and its new place.

## Memory types

Time for the whole screen, 4096000 bytes, in ms:

| Screen memory | Written, 4 bytes at a time | Written, 8 bytes at a time | `rep stosq` | `movnti` | Read, 8 bytes at a time |
|---|---|---|---|---|---|
| write-back | 0.14 | 0.08 | 0.06 | 0.20 | 0.07 |
| write-combining | 0.24 | 0.20 | 0.22 | 0.20 | 55 |
| write-through | 87 | 43 | 44 | 44 | 0.13 |
| uncached | 86 | 44 | 43 | 43 | 64 |

- Uncached memory takes about 85 ns for each write, whether it has 4 or 8 bytes.
- Reading is as slow with write-combining as with uncached memory. Whoever mixes colours on the screen reads it.
- The type can be chosen in this virtual machine, but only from the table of the outer guest. With another PAT in the inner guest the entries kept the meaning they have in Linux: entry 1 collected writes and entry 3 was uncached, although the inner guest had written the opposite into them. That is what the source says ([screen-memory.md](screen-memory.md), "A guest inside a guest, AMD").

### Short rows

16 rows of 32 bytes, one below the other, as in a small box, in µs:

| Screen memory | Written, 8 bytes at a time | The same, `sfence` after each row | `rep stosq` |
|---|---|---|---|
| write-back | 0.23 | 0.22 | 0.23 |
| write-combining | 0.33 | 1.4 | 1.5 |

- With write-combining, `rep stosq` costs as much as single writes that wait after every row. Each further row adds about 0.09 µs in both cases. This fits the explanation that it waits until the writes before it have left the CPU.
- Up to rows of 1024 bytes the difference stays about the same, so it matters less and less. 16 rows of 5120 bytes take 2.6 µs with single writes and 3.3 with `rep stosq`.
- `rep stosb` and `rep movsb` on uncached memory go byte by byte and take 8 times as long.

The kernel copies and clears rows 8 bytes at a time and uses `rep` only for 2048 bytes and more.

## One frame

The smallest time among the seven forms of keeping track, so by chance rather too small than too large. "Screen" means drawn on the screen itself, "memory" drawn in ordinary memory and copied.

Write-back, in µs:

| Picture | Screen, all | Screen, changed | Memory, all | Memory, changed | Memory, compared | Memory, changed and compared |
|---|---|---|---|---|---|---|
| typing | 1969 | 0.35 | 1822 | 0.54 | 4391 | 1.3 |
| moving box | 1827 | 74 | 2258 | 79 | 4743 | 134 |
| two corners | 1753 | 1.1 | 1942 | 1.5 | 4608 | 4.1 |
| 1 box | 1655 | 1.5 | 1970 | 2.2 | 4661 | 5.7 |
| 10 boxes | 1669 | 22 | 1888 | 27 | 4889 | 71 |
| 100 boxes | 2009 | 593 | 1952 | 894 | 4884 | 2232 |
| 200 boxes | 1801 | 1225 | 2035 | 1513 | 5463 | 3905 |
| 300 boxes | 2005 | 1888 | 2202 | 2246 | 5388 | 5095 |
| 500 boxes | 2229 | 2175 | 2274 | 2324 | 5721 | 5626 |
| 1000 boxes | 2478 | 2327 | 2672 | 2524 | 6319 | 6130 |
| 4000 boxes | 3949 | 4140 | 4773 | 4385 | 8109 | 7242 |
| everything | 1816 | 1671 | 2073 | 2178 | 5093 | 4944 |

Write-combining, in µs:

| Picture | Screen, all | Screen, changed | Memory, all | Memory, changed | Memory, compared | Memory, changed and compared |
|---|---|---|---|---|---|---|
| typing | 15763 | 0.46 | 2140 | 0.72 | 4623 | 2 |
| moving box | 20122 | 3554 | 1957 | 78 | 4565 | 135 |
| two corners | 15875 | 1.2 | 2435 | 1.6 | 4820 | 4.1 |
| 1 box | 17032 | 2.1 | 1946 | 2.2 | 4544 | 6.7 |
| 10 boxes | 16014 | 338 | 1881 | 25 | 4453 | 80 |
| 100 boxes | 19400 | 5586 | 2557 | 882 | 4841 | 1765 |
| 200 boxes | 21258 | 11136 | 2645 | 1377 | 5396 | 3437 |
| 300 boxes | 24001 | 16895 | 2029 | 2045 | 5511 | 4888 |
| 500 boxes | 30598 | 25025 | 2550 | 2291 | 5977 | 6052 |
| 1000 boxes | 46031 | 43400 | 2494 | 2527 | 7751 | 7013 |
| 4000 boxes | 128722 | 128442 | 4387 | 4453 | 8163 | 7846 |
| everything | 15670 | 15673 | 1910 | 1877 | 4776 | 4668 |

Uncached, in ms:

| Picture | Screen, all | Screen, changed | Memory, all | Memory, changed | Memory, compared | Memory, changed and compared |
|---|---|---|---|---|---|---|
| typing | 123 | 0.012 | 45 | 0.0057 | 4.4 | 0.0052 |
| moving box | 124 | 5.3 | 44 | 0.82 | 5.9 | 0.26 |
| two corners | 123 | 0.095 | 46 | 0.023 | 4.9 | 0.024 |
| 1 box | 122 | 0.075 | 46 | 0.026 | 4.7 | 0.032 |
| 10 boxes | 125 | 0.96 | 46 | 0.26 | 5.6 | 0.3 |
| 100 boxes | 124 | 24 | 46 | 8.1 | 7.2 | 4.6 |
| 200 boxes | 130 | 47 | 46 | 15 | 10 | 8.1 |
| 300 boxes | 132 | 65 | 45 | 21 | 12 | 12 |
| 500 boxes | 142 | 95 | 45 | 32 | 18 | 17 |
| 1000 boxes | 160 | 146 | 47 | 41 | 28 | 28 |
| everything | 119 | 119 | 45 | 44 | 48 | 47 |

- Drawing in memory and copying what changed takes at most about three times as long as the fastest way, and in most rows it is much closer or the fastest itself. The ways that draw everything are a thousand times slower in some rows, drawing what changed on the screen itself up to 45 times.
- On uncached memory it is better to compare as well for the moving box and from about 100 boxes on: there a comparison costs less than the writes it saves.
- Drawing on the screen itself is slow with write-combining as soon as something is mixed, because the pixels below have to be read. Where nothing is mixed (typing, two corners), it is as fast as in memory.
- With write-back, drawing on the screen itself is as fast or a little faster. The screen is ordinary memory then, and the copy is saved.
- Drawing everything and comparing it with the last frame takes about twice as long as drawing and copying everything. Only uncached memory turns that round.

### From which share on is it no longer worth it?

| Screen memory | Drawing only what changed is faster | No difference any more | Pixels that really changed there |
|---|---|---|---|
| write-back, write-combining | up to 200 boxes | from 300 on | 9 to 14 % |
| uncached | up to 1000 boxes, the most tried | not reached | 39 % |

What counts is not the share that changed but the share that is written: with 300 boxes at random places even the form that writes the least writes 43 % of the screen, with 1000 boxes 84 %. Drawing what changed never becomes much slower than drawing everything, except in the forms with many boxes (below).

## Forms of keeping track

Drawn in memory, what changed is copied. Write-combining, in µs:

| Picture | one box | list of 20 | list of 20, then one box | list of 64 | grid 16x16 | grid 64x64 | lines | everything |
|---|---|---|---|---|---|---|---|---|
| typing | 0.73 | 0.72 | 0.73 | 0.73 | 1.7 | 6.6 | 65 | 2140 |
| moving box | 80 | 94 | 95 | 78 | 84 | 105 | 439 | 1957 |
| two corners | 1978 | 1.6 | 1.6 | 1.9 | 2.5 | 11 | 112 | 2435 |
| 1 box | 84 | 2.5 | 2.2 | 2.4 | 5.6 | 23 | 145 | 1946 |
| 10 boxes | 1726 | 25 | 27 | 26 | 54 | 237 | 1073 | 1881 |
| 100 boxes | 2282 | 2285 | 2213 | 1155 | 882 | 1743 | 3811 | 2557 |
| 200 boxes | 2209 | 2731 | 2478 | 2039 | 1377 | 2100 | 4313 | 2645 |
| 300 boxes | 2045 | 2644 | 2101 | 2459 | 2048 | 2061 | 4566 | 2029 |
| 500 boxes | 2409 | 3379 | 2361 | 3212 | 3374 | 2291 | 5640 | 2550 |
| 1000 boxes | 2574 | 3517 | 2527 | 4378 | 4848 | 2566 | 8387 | 2494 |
| 4000 boxes | 4803 | 7449 | 5069 | 10193 | 6343 | 4453 | 24082 | 4387 |

Uncached, in ms:

| Picture | one box | list of 20 | list of 20, then one box | list of 64 | grid 16x16 | grid 64x64 | lines | everything |
|---|---|---|---|---|---|---|---|---|
| typing | 0.0061 | 0.0059 | 0.0057 | 0.0057 | 0.012 | 0.18 | 0.92 | 45 |
| moving box | 0.87 | 0.82 | 0.82 | 0.87 | 1 | 2.2 | 6.3 | 44 |
| two corners | 45 | 0.023 | 0.023 | 0.023 | 0.023 | 0.26 | 1.9 | 46 |
| 1 box | 1.3 | 0.027 | 0.026 | 0.026 | 0.087 | 0.53 | 2 | 46 |
| 10 boxes | 49 | 0.27 | 0.26 | 0.28 | 0.92 | 5.1 | 16 | 46 |
| 100 boxes | 46 | 40 | 45 | 17 | 8.1 | 31 | 46 | 46 |
| 200 boxes | 46 | 53 | 55 | 32 | 15 | 41 | 48 | 46 |
| 300 boxes | 46 | 53 | 46 | 43 | 21 | 44 | 47 | 45 |
| 500 boxes | 45 | 57 | 45 | 54 | 32 | 46 | 49 | 45 |
| 1000 boxes | 47 | 62 | 47 | 62 | 41 | 45 | 50 | 47 |

- One box is enough for one thing that changes. With changes in two opposite corners it is the whole screen.
- Up to about ten small boxes, a list is the best form. How long it is does not matter there.
- With 100 and 200 boxes the grid of 16x16 is ahead, on uncached memory up to 1000.
- From 500 boxes on, one box or the coarse grid is as good as drawing everything with write-combining. Lists that are not given up and the fine grid are slower than that: boxes in the list overlap and are drawn twice, and the grid has hundreds of pieces to go through.
- Lines are never the best form. They write whole rows of the screen for one letter.

### Written for nothing

Pixels written to the screen for each frame, in % of the screen, the same on every machine:

| Picture | Really changed | one box | list of 20 | list of 20, then one box | list of 64 | grid 16x16 | grid 64x64 | lines |
|---|---|---|---|---|---|---|---|---|
| typing | 0.0035 | 0.013 | 0.013 | 0.013 | 0.013 | 0.025 | 0.4 | 2 |
| moving box | 0.23 | 1.7 | 1.7 | 1.7 | 1.7 | 2.1 | 3.7 | 13 |
| two corners | 0.05 | 100 | 0.05 | 0.05 | 0.05 | 0.05 | 0.6 | 4 |
| 1 box | 0.05 | 6.6 | 0.05 | 0.05 | 0.05 | 0.19 | 1.1 | 3.9 |
| 10 boxes | 0.5 | 83 | 0.5 | 0.5 | 0.5 | 1.9 | 11 | 33 |
| 100 boxes | 4.8 | 99 | 76 | 97 | 32 | 17 | 68 | 98 |
| 200 boxes | 9.5 | 100 | 100 | 99 | 63 | 31 | 89 | 100 |
| 300 boxes | 14 | 100 | 106 | 100 | 81 | 43 | 97 | 100 |
| 500 boxes | 22 | 100 | 113 | 100 | 99 | 60 | 100 | 100 |
| 1000 boxes | 39 | 100 | 118 | 100 | 117 | 84 | 100 | 100 |
| 4000 boxes | 86 | 100 | 121 | 100 | 128 | 100 | 100 | 100 |

More than 100 % means that places are written twice.

### Keeping track alone

Marking what changed and turning the marks into boxes, without drawing, in µs:

| Picture | one box | list of 20 | list of 20, then one box | list of 64 | grid 16x16 | grid 64x64 | lines |
|---|---|---|---|---|---|---|---|
| typing | 0.050 | 0.045 | 0.050 | 0.045 | 0.61 | 0.16 | 6.9 |
| 10 boxes | 0.42 | 0.86 | 0.89 | 0.83 | 2 | 1.1 | 11 |
| 100 boxes | 4.9 | 19 | 9.6 | 46 | 11 | 5 | 33 |
| 1000 boxes | 36 | 203 | 66 | 557 | 49 | 42 | 221 |
| 4000 boxes | 143 | 778 | 187 | 2206 | 166 | 141 | 765 |

- For a few changes this is nothing against the drawing. With 1000 boxes the long list needs 0.6 ms, about a fifth of what drawing and copying everything takes.
- Joining the two boxes that cost the least means looking at all pairs, so a full list gets expensive with its length. Turning it into one box at once is cheaper with many changes.

### Limits

Two numbers in the drawing code were guesses, and other values were tried with one boot each, the second number only with write-combining:

| Number | Value | Tried | Seen |
|---|---|---|---|
| two boxes are joined if that adds at most so many pixels | 256 | 0 | text by characters takes 1.5 to 2.4 times as long with a list of 64. Nothing else is clear |
| | | 1024 | no clear difference, some ways faster and some slower |
| | | 4096 | 10 boxes in a list take 1.3 to 2.6 times as long, because boxes far from each other are joined |
| when comparing, so many equal pixels do not end a run | 16 | 1 | text that moves up takes 1.5 to 3 times as long, because there are many short runs |
| | | 64 | no clear difference |

Both stay as they are.

## Text that moves up

In ms, the best form where there is one:

| Text | Memory of the screen | Screen, all | Screen, moved | Screen, cells | Memory, all | Memory, moved | Memory, cells | Memory, compared |
|---|---|---|---|---|---|---|---|---|
| random, 1 line | write-back | 1.66 | 0.42 | 1.84 | 2.01 | 0.52 | 2.27 | 5.27 |
| random, 1 line | write-combining | 16.98 | 40.62 | 15.66 | 2.02 | 0.66 | 2.31 | 5.85 |
| random, 1 line | uncached | 119.17 | 129.52 | 119.90 | 46.41 | 44.01 | 44.40 | 37.76 |
| random, 5 lines | write-back | 1.85 | 0.56 | 1.89 | 1.82 | 0.95 | 2.17 | 5.62 |
| random, 5 lines | write-combining | 15.91 | 38.73 | 15.81 | 1.98 | 0.81 | 2.03 | 5.43 |
| random, 5 lines | uncached | 121.76 | 133.35 | 121.21 | 45.23 | 44.01 | 44.87 | 36.72 |
| words, 1 line | write-back | 0.97 | 0.33 | 0.88 | 1.34 | 0.53 | 1.17 | 4.25 |
| words, 1 line | write-combining | 14.85 | 40.47 | 6.37 | 1.16 | 0.57 | 1.03 | 4.86 |
| words, 1 line | uncached | 106.60 | 128.47 | 60.07 | 43.61 | 43.39 | 25.46 | 18.50 |
| words, 5 lines | write-back | 1.07 | 0.42 | 0.83 | 1.15 | 0.61 | 0.96 | 4.28 |
| words, 5 lines | write-combining | 15.05 | 38.53 | 7.97 | 1.18 | 0.66 | 1.00 | 4.65 |
| words, 5 lines | uncached | 108.33 | 130.94 | 60.63 | 43.88 | 42.92 | 25.50 | 17.61 |

- Moving the picture in ordinary memory, drawing only the new lines and copying everything takes a quarter to a little over half of the time of drawing everything. On uncached memory that gains nothing. With write-back, moving on the screen itself is faster still.
- Moving on the screen is by far the slowest way with write-combining, about 40 ms, because it reads the screen.
- On uncached memory only the number of written pixels counts. There comparing writes the least: 63 % of the screen for random text, 27 to 29 % for words.
- Drawing only the cells with another character does not help with random text. With words it writes 56 to 59 % of the screen. That takes about half of the time on the screen itself and on uncached memory. Drawn in ordinary memory for the two faster types, it is no clear gain.

## Seen half drawn

Share of the screen that shows for a moment what is neither in the old nor in the new picture, drawn on the screen itself:

| Picture | Everything drawn again | Only what changed, grid of 16x16 |
|---|---|---|
| typing | 28 % | 0.003 % |
| moving box | 29 % | 1.6 % |
| 100 boxes | 28 % | 4.8 % |
| 1000 boxes | 33 % | 28 % |
| random text, 1 line up | 16 % | 16 % |
| everything | 28 % | 28 % |

- It comes from drawing in layers: the background first, then boxes and letters. A letter is gone for a moment before it is drawn again.
- Drawn in memory it is 0: each pixel is written once, with its last colour. The upper part of the screen can still be new while the lower one is old. That was not measured.

## Tried and left out

Filling a box in the drawing code with 8 bytes at a time in place of 4. Drawn directly on an uncached screen, frames took 17 to 45 % less time. Anywhere else no clear difference was seen. These numbers come from boots beside other programs. The drawing code still writes 4 bytes at a time there.

## To repeat

    tools/boot.sh kvm 256 measure-write-back
    tools/boot.sh kvm 256 measure-write-combining
    tools/boot.sh kvm 256 measure-uncached
    tools/boot.sh kvm 256 count
    tools/boot.sh kvm 256 memory-types
    tools/boot.sh kvm 256 row-lengths

Each boot takes less than three minutes. The numbers are in build/serial.log, one line for each picture, way and form. `DRAW_JOIN=0` or `DRAW_GAP=64` in the environment replaces a limit. 4000 boxes are left out on uncached memory, because the boot would take too long.
