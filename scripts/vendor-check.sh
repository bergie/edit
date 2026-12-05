#!/bin/sh
# vendor-check.sh — vendoring audit over POSIX tools (utility.md §6.3, §6.6):
# sha256 over each vendored copy (and, where the source is a local path, over
# that too) compared against vendor/vendor.json. Entries may carry
# "vendored-sha256" for deliberately patched copies (the recorded "sha256"
# then pins the upstream source), e.g. regex.tal and the drifblim fork's
# include-path adaptation. Replacement for the Node vendor.mjs — no Node.
# A missing vendored copy fails; a missing upstream sibling (not checked
# out, e.g. on CI) skips its upstream half — drift is still flagged when
# the source exists but no longer matches.
set -u

manifest=${1:-vendor/vendor.json}

# first sha256 implementation available (Linux coreutils, macOS shasum)
if command -v sha256sum >/dev/null 2>&1; then
	sha() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
	sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
	echo "vendor-check: no sha256 tool found (need sha256sum or shasum)" >&2
	exit 1
fi

short() { printf '%s' "$1" | cut -c1-12; }
failures=0

# one TSV line per entry: name path source sha256 vendored-sha256
# (vendor.json is flat, one key per line, indented entries — parsed by awk)
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
awk '
	/"name":/            { sub(/.*"name": "/,"");           sub(/".*/,""); name   = $0 }
	/"path":/            { sub(/.*"path": "/,"");           sub(/".*/,""); vpath  = $0 }
	/"source":/          { sub(/.*"source": "/,"");         sub(/".*/,""); source = $0 }
	/"sha256":/          { sub(/.*"sha256": "/,"");         sub(/".*/,""); want   = $0 }
	/"vendored-sha256":/ { sub(/.*"vendored-sha256": "/,""); sub(/".*/,""); vwant  = $0 }
	/^ }/ && name != "" {
		printf "%s\t%s\t%s\t%s\t%s\n", name, vpath, source, want, vwant
		name = vpath = source = want = vwant = ""
	}
	END { if (name != "") printf "%s\t%s\t%s\t%s\t%s\n", name, vpath, source, want, vwant }
' "$manifest" > "$tmp"

while IFS="$(printf '\t')" read -r name vpath source want vwant; do
	[ -n "$name" ] || continue
	if [ -n "$vpath" ] && [ ! -f "$vpath" ]; then
		echo "vendor: $name vendored copy $vpath missing" >&2
		failures=$((failures + 1))
		continue
	fi
	if [ -n "$vpath" ] && [ -f "$vpath" ]; then
		got=$(sha "$vpath")
		target=${vwant:-$want}
		if [ -n "$target" ] && [ "$got" != "$target" ]; then
			echo "vendor: $name vendored copy $vpath hash $(short "$got") != recorded $(short "$target")" >&2
			failures=$((failures + 1))
		else
			echo "vendor: $name vendored copy verified ($(short "$got"))"
		fi
	fi
	case $source in
	..*|/*)
		if [ ! -f "$source" ]; then
			# the upstream sibling repo is not checked out — on CI only the
			# vendored copy is auditable, so a missing upstream skips
			echo "vendor: $name upstream source $source not present — upstream pin skipped"
			continue
		fi
		got=$(sha "$source")
		if [ "$got" != "$want" ]; then
			echo "vendor: $name upstream $source drifted from recorded $(short "$want") (now $(short "$got")) — re-vendor intentionally"
		else
			echo "vendor: $name upstream source verified ($(short "$got"))"
		fi
		;;
	esac
done < "$tmp"

if [ "$failures" -ne 0 ]; then
	echo "vendor: $failures verification failure(s)" >&2
	exit 1
fi
