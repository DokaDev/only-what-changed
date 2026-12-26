#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Checks of the drawing code. Runs in the container: ./dev tests/check.sh
# Other random cases than the usual ones: ./dev env SEED=<number> tests/check.sh
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
vet="-vet -vet-style -warnings-as-errors"

# As a part of a kernel: no operating system, no allocator, no vector registers. Counting left out and built in.
for count in false true; do
    mkdir "$out/$count"
    odin build tests/freestanding -target:freestanding_amd64_sysv -build-mode:obj -no-entry-point -reloc-mode:static \
        -disable-red-zone -target-features:-sse,-sse2,-mmx,-x87 -o:speed -no-rtti -disable-non-constant-globals \
        -default-to-panic-allocator -no-thread-local $vet -vet-uninitialized -vet-nil-deref \
        -use-separate-modules -define:DRAW_COUNT=$count -out:"$out/$count/k.o"
    objdump -d "$out/$count"/*.o > "$out/code"
    if grep -E '%[xyz]mm|%mm[0-7]|%st' "$out/code"; then
        echo "check: vector or floating point registers in use" >&2
        exit 1
    fi
    # One object for each file of draw/. What they may take from outside: moving memory, comparing strings,
    # and the ends of failed bounds checks that need no context.
    nm -u "$out/$count"/k-draw-*.o | awk 'NF == 2 {print $2}' | grep -v '^draw::' | sort -u > "$out/needs"
    if grep -vE '^(mem(cpy|move|set)|runtime::(copy_slice:.*|string_eq|(bounds_check|slice_expr)_error.*_contextless))$' "$out/needs"; then
        echo "check: draw/ needs more than it should" >&2
        exit 1
    fi
done
if grep -n '^import' draw/*.odin | grep -v '"base:intrinsics"'; then
    echo "check: draw/ imports a package" >&2
    exit 1
fi
echo "check: freestanding build ok"

for count in true false; do
    echo "check: tests, counting: $count"
    odin test tests -o:speed $vet -define:DRAW_COUNT=$count ${SEED:+-define:SEED=$SEED} \
        -define:ODIN_TEST_FANCY=false -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true -out:"$out/tests"
done
