// SPDX-License-Identifier: GPL-2.0-or-later
package kernel

COM1 :: 0x3f8

out8 :: asm(port: u16, value: u8) [port = %dx, value = %al, #volatile] {out}
in8 :: asm(port: u16) -> (value: u8) [port = %dx, value = %al, #volatile] {in}

init_serial :: proc() {
	out8(COM1 + 1, 0) // no interrupts
	out8(COM1 + 3, 0x80) // the next two set the speed
	out8(COM1 + 0, 1) // 115200
	out8(COM1 + 1, 0)
	out8(COM1 + 3, 3) // 8 bits, no parity, 1 stop bit
	out8(COM1 + 2, 0xc7) // queues on and empty
	out8(COM1 + 4, 3)
}

Hex :: distinct u64
Part :: union {string, int, Hex}

say :: proc(parts: ..Part) {
	for part in parts {
		switch p in part {
		case string: for i in 0 ..< len(p) {send(p[i])}
		case int:
			if p < 0 {send('-')}
			say_number(u64(abs(p)), 10)
		case Hex:
			say("0x")
			say_number(u64(p), 16)
		}
	}
}

say_number :: proc(n, radix: u64) {
	digits := "0123456789abcdef"
	text: [20]u8
	at, rest := len(text), n
	for {
		at -= 1
		text[at] = digits[rest % radix]
		rest /= radix
		if rest == 0 {break}
	}
	for c in text[at:] {send(c)}
}

send :: proc(c: u8) {
	for in8(COM1 + 5) & 0x20 == 0 {}
	out8(COM1, c)
}

wait_for :: proc(c: u8) {
	for in8(COM1 + 5) & 1 == 0 || in8(COM1) != c {}
}
