#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The core's controller endpoint and secret, read from config.yaml -- the file
# mihomo/meow actually load. UCI api_port is only the fallback when the file
# has no usable external-controller. Quoted YAML scalars and trailing comments
# are handled; the secret is never echoed by these helpers unless asked for.
#
#   api_secret <config.yaml>             -> the top-level secret, or nothing
#   api_host_port <config.yaml> <port>   -> "host port" reachable locally
#   api_base_url <config.yaml> <port>    -> http://host:port
#
# The port argument is the fallback when the file does not name one.

api_yaml_scalar() {
	[ -f "$1" ] || return 0
	awk -v key="$2" '
	function parse(s,   i, c, q, out) {
		sub(/^[ \t\r]+/, "", s)
		if (s == "") return ""
		q = substr(s, 1, 1)
		if (q == "\"" || q == "\047") {
			out = ""
			for (i = 2; i <= length(s); i++) {
				c = substr(s, i, 1)
				if (q == "\"" && c == "\\" && i < length(s)) { i++; out = out substr(s, i, 1); continue }
				if (c == q) {
					if (q == "\047" && substr(s, i + 1, 1) == "\047") { out = out "\047"; i++; continue }
					return out
				}
				out = out c
			}
			return ""
		}
		out = ""
		for (i = 1; i <= length(s); i++) {
			c = substr(s, i, 1)
			if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t]/)) break
			out = out c
		}
		sub(/[ \t\r]+$/, "", out)
		return out
	}
	/^[A-Za-z0-9_-]+:/ {
		k = $0
		sub(/:.*/, "", k)
		if (k == key) { sub(/^[^:]*:/, "", $0); print parse($0); exit }
	}
	' "$1"
}

# API helpers also need the URL encoder for group names; the router's busybox
# may have no od, so it uses only printf.
urlenc() {
	local LC_ALL=C s="$1" rest c v
	while [ -n "$s" ]; do
		rest="${s#?}"
		c="${s%"$rest"}"
		s="$rest"
		case "$c" in
			[!\ -~])
				v="$(printf '%02x' "'$c")"
				printf '%%%s' "${v#"${v%??}"}"
				;;
			*) printf '%%%02x' "'$c" ;;
		esac
	done
}

api_secret() {
	api_yaml_scalar "$1" secret
}

api_host_port() {
	local file="$1" fallback="$2" ctl host port
	case "$fallback" in ''|*[!0-9]*) fallback=9090 ;; esac
	{ [ "$fallback" -ge 1 ] && [ "$fallback" -le 65535 ]; } || fallback=9090
	ctl="$(api_yaml_scalar "$file" external-controller)"
	host=""
	port="$fallback"
	case "$ctl" in
		'') ;;
		\[*\]:*)
			host="${ctl%%]:*}]"
			port="${ctl##*:}"
			;;
		\[*\]) host="$ctl" ;;
		*:*)
			host="${ctl%:*}"
			port="${ctl##*:}"
			;;
		*) port="$ctl" ;;
	esac
	case "$port" in ''|*[!0-9]*) port="$fallback" ;; esac
	{ [ "$port" -ge 1 ] && [ "$port" -le 65535 ]; } || port="$fallback"
	case "$host" in
		''|'0.0.0.0'|'::'|'[::]'|'*') host=127.0.0.1 ;;
	esac
	case "$host" in
		\[*\]) ;;
		*:*) host="[$host]" ;;
	esac
	echo "$host $port"
}

api_base_url() {
	local hp
	hp="$(api_host_port "$1" "$2")"
	echo "http://${hp% *}:${hp##* }"
}
