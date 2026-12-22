#!/bin/sh
# api.sh: controller endpoint and secret parsing from config.yaml.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
L="$T/../clashwrt/files/usr/libexec/clashwrt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# shellcheck source=/dev/null
. "$L/api.sh"

C="$TMP/config.yaml"

printf "external-controller: 0.0.0.0:9090\nsecret: abc\n" > "$C"
eq "wildcard controller is reached on loopback" "127.0.0.1 9090" "$(api_host_port "$C" 1234)"
eq "base URL" "http://127.0.0.1:9090" "$(api_base_url "$C" 1234)"
eq "secret" "abc" "$(api_secret "$C")"

printf "external-controller: 192.168.1.1:9999 # remote\nexternal-controller: ignored\n" > "$C"
eq "explicit host and port, first scalar wins" "192.168.1.1 9999" "$(api_host_port "$C" 1234)"
eq "comment after the scalar" "192.168.1.1 9999" "$(api_host_port "$C" 1234)"

printf "external-controller: '127.0.0.1:8888' # quoted\n" > "$C"
eq "quoted controller" "127.0.0.1 8888" "$(api_host_port "$C" 1234)"
printf 'external-controller: "[::]:7777"\n' > "$C"
eq "quoted IPv6 wildcard" "127.0.0.1 7777" "$(api_host_port "$C" 1234)"
printf "external-controller: '[::1]:7778'\n" > "$C"
eq "bracketed IPv6 loopback" "[::1] 7778" "$(api_host_port "$C" 1234)"
printf "external-controller: ::1:7779\n" > "$C"
eq "unbracketed IPv6 with port" "[::1] 7779" "$(api_host_port "$C" 1234)"
printf "external-controller: :7777\n" > "$C"
eq "empty host defaults to loopback" "127.0.0.1 7777" "$(api_host_port "$C" 1234)"
printf "external-controller: 0.0.0.0:notaport\n" > "$C"
eq "bad port falls back" "127.0.0.1 1234" "$(api_host_port "$C" 1234)"
printf "external-controller: 0.0.0.0:70000\n" > "$C"
eq "out-of-range port falls back" "127.0.0.1 1234" "$(api_host_port "$C" 1234)"
printf "mode: rule\n" > "$C"
eq "missing controller uses fallback" "127.0.0.1 1234" "$(api_host_port "$C" 1234)"
rm -f "$C"
eq "missing config uses fallback" "127.0.0.1 9090" "$(api_host_port "$C" '')"

printf "secret: 'a # b' # note\n" > "$C"
eq "quoted secret keeps #" "a # b" "$(api_secret "$C")"
printf 'secret: "a \\"b\\" # c" # note\n' > "$C"
eq "double-quoted secret escapes" 'a "b" # c' "$(api_secret "$C")"
printf "secret: 'it''s'\n" > "$C"
eq "single-quoted secret doubles quote" "it's" "$(api_secret "$C")"
printf "secret: plain # note\n" > "$C"
eq "unquoted secret stops at comment" "plain" "$(api_secret "$C")"
printf "secret: 'unterminated\n" > "$C"
eq "unterminated quote is unusable" "" "$(api_secret "$C")"
printf "dns:\n  secret: nested\n" > "$C"
eq "nested secret is ignored" "" "$(api_secret "$C")"
printf "secret: first\nsecret: second\n" > "$C"
eq "first top-level secret wins" "first" "$(api_secret "$C")"

# The endpoint parser never writes the secret to stderr/stdout while probing.
printf "external-controller: 127.0.0.1:9999\nsecret: topsecret\n" > "$C"
out="$(api_base_url "$C" 9090 2>&1)"
case "$out" in *topsecret*) fail "api helpers do not leak the secret" ;; *) pass "api helpers do not leak the secret" ;; esac

finish
