# gapbase.awk — print the GAP-BASE constant from the vars .tal as a
# decimal number (POSIX awk: no hex literals, so the two hex bytes are
# converted through an index lookup). Reads the vars file as its only
# file argument; no getline, no -v assignments.
/@GAP-BASE/ {
	split($0, f, " ")
	print (index("0123456789abcdef", tolower(substr(f[2], 1, 1))) - 1) * 4096 + \
		(index("0123456789abcdef", tolower(substr(f[2], 2, 1))) - 1) * 256 + \
		(index("0123456789abcdef", tolower(substr(f[3], 1, 1))) - 1) * 16 + \
		(index("0123456789abcdef", tolower(substr(f[3], 2, 1))) - 1)
}
