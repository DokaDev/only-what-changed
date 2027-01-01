#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Puts single mistakes into copies of draw/, one in each, and sees whether the tests notice.

Runs in the container: DEV_CPUS=6 DEV_MEMORY=4g ./dev tests/mistakes.py [part of a name]
As many at the same time as the container has processors, each needs about 500 MB.
A line of the result: number, file, mistake, then the tests that failed or "NOT NOTICED".
Mistakes that change nothing anybody could see are in WITHOUT_EFFECT, with the reason.
Fails if another one is not noticed.
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import tempfile

# (file, name, text as it is, text with the mistake). The text has to be there exactly once.
MISTAKES = [
    ("surface", "line length mixed up with width", "s.pixels[y * s.pitch:]", "s.pixels[y * s.size.x:]"),
    ("surface", "lines shorter than the width accepted", " || pitch < size.x", ""),
    ("surface", "too little memory accepted", " || pitch > len(pixels) / size.y", ""),
    ("surface", "colour that is not 8 bits wide accepted", "s.shift[i] != 0xff", "s.shift[i] == 0"),
    ("surface", "empty looks at one direction only", "b.from.x >= b.to.x || b.from.y >= b.to.y", "b.from.x >= b.to.x"),
    ("surface", "cutting: one pixel too far to the right", "min(a.to.x, b.to.x),", "min(a.to.x, b.to.x) + 1,"),
    ("surface", "cutting: one pixel too few at the left", "max(a.from.x, b.from.x),", "max(a.from.x, b.from.x) + 1,"),
    ("surface", "cutting: upper edge of one box only", "max(a.from.y, b.from.y)}", "a.from.y}"),
    ("surface", "fill not cut to the surface", "s: ^Surface, clip, box: Box, c: Colour) {\n\tb := common(common(clip, whole(s)), box)", "s: ^Surface, clip, box: Box, c: Colour) {\n\tb := common(clip, box)"),
    ("surface", "fill ignores the clip box", "s: ^Surface, clip, box: Box, c: Colour) {\n\tb := common(common(clip, whole(s)), box)", "s: ^Surface, clip, box: Box, c: Colour) {\n\tb := common(whole(s), box)"),
    ("surface", "fill leaves out the last pixel of a line", "for &p in line(s, y, b.from.x, b.to.x) {p = value}", "for &p in line(s, y, b.from.x, b.to.x - 1) {p = value}"),
    ("surface", "blend ignores the clip box", "c: Colour, amount: u8) {\n\tb := common(common(clip, whole(s)), box)", "c: Colour, amount: u8) {\n\tb := common(whole(s), box)"),
    ("surface", "blend drawn twice", "{p = pack(s, mix(unpack(s, p), c, amount))}", "{p = pack(s, mix(mix(unpack(s, p), c, amount), c, amount))}"),
    ("surface", "blend leaves out the first pixel of a line", "for &p in line(s, y, b.from.x, b.to.x) {p = pack", "for &p in line(s, y, b.from.x + 1, b.to.x) {p = pack"),
    ("surface", "red and green swapped", "u32(c.r) << s.shift.r | u32(c.g) << s.shift.g", "u32(c.g) << s.shift.r | u32(c.r) << s.shift.g"),
    ("surface", "blue read from the place of red", "u8(v >> s.shift.b)", "u8(v >> s.shift.r)"),
    ("surface", "mixing rounds down", "* (255 - a) + 127)", "* (255 - a))"),
    ("surface", "mixing rounds one off", "* (255 - a) + 127)", "* (255 - a) + 128)"),
    ("surface", "mixing divides by 256", "+ 127) / 255)", "+ 127) / 256)"),
    ("surface", "last pixel of a line not copied", "copy(line(to, y, b.from.x, b.to.x),", "copy(line(to, y, b.from.x, b.to.x - 1),"),
    ("surface", "last line not copied", "copy(line(to, y, b.from.x, b.to.x), line(from, y, b.from.x, b.to.x))", "if y < b.to.y - 1 {copy(line(to, y, b.from.x, b.to.x), line(from, y, b.from.x, b.to.x))}"),
    ("surface", "moving up by one line too few", "line(s, y - lines, 0,", "line(s, y - lines + 1, 0,"),
    ("surface", "moving up leaves out the last column", "0, s.size.x), line(s, y, 0, s.size.x))", "0, s.size.x - 1), line(s, y, 0, s.size.x))"),
    ("surface", "counter: starts again with each line", "s.drawn += n", "s.drawn = n"),
    ("surface", "counter: copied lines counted, not pixels", "to.copied += b.to.x - b.from.x", "to.copied += 1"),
    ("surface", "counter: a pixel counted at each wrong colour", " && !seen[i]", ""),
    ("surface", "counter: compared with the new frame only", "v != old[i] && ", ""),
    ("surface", "counter: moved pixels not looked at", "\t\t\tlook(s, y - lines, 0, s.size.x)\n", ""),

    ("font", "characters upside down", "font[code][row] =", "font[code][15 - row] ="),
    ("font", "digits above 9 one too high", "'A' - 10", "'A' - 11"),
    ("font", "a character that is not complete is accepted", "row == CELL.y && ", ""),
    ("font", "first visible character left out", "at.x), 0) / CELL.x", "at.x), 0) / CELL.x + 1"),
    ("font", "character cut by the right edge left out", "if x >= b.to.x {break}", "if x + CELL.x > b.to.x {break}"),
    ("font", "strokes left of the clip box counted", "u8(0xff >> uint(from - x))", "u8(0xff)"),
    ("font", "strokes right of the clip box counted", "u8(0xff << uint(x + CELL.x - to))", "u8(0xff)"),
    ("font", "cut character starts with its first column", "uint(from - x + column)", "uint(column)"),
    ("font", "cut character starts with its first line", "glyph[y - at.y]", "glyph[y - b.from.y]"),
    ("font", "overflow at the lower end of the numbers", "intrinsics.saturating_sub(b.from.x, at.x)", "b.from.x - at.x"),
    ("font", "overflow at the upper end of the numbers", "intrinsics.saturating_add(at.y, CELL.y)", "at.y + CELL.y"),

    ("scene", "rows of letters rounded down", "(size.y + CELL.y - 1) / CELL.y", "max(size.y / CELL.y, 1)"),
    ("scene", "seed without effect", "s.random = picture, size, font, seed", "s.random = picture, size, font, 1"),
    ("scene", "too many boxes accepted", " || count > MAX_COUNT", ""),
    ("scene", "typing: the next place named, not the changed one", "changed(s, &n, cell(s, s.cursor))", "changed(s, &n, cell(s, s.cursor + 1))"),
    ("scene", "moving box: old place not named", "\t\tl := &s.layers[1]\n\t\tchanged(s, &n, l.box)\n", "\t\tl := &s.layers[1]\n"),
    ("scene", "moving box: new place not named", "l.box.to + s.speed}\n\t\tchanged(s, &n, l.box)\n", "l.box.to + s.speed}\n"),
    ("scene", "moving box: does not turn round at the right", "{v = -abs(v)}", "{v = v}"),
    ("scene", "two corners: second corner not named", "l.colour = another_colour(s, l.colour)\n\t\t\tchanged(s, &n, l.box)", "l.colour = another_colour(s, l.colour)\n\t\t\tif n == 0 {changed(s, &n, l.box)}"),
    ("scene", "many: old places not named", "for &l in s.layers[1:s.count] {\n\t\t\tchanged(s, &n, l.box)\n", "for &l in s.layers[1:s.count] {\n"),
    ("scene", "text up: no new letters", "\t\tfor row in stay ..< s.rows {new_line(s, row)}\n", ""),
    ("scene", "text up: one new line too few", "for row in stay ..< s.rows {new_line(s, row)}", "for row in stay + 1 ..< s.rows {new_line(s, row)}"),
    ("scene", "text up: always one line named", "c.up = s.lines * CELL.y", "c.up = CELL.y"),
    ("scene", "text up: no lines accepted", "lines < 1 || ", ""),
    ("scene", "words: no empty lines", "0 if below(s, 8) == 0 else 1 + below(s, s.columns)", "1 + below(s, s.columns)"),
    ("scene", "words: every line as long as the screen is wide", "0 if below(s, 8) == 0 else 1 + below(s, s.columns)", "0 if below(s, 8) == 0 else s.columns"),
    ("scene", "place of a letter: row and column mixed up", "Point{letter % s.columns, letter / s.columns} * CELL", "Point{letter / s.columns, letter % s.columns} * CELL"),
    ("scene", "everything: letters keep their colour", "\t\ts.ink = another_colour(s, s.ink)\n", ""),
    ("scene", "new colours may be the old ones", "return old + {u8(64 + below(s, 128)), u8(64 + below(s, 128)), u8(64 + below(s, 128))}", "return old + {u8(below(s, 2)), u8(below(s, 2)), u8(below(s, 2))}"),
    ("scene", "last row of letters not drawn", "..= (b.to.y - 1) / CELL.y", "..< (b.to.y - 1) / CELL.y"),
    ("scene", "background not drawn under a part", "\tfill(to, b, b, s.background)\n", ""),
    ("scene", "background drawn outside of the clip box", "fill(to, b, b, s.background)", "fill(to, {0, s.size}, {0, s.size}, s.background)"),
    ("scene", "layers from front to back", "for l in s.layers[:s.count] {", "#reverse for l in s.layers[:s.count] {"),
    ("scene", "opaque layers mixed instead of filled", "if l.amount == 255 {", "if false {"),

    ("tracker", "list: limit of 0 accepted", "limit < 1 || ", ""),
    ("tracker", "list: one box too many", "l.count < l.limit", "l.count <= l.limit"),
    ("tracker", "list: joined with the last box, not with the best", "if more < fewest {", "if true {"),
    ("tracker", "list: joined box not looked at again", "l.boxes[best] = l.boxes[l.count]\n", "l.boxes[best] = l.boxes[l.count]\n\t\tbreak\n"),
    ("tracker", "list: not cut to the screen", "b := common(box, {0, l.size})", "b := box"),
    ("tracker", "list: never joined because it is cheap", "(fewest > JOIN && l.count < l.limit)", "l.count < l.limit"),
    ("tracker", "list: limit for joining one off", "(fewest > JOIN && ", "(fewest >= JOIN && "),
    ("tracker", "list: a box forgotten when joining", "\t\tl.boxes[best] = l.boxes[l.count]\n", ""),
    ("tracker", "list: rule for a full list ignored", " && l.full == .One_Box", " && false"),
    ("tracker", "list: rule for a full list always one box", " && l.full == .One_Box", ""),
    ("tracker", "list: the one box without the first in the list", "for other in l.boxes[:l.count] {b =", "for other in l.boxes[1:l.count] {b ="),
    ("tracker", "list: old boxes stay beside the one box", "\t\t\tl.count = 0\n", ""),
    ("tracker", "box around two: lower edge of one only", "max(a.to.y, b.to.y)}", "a.to.y}"),
    ("tracker", "list: one box too many comes out", "at^ >= f.count", "at^ > f.count"),
    ("tracker", "list: not emptied", "case List: f.count = 0", "case List:"),
    ("tracker", "grid: not emptied", "case Grid: for &w in f.marks {w = 0}", "case Grid:"),
    ("tracker", "grid: memory needed rounded down", "return (tiles.x + 63) / 64 * tiles.y", "return max(tiles.x / 64, 1) * tiles.y"),
    ("tracker", "grid: too little memory accepted", " || len(memory) < grid_words(size, tile)", ""),
    ("tracker", "grid: last row of tiles forgotten", "in from.y ..= last.y", "in from.y ..< last.y"),
    ("tracker", "grid: tiles taken as high as wide when marking", "b.from / g.tile, (b.to - 1) / g.tile", "b.from / g.tile.x, (b.to - 1) / g.tile.x"),
    ("tracker", "grid: tiles without height accepted", " || tile.y < 1", ""),
    ("tracker", "grid: one tile too many", "(b.to - 1) / g.tile", "b.to / g.tile"),
    ("tracker", "grid: last tile of a row forgotten", "uint(63 - last.x % 64)", "uint(64 - last.x % 64)"),
    ("tracker", "grid: first tile of a row forgotten", "max(u64) << uint(from.x % 64)", "max(u64) << uint(from.x % 64 + 1)"),
    ("tracker", "grid: last word of a row forgotten", "in from.x / 64 ..= last.x / 64", "in from.x / 64 ..= max(from.x / 64, last.x / 64 - 1)"),
    ("tracker", "grid: boxes not cut to the screen", "return common({Point{from, y} * g.tile, Point{to, y + 1} * g.tile}, {0, g.size}), true", "return {Point{from, y} * g.tile, Point{to, y + 1} * g.tile}, true"),
    ("tracker", "grid: goes on one tile too far", "at^ = y * g.tiles.x + to\n", "at^ = y * g.tiles.x + to + 1\n"),
    ("tracker", "grid: runs end with a word", "bits != 0 {return at", "bits != 0 || flip != 0 {return at"),

    ("frame", "memory for the last frame not checked", " || len(shown) < pixels", ""),
    ("frame", "memory for the cells not checked", " || len(cells) < letters.x * letters.y", ""),
    ("frame", "first frame not kept for comparing", "\tcopy_box(&o.shown, &o.back, all)\n", ""),
    ("frame", "first frame: letters of the cells not kept", "\tcopy(o.cells, s.letters[:s.columns * s.rows])\n", ""),
    ("frame", "drawn in memory and not on the screen", "to := &o.screen if way in ON_SCREEN else &o.back", "to := &o.back"),
    ("frame", "old picture not moved", "\t\tif moves {move_up(to, c.up)}\n", ""),
    ("frame", "changes drawn but not copied", "\t\tat = 0\n", ""),
    ("frame", "only the first box copied", "for b in next(t, &at) {copy_to_screen(way, o, b)}", "if b, ok := next(t, &at); ok {copy_to_screen(way, o, b)}"),
    ("frame", "moved: only what was drawn is copied", "if way in DRAW_ALL || moves {", "if way in DRAW_ALL {"),
    ("frame", "marks of the last frame stay", "\tunmark_all(t)\n", ""),
    ("frame", "moved: new lines at the lower edge not drawn", "\t\tmark(t, {{0, s.size.y - c.up}, s.size})\n", ""),
    ("frame", "moved: new lines one pixel too low", "{{0, s.size.y - c.up}, s.size}", "{{0, s.size.y - c.up + 1}, s.size}"),
    ("frame", "moved: layers not drawn again", "\t\tfor l in s.layers[:s.count] {mark(t, with_copy(l.box, c.up))}\n", ""),
    ("frame", "moved: copy of a layer stays", "mark(t, with_copy(l.box, c.up))", "mark(t, l.box)"),
    ("frame", "moved: copy of a changed box stays", "mark(t, with_copy(b, c.up))", "mark(t, b)"),
    ("frame", "moved: overflow at the lower end of the numbers", "intrinsics.saturating_sub(b.from.y, up)", "b.from.y - up"),
    ("frame", "cells: other changes forgotten", "\tfor b in c.boxes {mark(t, b)}\n\tif way in BY_CELLS {", "\tif way not_in BY_CELLS {for b in c.boxes {mark(t, b)}}\n\tif way in BY_CELLS {"),
    ("frame", "cells: new letter not kept", "\t\t\tshows = s.letters[i]\n", ""),
    ("frame", "cells: every cell drawn", "\t\t\tif shows == s.letters[i] {continue}\n", ""),
    ("frame", "text that moved up not drawn again", "\t\tmark(t, {0, s.size})\n", ""),
    ("frame", "compared: last frame not brought up to date", "\t\t\tcopy_box(&o.shown, &o.back, {{from, y}, {to, y + 1}})\n", ""),
    ("frame", "compared: everything in a box copied", "way not_in COMPARE", "way != .Memory_Compared"),
    ("frame", "compared: last line of a box forgotten", "for y in box.from.y ..< box.to.y {\n\t\tnew, old", "for y in box.from.y ..< box.to.y - 1 {\n\t\tnew, old"),
    ("frame", "compared: last different pixel not copied", "{to = x + 1}", "{to = x}"),
    ("frame", "compared: longer gaps copied", "x - to < GAP", "x - to <= GAP"),
    ("frame", "compared: one pixel skipped after a stretch", "x = first_difference(new, old, x)", "x = first_difference(new, old, x + 1)"),
    ("frame", "compared: second pixel of two not looked at", "two(a, at) == two(b, at)", "a[at] == b[at]"),
    ("frame", "compared: last pixel of an odd line not looked at", "at < len(a) && a[at] == b[at]", "at < len(a) && (a[at] == b[at] || at == len(a) - 1)"),
    ("frame", "counter: marks of the last frame stay", "\t\tfor &v in o.watch.seen {v = false}\n", ""),
    ("frame", "counter: drawing to compare with is counted", "for surface in ([3]^Surface{&o.screen, &o.back, &o.shown})", "for surface in ([2]^Surface{&o.screen, &o.shown})"),
    ("frame", "counter: old frame not brought up to date", "\tcopy_box(&o.shown, &o.back, whole(&o.back))\n", ""),
    ("frame", "counter: changed pixels counted after copying", "\twhen COUNT {o.changed = different(&o.back, &o.screen)}\n", "\twhen COUNT {defer o.changed = different(&o.back, &o.screen)}\n"),
    ("frame", "counter: changed pixels of the first line only", "for y in 0 ..< a.size.y {", "for y in 0 ..< 1 {"),
]

