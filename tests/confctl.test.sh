#!/bin/sh
# confctl.sh config backups: automatic rotation keeps its own backups, works
# across reboots and clock jumps, never touches user-kept files, and updates
# its manifest on rename/delete.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
L="$T/../clashwrt/files/usr/libexec/clashwrt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP" /tmp/clashwrt-staging /tmp/clashwrt-staged.*' EXIT

mkdir -p "$TMP/bin" "$TMP/db" "$TMP/mihomo/backups"
cp "$T"/shim/uci "$T"/shim/logger "$TMP/bin/"
cat > "$TMP/bin/mihomo" <<'X'
#!/bin/sh
[ -f "$3/config.yaml" ] || exit 1
grep -q '^INVALID' "$3/config.yaml" && exit 1
exit 0
X
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/pidof"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/setsid"
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH" UCI_DB="$TMP/db" CLASHWRT_FUNCTIONS="$T/shim/functions.sh"
UCI_DB="$TMP/db" "$T/shim/uci" set "clashwrt.config.mihomo_dir=$TMP/mihomo"
C="$L/confctl.sh"
CONF="$TMP/mihomo/config.yaml"
DIR="$TMP/mihomo/backups"
MANIFEST="$DIR/.clashwrt-auto"

printf 'mode: rule # v0\n' > "$CONF"
# old manual/legacy files must survive rotation untouched
printf 'user bak\n' > "$TMP/mihomo/config.yaml.bak-user"
printf 'user 1\n' > "$DIR/config-mine.yaml"
printf 'legacy auto\n' > "$DIR/config-12345.yaml"

apply() {
	printf '%s\n' "$1" > /tmp/clashwrt-staging
	sh "$C" apply 2>&1
}
auto_count() { ls -1 "$DIR" | grep -c '^config-auto-'; }
manifest_count() { [ -f "$MANIFEST" ] && grep -c . "$MANIFEST" || echo 0; }

for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
	out="$(apply "mode: rule # v$i")" || fail "apply $i: $out"
done
eq "the latest config is installed" "mode: rule # v12" "$(cat "$CONF")"
eq "the installed config is private" "600" "$(stat -c %a "$CONF")"
eq "rotation keeps ten automatic backups" "10" "$(auto_count)"
eq "the manifest has those ten" "10" "$(manifest_count)"
eq "oldest automatic backups are gone" "0" "$(ls "$DIR" | grep -c '^config-auto-00000000[12]\.yaml$')"
eq "first kept backup holds v2" "mode: rule # v2" "$(cat "$DIR/config-auto-000000003.yaml")"
eq "newest backup holds v11" "mode: rule # v11" "$(cat "$DIR/config-auto-000000012.yaml")"
[ -f "$TMP/mihomo/config.yaml.bak-user" ] && pass "legacy config.yaml.bak-* is kept" || fail "legacy config.yaml.bak-* is kept"
[ -f "$DIR/config-mine.yaml" ] && [ -f "$DIR/config-12345.yaml" ] &&
	pass "other user backups are kept" || fail "other user backups are kept"

# a restart in name numbering does not depend on uptime or the wall clock
out="$(apply "mode: rule # v13")" || fail "apply 13: $out"
eq "the sequence continues after a reboot" "config-auto-000000013.yaml" "$(tail -n1 "$MANIFEST")"
eq "the new backup holds v12" "mode: rule # v12" "$(cat "$DIR/config-auto-000000013.yaml")"

# a user file colliding with the next name is skipped, never overwritten
printf 'user collision\n' > "$DIR/config-auto-000000014.yaml"
out="$(apply "mode: rule # v14")" || fail "apply 14: $out"
eq "next free number is used on collision" "config-auto-000000015.yaml" "$(tail -n1 "$MANIFEST")"
eq "the colliding user file is untouched" "user collision" "$(cat "$DIR/config-auto-000000014.yaml")"
case "$(cat "$MANIFEST")" in *config-auto-000000014.yaml*) fail "user collision is not in the manifest" ;; *) pass "user collision is not in the manifest" ;; esac

# rename and delete update the manifest; a renamed backup is the user's
name="$(tail -n1 "$MANIFEST")"
out="$(sh "$C" rename-backup "$name" config-kept.yaml 2>&1)" || fail "rename-backup: $out"
[ -f "$DIR/config-kept.yaml" ] && [ ! -e "$DIR/$name" ] && pass "rename-backup renames the file" || fail "rename-backup renames the file ($out)"
case "$(cat "$MANIFEST")" in *config-kept.yaml*) fail "renamed backup left the manifest" ;; *) pass "renamed backup left the manifest" ;; esac
old="$(head -n1 "$MANIFEST")"
out="$(sh "$C" delete-backup "$old" 2>&1)" || fail "delete-backup: $out"
[ ! -e "$DIR/$old" ] && pass "delete-backup deletes the file" || fail "delete-backup deletes the file ($out)"
case "$(cat "$MANIFEST")" in *"$old"*) fail "deleted backup left the manifest" ;; *) pass "deleted backup left the manifest" ;; esac

# rotation no longer touches the renamed backup, even when over the limit
out="$(apply "mode: rule # v15")" || fail "apply 15: $out"
[ -f "$DIR/config-kept.yaml" ] && pass "a renamed backup survives rotation" || fail "a renamed backup survives rotation"
[ -f "$DIR/config-mine.yaml" ] && pass "user backups survive more rotation" || fail "user backups survive more rotation"
eq "auto count stays at ten" "10" "$(auto_count)"

# an invalid config is refused before a backup or replacement
before="$(cat "$CONF")"; nbefore="$(manifest_count)"
out="$(apply "INVALID: true")"
rc=$?
[ "$rc" -ne 0 ] && pass "an invalid config is refused" || fail "an invalid config is refused ($out)"
eq "the installed config is unchanged" "$before" "$(cat "$CONF")"
eq "no backup was added for a refused config" "$nbefore" "$(manifest_count)"

# discard removes a staged candidate without touching the installed config
printf 'mode: rule # discarded\n' > /tmp/clashwrt-staging
out="$(sh "$C" discard 2>&1)" || fail "discard: $out"
[ ! -e /tmp/clashwrt-staging ] && pass "discard removes a staged config" || fail "discard removes a staged config"
eq "discard leaves the installed config unchanged" "$before" "$(cat "$CONF")"

# backups lists config-* files, never the manifest
out="$(sh "$C" backups 2>&1)"
case "$out" in *config-kept.yaml*) pass "backups lists user-visible backups" ;; *) fail "backups lists user-visible backups ($out)" ;; esac
case "$out" in *.clashwrt-auto*) fail "backups hides the manifest" ;; *) pass "backups hides the manifest" ;; esac

finish
