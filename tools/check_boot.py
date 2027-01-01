# SPDX-License-Identifier: GPL-2.0-or-later
"""Boot uefi-elf-loader/build/kernel.img and compare a capture of the screen with the checksum the kernel prints.

Read from standard input in the container of uefi-elf-loader, see boot.sh:
python3 - kvm|tcg MiB run
"""
import re
import sys
import time
import zlib

sys.path.append("tests")
from machine import ESCAPES, ROOT, Failure, Machine

FAULT = r"KERNEL_ERROR exception 14, error code 0x2, rip 0xffffffff8\w+, rsp 0x10, cr2 0x8"


def check_clock(machine):
    """From the line with CLOCK_START on: the time the kernel counted against the time that passed here."""
    start = time.monotonic()
    said = int(machine.line("CLOCK_END").split()[1]) / 1e9
    seen = time.monotonic() - start
    if seen < 0.5 or abs(said / seen - 1) > 0.05:
        raise Failure(f"the kernel's clock counted {said:.3f} s, outside it was {seen:.3f} s")
    return f"the kernel's clock counted {said:.3f} s, outside it was {seen:.3f} s; "


def check_picture(machine):
    clock = ""
    line = machine.line("CLOCK_START", "SCREEN_READY")
    if line.startswith("CLOCK_START"):
        clock = check_clock(machine)
        line = machine.line("SCREEN_READY")
    _, width, height, checksum = line.split()
    seen_width, seen_height, pixels = machine.capture()
    status = machine.finish()
    if status != 33:
        raise Failure(f"QEMU ended with status {status}, 33 is success")
    said = f"{width}x{height} {int(checksum, 16):#010x}"
    seen = f"{seen_width}x{seen_height} {zlib.crc32(pixels):#010x}"
    if said != seen:
        raise Failure(f"the kernel drew {said}, on the screen is {seen}")
    return f"{clock}the screen is what the kernel drew, {seen}"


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
