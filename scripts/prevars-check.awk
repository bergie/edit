# prevars-check.awk — guard against the register-page collision, POSIX awk
# (prevars-check.mjs's replacement, no Node).
#
# The code included before rom/vars.tal must end below the |2f00 register
# page, or the register file (RAM 0x2f00..) is initialized from spilled
# opcode bytes and the app breaks in ways the test suites cannot see (tests
# include their own subset and never spill). Rule: for any label parent with
# at least one sub-label below 0x2f00, all of its labels must be below it.
#
# The gap-arena guard: the ROM's last address (0x0100 + size) must stay
# below GAP-BASE, or the file load writes document bytes over the last
# assembled routines. GAP-BASE comes precomputed as a decimal via -v
# gapbase= (scripts/gapbase.awk reads it from the vars file) so the two
# move together.
#
# stdin: `od -An -v -tu1` of the .sym (records are [addr $2][name bytes]\0)
# -v gapbase  GAP-BASE decimal (0 when unknown — skips the arena check)
# -v romsize  ROM file size in bytes
# -v prog     program name for error messages

BEGIN { page = 12032; romend = 256 + romsize }
{
	for (i = 1; i <= NF; i++) {
		b = $i
		if (state == 0) { hi = b; state = 1 }
		else if (state == 1) { addr = hi * 256 + b; state = 2; name = "" }
		else if (state == 2) {
			if (b == 0) {
				if (addr > maxaddr) maxaddr = addr
				slash = index(name, "/")
				if (slash > 1) {
					parent = substr(name, 1, slash - 1)
					if (!(parent in pmin)) { pmin[parent] = addr; pmax[parent] = addr }
					if (addr < pmin[parent]) pmin[parent] = addr
					if (addr > pmax[parent]) pmax[parent] = addr
				}
				state = 0
			} else if (b >= 32 && b < 127) name = name sprintf("%c", b)
		}
	}
}
END {
	if (gapbase > 0 && romend > gapbase) {
		printf("%s: the ROM ends at 0x%x, past the gap arena at 0x%x — the file load would overwrite code; shrink the ROM or raise GAP-BASE (documented deviation)\n", prog, romend, gapbase)
		bad++
	}
	for (p in pmin) {
		if (pmin[p] >= page) continue
		if (pmax[p] >= page) {
			printf("%s: labels under %s/ straddle the |2f00 register page (parent starts at 0x%x)\n", prog, p, pmin[p])
			bad++
		}
	}
	exit (bad ? 1 : 0)
}
