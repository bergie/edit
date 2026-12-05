# atlas-bytes.awk — extract the hex byte stream from a vendored font cut
# (lines of two-digit hex pairs separated by spaces) and emit it as ONE
# space-separated line for the generated atlas .tal (no trailing space —
# matches the committed files byte for byte). POSIX awk; replaces the
# python one-liner the atlas rules used.
/^[0-9a-f ]+$/ {
	gsub(/ /, "")
	for (i = 1; i <= length($0); i += 2)
		stream = stream substr($0, i, 2) " "
}
END {
	sub(/ $/, "", stream)
	print stream
}
