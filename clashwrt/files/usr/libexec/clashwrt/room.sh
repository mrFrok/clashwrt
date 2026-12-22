#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# RAM/tmpfs room arithmetic shared by updctl.sh, uictl.sh and provctl.sh:
# routers under 256 MB never get files moved to RAM, free RAM must stay at
# least max(32 MB, 15 % of RAM), and the tmpfs keeps a quarter of itself
# free. Sourced.
#
#   ram_no_room <needed KB> <tmpfs dir>
#       prints why there is no room and returns 0, or prints nothing and
#       returns 1 when there is room.

MIN_RAM_KB=196608
MEMINFO="${CLASHWRT_MEMINFO:-/proc/meminfo}"

meminfo_kb() {
	awk -v k="$1:" '$1 == k { print $2; f = 1 } END { if (!f) print 0 }' "$MEMINFO" 2>/dev/null
}

# Available kilobytes on the filesystem holding $1. The device column wraps
# onto its own line when long, so Available is found next to the "%" field.
avail_kb() {
	df -k "$1" 2>/dev/null |
		awk 'END { for (i = 1; i <= NF; i++) if ($i ~ /%$/) { print $(i-1); exit } }'
}

# Total kilobytes of the filesystem holding $1, from the same row as avail_kb.
df_size_kb() {
	df -k "$1" 2>/dev/null |
		awk 'END { for (i = 1; i <= NF; i++) if ($i ~ /%$/) { print $(i-3); exit } }'
}

mount_of() {
	df -k "$1" 2>/dev/null | awk 'END { print $NF }'
}

# File size in kilobytes (not directories: provider and dashboard dirs need
# du and are measured in their own scripts).
size_kb() {
	local n
	[ -f "$1" ] || { echo 0; return; }
	n="$(wc -c < "$1")" || n=0
	echo $(( ${n:-0} / 1024 ))
}

ram_no_room() {
	local need=$(( $1 + 1024 )) dir="$2" total avail floor tfree tsize
	total="$(meminfo_kb MemTotal)"
	avail="$(meminfo_kb MemAvailable)"
	[ "$total" -ge "$MIN_RAM_KB" ] || { echo "the router has under 256 MB of RAM"; return 0; }
	floor=$((total * 15 / 100)); [ "$floor" -ge 32768 ] || floor=32768
	[ $((avail - need)) -ge "$floor" ] || { echo "too little free RAM (${avail}K free, ${need}K needed)"; return 0; }
	mkdir -p "$dir" 2>/dev/null
	tfree="$(avail_kb "$dir")"
	tsize="$(df_size_kb "$dir")"
	case "$tfree$tsize" in ''|*[!0-9]*) echo "cannot measure $dir"; return 0 ;; esac
	[ $((tfree - need)) -ge $((tsize / 4)) ] || { echo "$(mount_of "$dir") is nearly full"; return 0; }
	return 1
}
