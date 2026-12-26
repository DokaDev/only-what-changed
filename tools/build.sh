#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Build build/kernel.elf: tools/build.sh [run], see tools/boot.sh
# DRAW_JOIN and DRAW_GAP in the environment replace the values in draw/.
# Runs inside the toolchain container.
set -eu
cd "$(dirname "$0")/.."
run=${1:-picture}
count=false
[ "$run" != count ] || count=true # takes time, so no other run has it
objects=build/kernel
rm -rf "$objects" build/kernel.elf
mkdir -p "$objects"

# One object for each file, so that --gc-sections can drop most parts of the runtime that use
# floating point. They would need functions nobody has. For the rest see kernel/link.ld.
odin build kernel -target:freestanding_amd64_sysv -build-mode:obj -no-entry-point -reloc-mode:static \
    -o:speed -use-separate-modules -disable-red-zone -target-features:-sse,-sse2,-mmx,-x87 \
    -no-rtti -no-thread-local -disable-non-constant-globals -default-to-panic-allocator \
    -vet -vet-cast -vet-uninitialized -vet-nil-deref -warnings-as-errors \
    -define:RUN="$run" -define:DRAW_COUNT="$count" \
    ${DRAW_JOIN:+"-define:DRAW_JOIN=$DRAW_JOIN"} ${DRAW_GAP:+"-define:DRAW_GAP=$DRAW_GAP"} \
    -out:"$objects/kernel.o"
ld -static -nostdlib --gc-sections --fatal-warnings -z noexecstack -z max-page-size=4096 \
    -T kernel/link.ld -o build/kernel.elf "$objects"/*.o

# The loader promises neither SSE nor x87, and an exception would destroy a red zone.
# Do not trust the options above, look at the instructions.
objdump -d --no-show-raw-insn -M intel build/kernel.elf | awk -F '\t' '
    / <.*>:$/ { procedure = $0 }
    NF > 1 {
        sub(/[#<].*/, "", $2)
        if ($2 ~ /^(f|emms|ldmxcsr|stmxcsr)|mm[0-9]|\[rsp-/) {
            print "build.sh: SSE, x87 or red zone: " procedure " " $2
            bad = 1
        }
    }
    END { exit bad }' >&2
