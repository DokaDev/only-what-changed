# SPDX-License-Identifier: GPL-2.0-or-later
"""Boot first-light/build/kernel.img and compare a capture of the screen with the checksum the kernel prints.

Read from standard input in the container of first-light, see boot.sh: python3 - kvm|tcg MiB
"""
import sys
import zlib

sys.path.append("tests")
from machine import ESCAPES, ROOT, Failure, Machine

accel, memory = sys.argv[1], int(sys.argv[2])
out = ROOT / "build" / "check"
error = None
try:
    with Machine(ROOT / "build" / "kernel.img", out, accel, memory) as machine:
        machine.deadline += 120  # measurements take longer than a boot
        _, width, height, checksum = machine.line("SCREEN_READY").split()
        seen_width, seen_height, pixels = machine.capture()
        status = machine.finish()
    said = f"{width}x{height} {int(checksum, 16):#010x}"
    seen = f"{seen_width}x{seen_height} {zlib.crc32(pixels):#010x}"
    if status != 33:
        error = f"QEMU ended with status {status}, 33 is success"
    elif said != seen:
        error = f"the kernel drew {said}, on the screen is {seen}"
except Failure as failure:
    error = failure

print(ESCAPES.sub("", (out / "serial.log").read_text("ascii", "replace")).replace("\r", ""), end="")
if error:
    sys.exit(f"check_screen.py: {error}")
print(f"check_screen.py: the screen is what the kernel drew, {seen}")
