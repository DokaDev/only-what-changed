# SPDX-License-Identifier: GPL-2.0-or-later
.PHONY: test boot clean

# The drawing code as an ordinary program, and built for a machine without an operating system.
test:
	./dev tests/check.sh

# In QEMU with the loader of first-light, screen compared from outside. Needs /dev/kvm; tools/boot.sh tcg does not.
boot:
	tools/boot.sh kvm

clean:
	rm -rf build
