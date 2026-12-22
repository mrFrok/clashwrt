#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Rule-list file manager for the LuCI "Rule files" page.
#
# These are the hand-maintained lists a config refers to, e.g.
#   rule-providers:
#     kinopub: { behavior: classical, type: file, format: text, path: ./lst/kinopub.txt }
#
# Everything is confined to one directory and to plain names: the web UI hands
# this script a file name, never a path, and anything containing a slash or a
# leading dot is rejected. Editing rule lists must not turn into a way to
# write arbitrary files as root.
#
# Usage: filectl.sh list|read <name>|save <name>|delete <name>|dir

# shellcheck source=/dev/null
. "${CLASHWRT_FUNCTIONS:-/lib/functions.sh}"
# shellcheck source=api.sh
. "$(dirname "$0")/api.sh"

STAGING="${CLASHWRT_STAGING:-/tmp/clashwrt-staging}"

config_load clashwrt
config_get MIHOMO_DIR config mihomo_dir /etc/mihomo
config_get LIST_SUBDIR config list_subdir lst
config_get API_PORT config api_port 9090

# The list directory is a single directory name under mihomo_dir; a value
# with slashes or dots could step outside it.
case "$LIST_SUBDIR" in ''|*/*|.*|*..*) LIST_SUBDIR=lst ;; esac

BASE="$MIHOMO_DIR/$LIST_SUBDIR"
CONF="$MIHOMO_DIR/config.yaml"

die() { echo "ERROR: $*" >&2; exit 1; }

check_name() {
	local n="$1"
	[ -n "$n" ] || die "no file name given"
	case "$n" in
		*/*|.*|*..*) die "invalid file name: $n" ;;
	esac
	# keep it to things that are unambiguously a plain file name
	case "$n" in
		*[!A-Za-z0-9._-]*) die "invalid file name: $n" ;;
	esac
	return 0
}

do_dir() { echo "$BASE"; }

do_list() {
	[ -d "$BASE" ] || return 0
	# name<TAB>bytes<TAB>lines -- enough for the page to render a table
	local f lines
	for f in "$BASE"/*; do
		[ -f "$f" ] && [ ! -L "$f" ] || continue
		lines="$(grep -c '' "$f" 2>/dev/null)" || true
		[ -n "$lines" ] || lines=0
		printf '%s\t%s\t%s\n' \
			"$(basename "$f")" \
			"$(wc -c < "$f" | tr -d ' ')" \
			"$lines"
	done
}

do_read() {
	check_name "$1"
	[ -f "$BASE/$1" ] && [ ! -L "$BASE/$1" ] || die "no such file: $1"
	cat "$BASE/$1"
}

do_save() {
	check_name "$1"
	[ -f "$STAGING" ] && [ ! -L "$STAGING" ] || die "nothing staged at $STAGING"
	[ ! -L "$BASE/$1" ] || die "refusing to replace a symlink: $BASE/$1"
	mkdir -p "$BASE"
	local tmp="$BASE/.$1.$$"
	cat "$STAGING" > "$tmp" && mv -f "$tmp" "$BASE/$1" || {
		rm -f "$tmp"
		die "could not save $BASE/$1"
	}
	rm -f "$STAGING"
	echo "saved $BASE/$1"
}

do_delete() {
	check_name "$1"
	[ -f "$BASE/$1" ] && [ ! -L "$BASE/$1" ] || die "no such file: $1"
	rm -f "$BASE/$1"
	echo "deleted $1"
}

# Reloading rule providers does not need a full restart: mihomo re-reads
# file-backed providers on demand through its API.
do_reload() {
	# the name goes into a URL path on the local API
	check_name "$1"
	local base secret
	base="$(api_base_url "$CONF" "$API_PORT")"
	secret="$(api_secret "$CONF")"
	if curl -s -f -m 5 -X PUT ${secret:+-H "Authorization: Bearer $secret"} \
		"$base/providers/rules/${1}" >/dev/null 2>&1; then
		echo "asked mihomo to reload provider ${1}"
	else
		echo "could not reach mihomo API; restart it to pick the change up"
	fi
}

case "${1:-}" in
	dir)    do_dir ;;
	list)   do_list ;;
	read)   do_read "${2:-}" ;;
	save)   do_save "${2:-}" ;;
	delete) do_delete "${2:-}" ;;
	reload) do_reload "${2:-}" ;;
	*) echo "usage: $0 list|read <name>|save <name>|delete <name>|reload <provider>|dir" >&2; exit 1 ;;
esac
