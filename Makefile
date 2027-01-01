# SPDX-License-Identifier: GPL-2.0-or-later
.PHONY: check test boot clean

# Everything except the boot.
check: test
	for run in picture pictures memory-types row-lengths page-fault measure-write-back count; do ./dev tools/build.sh $$run || exit 1; done

# The drawing code as an ordinary program, and built for a machine without an operating system. Copying and
# filling memory as an ordinary program.
test:
	./dev tests/check.sh
	./dev sh -c 'mkdir -p build && odin test kernel/memory_routines -o:speed -out:build/memory_routines_test -vet'

# In QEMU with the loader of uefi-elf-loader, screen compared from outside. Then every picture with every way
# and form, each frame compared inside, and a page fault made on purpose. Needs /dev/kvm; tools/boot.sh tcg does not.
boot:
	tools/boot.sh kvm
	tools/boot.sh kvm 256 pictures
	tools/boot.sh kvm 256 page-fault

clean:
	rm -rf build
