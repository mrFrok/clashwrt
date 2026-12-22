#!/bin/sh
# filectl.sh: rule file management and provider reload with the controller
# endpoint and secret from config.yaml.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
L="$T/../clashwrt/files/usr/libexec/clashwrt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/db" "$TMP/mihomo/lst"
cp "$T"/shim/uci "$T"/shim/logger "$TMP/bin/"
cat > "$TMP/bin/curl" <<'X'
#!/bin/sh
for a; do printf '%s\n' "$a"; done > "$LOG"
[ -e "$FAIL_HTTP" ] && exit 22
exit 0
X
chmod +x "$TMP/bin/curl"
export PATH="$TMP/bin:$PATH" UCI_DB="$TMP/db" LOG="$TMP/log" FAIL_HTTP="$TMP/fail" \
	CLASHWRT_FUNCTIONS="$T/shim/functions.sh" CLASHWRT_STAGING="$TMP/staging"
UCI() { UCI_DB="$TMP/db" "$T/shim/uci" "$@"; }
UCI set "clashwrt.config.mihomo_dir=$TMP/mihomo"
UCI set clashwrt.config.list_subdir=lst
UCI set clashwrt.config.api_port=9090
F() { sh "$L/filectl.sh" "$@" 2>&1; }

eq "dir is the configured list directory" "$TMP/mihomo/lst" "$(F dir)"

printf 'one\ntwo\n' > "$TMP/staging"
out="$(F save rules.txt)" || fail "save: $out"
eq "saved file content" "one
two" "$(cat "$TMP/mihomo/lst/rules.txt")"
eq "list shows name, bytes and lines" "rules.txt	8	2" "$(F list)"
: > "$TMP/mihomo/lst/empty.txt"
eq "an empty file lists as zero lines" "empty.txt	0	0" "$(F list | grep '^empty.txt')"
rm -f "$TMP/mihomo/lst/empty.txt"
eq "read returns the content" "one
two" "$(F read rules.txt)"

out="$(F read '../config.yaml')"; rc=$?
[ "$rc" -ne 0 ] && pass "a path name is refused" || fail "a path name is refused ($out)"
out="$(F read '.hidden')"; rc=$?
[ "$rc" -ne 0 ] && pass "a hidden name is refused" || fail "a hidden name is refused ($out)"
out="$(F save 'bad name')"; rc=$?
[ "$rc" -ne 0 ] && pass "a name with spaces is refused" || fail "a name with spaces is refused ($out)"

out="$(F delete rules.txt)"; rc=$?
[ "$rc" = 0 ] && [ ! -e "$TMP/mihomo/lst/rules.txt" ] && pass "delete removes the file" || fail "delete removes the file ($out)"

# reload: controller endpoint and secret from config.yaml, HTTP failures reported
printf "external-controller: 0.0.0.0:9999 # custom\nsecret: 's3 # c' # note\n" > "$TMP/mihomo/config.yaml"
out="$(F reload kinopub)"
grep -qx 'http://127.0.0.1:9999/providers/rules/kinopub' "$LOG" && pass "reload uses config external-controller" || fail "reload uses config external-controller ($(cat "$LOG"))"
grep -qx 'Authorization: Bearer s3 # c' "$LOG" && pass "reload sends the secret as one header" || fail "reload sends the secret as one header ($(cat "$LOG"))"
grep -qx -- '-f' "$LOG" && pass "reload makes curl fail on HTTP errors" || fail "reload makes curl fail on HTTP errors"
case "$out" in *"asked mihomo to reload provider kinopub"*) pass "successful reload says so" ;; *) fail "successful reload says so ($out)" ;; esac

: > "$FAIL_HTTP"
out="$(F reload kinopub)"
case "$out" in *"could not reach mihomo API"*) pass "an HTTP error is reported as a failure" ;; *) fail "an HTTP error is reported as a failure ($out)" ;; esac
case "$out" in *"asked mihomo"*) fail "no success message after a failed reload" ;; *) pass "no success message after a failed reload" ;; esac
rm -f "$FAIL_HTTP"

printf 'mode: rule\n' > "$TMP/mihomo/config.yaml"
UCI set clashwrt.config.api_port=9100
out="$(F reload kinopub)"
grep -qx 'http://127.0.0.1:9100/providers/rules/kinopub' "$LOG" && pass "missing external-controller falls back to UCI api_port" || fail "missing external-controller falls back to UCI api_port ($(cat "$LOG"))"
grep -qx 'Authorization: Bearer ' "$LOG" && fail "no secret: no Authorization header" || pass "no secret: no Authorization header"

# symlinks in the list directory are neither read, written nor deleted
printf 'target\n' > "$TMP/target.txt"
ln -s "$TMP/target.txt" "$TMP/mihomo/lst/link.txt"
out="$(F read link.txt)"; rc=$?
[ "$rc" -ne 0 ] && pass "reading a symlink is refused" || fail "reading a symlink is refused ($out)"
out="$(F list)"
case "$out" in *link.txt*) fail "list hides symlinks" ;; *) pass "list hides symlinks" ;; esac
printf 'new\n' > "$TMP/staging"
out="$(F save link.txt)"; rc=$?
[ "$rc" -ne 0 ] && [ "$(cat "$TMP/target.txt")" = target ] && pass "saving through a symlink is refused" || fail "saving through a symlink is refused ($out)"
out="$(F delete link.txt)"; rc=$?
[ "$rc" -ne 0 ] && [ -L "$TMP/mihomo/lst/link.txt" ] && pass "deleting a symlink is refused" || fail "deleting a symlink is refused ($out)"
rm -f "$TMP/mihomo/lst/link.txt" "$TMP/target.txt"

# list_subdir cannot step outside mihomo_dir
UCI set clashwrt.config.list_subdir=../../outside
eq "list_subdir traversal falls back to lst" "$TMP/mihomo/lst" "$(F dir)"

finish