WITHOUT_EFFECT = {
    "a character that is not complete is accepted":
        "the font is part of the program and complete, font_is_complete compares all of it",
    "overflow at the lower end of the numbers":
        "the difference turns negative, so all characters are looked at, and the shift by more than 8 hides each of them",
    "overflow at the upper end of the numbers":
        "the lower edge turns negative, so nothing is visible, which is right for that place",
    "opaque layers mixed instead of filled":
        "mixing with 255 gives exactly the colour of the layer, it only takes longer",
}


def workers():
    """As many as the container may use processors: its limit is a share of time, not a number of processors."""
    allowed = len(os.sched_getaffinity(0))
    with open("/sys/fs/cgroup/cpu.max") as f:
        quota, period = f.read().split()
    return allowed if quota == "max" else max(1, min(allowed, int(quota) // int(period)))


def copy(source, folder):
    for part in "tests", "draw", "uefi-elf-loader/assets/font":
        shutil.copytree(os.path.join(source, part), os.path.join(folder, part))


def test(source, file="", right="", wrong=""):
    """The tests with one mistake in a copy of its own. Names of those that failed, empty if all is well."""
    with tempfile.TemporaryDirectory() as folder:
        copy(source, folder)
        if file:
            path = os.path.join(folder, "draw", file + ".odin")
            with open(path) as f:
                text = f.read()
            with open(path, "w") as f:
                f.write(text.replace(right, wrong))
        command = ["odin", "test", "tests", "-o:speed", "-thread-count:1", "-define:DRAW_COUNT=true",
                   "-define:ODIN_TEST_FANCY=false", "-define:ODIN_TEST_THREADS=1", "-out:" + os.path.join(folder, "run")]
        try:
            done = subprocess.run(command, cwd=folder, capture_output=True, text=True, timeout=300)
        except subprocess.TimeoutExpired:
            return "does not end"
    said = done.stdout + done.stderr
    if done.returncode == 0:
        return ""
    if "Finished" not in said:
        raise RuntimeError("does not build: " + said[:1000])
    names = re.search(r"ODIN_TEST_NAMES=(\S+)", said.split("To run only the failed test", 1)[-1])
    return names.group(1).replace("tests.", "").strip(",").replace(",", ", ") if names else "stopped"


def main():
    wanted = sys.argv[1] if len(sys.argv) > 1 else ""
    chosen = [(n, m) for n, m in enumerate(MISTAKES, 1) if wanted in m[0] + ": " + m[1]]
    unnoticed = 0
    # The repository may change while this runs, so all copies are made from a first one.
    with tempfile.TemporaryDirectory() as source, concurrent.futures.ThreadPoolExecutor(workers()) as pool:
        copy(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), source)
        for number, (file, name, right, _) in chosen:
            with open(os.path.join(source, "draw", file + ".odin")) as f:
                found = f.read().count(right)
            if found != 1:
                sys.exit(f"{number} {file}: {name}: the text is there {found} times")
        failed = test(source)
        if failed:
            sys.exit("without a mistake: " + failed)
        results = pool.map(lambda c: test(source, c[1][0], c[1][2], c[1][3]), chosen)
        for (number, (file, name, _, _)), noticed in zip(chosen, results):
            if not noticed and name in WITHOUT_EFFECT:
                noticed = "without effect: " + WITHOUT_EFFECT[name]
            unnoticed += not noticed
            print(f"{number:3} {file}: {name}: {noticed or 'NOT NOTICED'}", flush=True)
    print(f"not noticed: {unnoticed}")
    sys.exit(unnoticed > 0)


main()
