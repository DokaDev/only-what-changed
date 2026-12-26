# SPDX-License-Identifier: GPL-2.0-or-later
"""Boot first-light/build/kernel.img and compare a capture of the screen with the checksum the kernel prints.

Read from standard input in the container of first-light, see boot.sh:
python3 - kvm|tcg MiB picture|pictures|memory-types|row-lengths|page-fault
"""
import re
import sys
import zlib

sys.path.append("tests")
from machine import ESCAPES, ROOT, Failure, Machine

FAULT = r"KERNEL_ERROR exception 14, error code 0x2, rip 0xffffffff8\w+, rsp 0x10, cr2 0x8"


def check_picture(machine):
    _, width, height, checksum = machine.line("SCREEN_READY").split()
    seen_width, seen_height, pixels = machine.capture()
    status = machine.finish()
    if status != 33:
        raise Failure(f"QEMU ended with status {status}, 33 is success")
    said = f"{width}x{height} {int(checksum, 16):#010x}"
    seen = f"{seen_width}x{seen_height} {zlib.crc32(pixels):#010x}"
    if said != seen:
        raise Failure(f"the kernel drew {said}, on the screen is {seen}")
    return f"the screen is what the kernel drew, {seen}"


def check_fault(machine):
    line = machine.line("KERNEL_ERROR", "SCREEN_READY")
    status = machine.process.wait(10)
    if not re.fullmatch(FAULT, line) or status != 35:
        raise Failure(f"this is not the page fault that was made, or not status 35 but {status}: {line}")
    return "the page fault was reported"


accel, memory, run = sys.argv[1], int(sys.argv[2]), sys.argv[3]
out = ROOT / "build" / "check"
try:
    with Machine(ROOT / "build" / "kernel.img", out, accel, memory) as machine:
        machine.deadline += 600  # some runs take longer than a boot
        result = check_fault(machine) if run == "page-fault" else check_picture(machine)
except Failure as failure:
    result = failure
print(ESCAPES.sub("", (out / "serial.log").read_text("ascii", "replace")).replace("\r", ""), end="")
if isinstance(result, Failure):
    sys.exit(f"check_boot.py: {result}")
print(f"check_boot.py: {result}")
