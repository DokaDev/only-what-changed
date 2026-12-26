# SPDX-License-Identifier: GPL-2.0-or-later
.PHONY: test clean

# The drawing code as an ordinary program, and built for a machine without an operating system.
test:
	./dev tests/check.sh

clean:
	rm -rf build
