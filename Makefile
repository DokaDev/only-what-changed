# SPDX-License-Identifier: GPL-2.0-or-later
.PHONY: check test boot clean

# Everything except the boot.
check: test
	./dev tools/build.sh picture
	./dev tools/build.sh memory-types
	./dev tools/build.sh page-fault

# The drawing code as an ordinary program, and built for a machine without an operating system. Copying and
# filling memory as an ordinary program.
test:
	./dev tests/check.sh
	./dev sh -c 'mkdir -p build && odin test kernel/memory_routines -out:build/memory_routines_test -vet'

# In QEMU with the loader of first-light, screen compared from outside, then a page fault made on purpose. Needs /dev/kvm; tools/boot.sh tcg does not.
boot:
	tools/boot.sh kvm
	tools/boot.sh kvm 256 page-fault

clean:
	rm -rf build
