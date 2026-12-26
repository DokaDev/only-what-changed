#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Build the kernel, start it in QEMU with the loader of first-light, print the serial output and
# compare the screen with what the kernel says it drew:
#   tools/boot.sh [kvm|tcg] [MiB] [run] [option for the compiler ...]
#     picture        20 frames, the last one stays on the screen. All runs but page-fault end with it
#     pictures       every picture with every way and form, each frame compared with a full drawing
#     page-fault     a page fault made on purpose
#     memory-types   writing, copying and reading with each memory type
#     row-lengths    the same by the length of a row
#     measure-write-back, measure-write-combining, measure-uncached
#                    time of a frame, for every picture, way and form
#     count          pixels of the same frames: drawn, written, moved, changed
# With -define:DRAW_JOIN=0 or -define:DRAW_GAP=64 as an option other values are tried than those in draw/.
# Runs on the host. Exit status 0 only if the kernel reported success, the screen is right and the
# kernel's clock agrees with the time outside, for page-fault only if the kernel reported exactly that.
# Leaves serial.log and screen.png in build/.
set -eu
accel=${1:-kvm} memory=${2:-256} run=${3:-picture}
case $accel in
    kvm | tcg) ;;
    *) echo "usage: tools/boot.sh [kvm|tcg] [MiB] [run] [option for the compiler ...]" >&2; exit 2 ;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
if [ ! -e "$root/first-light/dev" ]; then
    echo "boot.sh: first-light/ is empty, fetch it with: git submodule update --init" >&2
    exit 2
fi

if [ $# -gt 3 ]; then shift 3; else set --; fi
"$root/dev" tools/build.sh "$run" "$@"
cd "$root/first-light"
mkdir -p build
cp "$root/build/kernel.elf" build/
./dev sh -c 'zig build loader && tools/mkimage.sh build/kernel.img zig-out/bin/BOOTX64.efi build/kernel.elf'
status=0
./dev python3 - "$accel" "$memory" "$run" <"$root/tools/check_boot.py" || status=$?
cp build/check/* "$root/build/"
exit "$status"
