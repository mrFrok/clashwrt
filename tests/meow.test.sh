#!/bin/sh
# updctl.sh core-use: switching between mihomo and meow-openwrt, which comes
# as an OpenWrt package (opkg here, faked), checked against GitHub's SHA-256.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
L="$T/../clashwrt/files/usr/libexec/clashwrt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/db" "$TMP/core" "$TMP/work" "$TMP/srv" "$TMP/pkg/usr/lib/opkg/info" "$TMP/store"
cp "$T"/shim/uci "$T"/shim/logger "$TMP/bin/"

# mihomo, as a .gz release asset
{ printf '#!/bin/sh\necho "Mihomo Meta v1.19.99 linux arm64"\nexit 0\n#'; head -c 300000 /dev/zero | tr '\0' a; echo; } > "$TMP/srv/mihomo"
gzip -c "$TMP/srv/mihomo" > "$TMP/srv/core.gz"
MSHA="$(sha256sum "$TMP/srv/core.gz" | awk '{ print $1 }')"

# meow's binary, and an .ipk around it the way meow-openwrt's package.sh makes one
{ printf '#!/bin/sh\necho "Meow Meta 0.29.0"\nexit 0\n#'; head -c 100000 /dev/zero | tr '\0' m; echo; } > "$TMP/srv/meow"
mkpkg() {
	_d="$TMP/mk.$1"; rm -rf "$_d"; mkdir -p "$_d/ctl" "$_d/data/usr/bin" "$_d/ipk"
	cp "$TMP/srv/meow" "$_d/data/usr/bin/meow"
	printf 'Package: %s\nVersion: 0.29.0-1\nArchitecture: aarch64_cortex-a53\nInstalled-Size: %s\n' "$1" "$(wc -c < "$TMP/srv/meow")" > "$_d/ctl/control"
	echo 2.0 > "$_d/ipk/debian-binary"
	(cd "$_d/ctl" && tar -czf "$_d/ipk/control.tar.gz" ./control)
	(cd "$_d/data" && tar -czf "$_d/ipk/data.tar.gz" ./usr)
	(cd "$_d/ipk" && tar -czf "$TMP/srv/${1}_0.29.0-1_aarch64_cortex-a53.ipk" ./debian-binary ./control.tar.gz ./data.tar.gz)
	sha256sum "$TMP/srv/${1}_0.29.0-1_aarch64_cortex-a53.ipk" | awk '{ print $1 }'
}
TSHA="$(mkpkg meow-tiny)"
USHA="$(mkpkg meow-tiny-upx)"
FSHA="$(mkpkg meow-full)"
LSHA="$(mkpkg meow)"

cat > "$TMP/bin/curl" <<'X'
#!/bin/sh
for a; do u="$a"; done
o=""; prev=""
for a; do [ "$prev" = -o ] && o="$a"; prev="$a"; done
echo "$u" >> "$SRV/urls"
out() { if [ -n "$o" ]; then cat "$1" > "$o"; else cat "$1"; fi; }
case "$u" in
*/mrFrok/meow-openwrt/releases/latest) printf '{\n  "tag_name": "owrt-v0.29.0-1"\n}\n' ;;
*/repos/mrFrok/meow-openwrt/releases/tags/*)
	printf '{\n  "assets": [\n    {\n      "name": "meow-tiny_0.29.0-1_aarch64_cortex-a53.ipk",\n      "digest": "sha256:%s"\n    },\n    {\n      "name": "meow-tiny-upx_0.29.0-1_aarch64_cortex-a53.ipk",\n      "digest": "sha256:%s"\n    },\n    {\n      "name": "meow-full_0.29.0-1_aarch64_cortex-a53.ipk",\n      "digest": "sha256:%s"\n    },\n    {\n      "name": "meow_0.29.0-1_aarch64_cortex-a53.ipk",\n      "digest": "sha256:%s"\n    }\n  ]\n}\n' "${TDIG:-$TSHA}" "$USHA" "$FSHA" "$LSHA" ;;
*/repos/MetaCubeX/mihomo/releases/*)
	printf '{\n  "tag_name": "v1.19.99",\n  "assets": [\n    {\n      "name": "mihomo-linux-arm64-v1.19.99.gz",\n      "digest": "sha256:%s"\n    }\n  ]\n}\n' "$MSHA" ;;
*/releases/download/*/*.ipk)
	case " $* " in *" -I"* | *" -sSIL "*) exit 0 ;; esac
	[ -f "$SRV/${u##*/}" ] || exit 22
	out "$SRV/${u##*/}" ;;
*/releases/download/*/*.gz)
	case " $* " in *" -I"* | *" -sSIL "*) exit 0 ;; esac
	out "$SRV/core.gz" ;;
*) exit 22 ;;
esac
X
# opkg: installs the package's binary and its control, as the real one would,
# and keeps a status file the rollback has to restore too
cat > "$TMP/bin/opkg" <<'X'
#!/bin/sh
STATUS="$CLASHWRT_PKG_ROOT/usr/lib/opkg/status"
case "$1" in
install)
	f="$3"; n="${f##*/}"; n="${n%%_*}"
	tar -xzOf "$f" ./data.tar.gz | tar -xzOf - ./usr/bin/meow > "$CLASHWRT_BIN_DIR/meow" || exit 1
	chmod +x "$CLASHWRT_BIN_DIR/meow"
	tar -xzOf "$f" ./control.tar.gz | tar -xzOf - ./control > "$CLASHWRT_PKG_ROOT/usr/lib/opkg/info/$n.control"
	if [ -f "$STATUS" ]; then grep -vx "Package: $n" "$STATUS" > "$STATUS.tmp" || true; else : > "$STATUS.tmp"; fi
	printf 'Package: %s\n' "$n" >> "$STATUS.tmp"
	mv "$STATUS.tmp" "$STATUS"
	echo "$n" >> "$SRV/opkg.log" ;;
remove)
	rm -f "$CLASHWRT_PKG_ROOT/usr/lib/opkg/info/$2.control" "$CLASHWRT_BIN_DIR/meow"
	if [ -f "$STATUS" ]; then
		grep -vx "Package: $2" "$STATUS" > "$STATUS.tmp" || true
		mv "$STATUS.tmp" "$STATUS"
	fi
	echo "-$2" >> "$SRV/opkg.log" ;;
esac
X
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/pidof"
# room checks read df: report a roomy tmpfs except where a test sets DF_FREE
cat > "$TMP/bin/df" <<'X'
#!/bin/sh
for a; do p="$a"; done
free="${DF_FREE:-1048576}"
mp=/
case "$p" in "$CLASHWRT_BIN_DIR"*) mp=/fakeflash ;; *) free=1048576 ;; esac
echo "Filesystem 1K-blocks Used Available Use% Mounted on"
echo "tmpfs 2097152 $((2097152 - free)) $free 1% $mp"
X
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH" UCI_DB="$TMP/db" SRV="$TMP/srv" TSHA USHA FSHA LSHA MSHA \
	CLASHWRT_BIN_DIR="$TMP/core" CLASHWRT_CORE_INIT="$TMP/no-init" CLASHWRT_STORE_DIR="$TMP/store" \
	CLASHWRT_TMPDIR="$TMP/work" CLASHWRT_PKG_ROOT="$TMP/pkg" CLASHWRT_PKG=ipk \
	MIHOMO_ARCH=arm64 MEOW_ARCH=aarch64_cortex-a53 DF_FREE=1048576

upd() { sh "$L/updctl.sh" "$@" 2>&1; }
st() { upd core-status | sed -n "s/^$1:[[:space:]]*//p"; }

# start from mihomo on flash
cp "$TMP/srv/mihomo" "$TMP/core/mihomo"; chmod +x "$TMP/core/mihomo"

uci set clashwrt.config.mode=tproxy
uci set clashwrt.config.mode_auto=tproxy
out="$(TDIG=0000000000000000000000000000000000000000000000000000000000000000 upd core-use meow tiny)"
case "$out" in *"SHA-256 mismatch"*) pass "a meow package with the wrong digest is refused" ;; *) fail "a meow package with the wrong digest is refused ($out)" ;; esac
[ -L "$TMP/core/mihomo" ] && fail "and mihomo stays" || pass "and mihomo stays"
[ -e "$TMP/core/meow" ] && fail "nothing installed on a mismatch" || pass "nothing installed on a mismatch"

out="$(upd core-use meow tiny)"
case "$out" in *"SHA-256 checked: $TSHA"*) pass "the meow package is checked" ;; *) fail "the meow package is checked ($out)" ;; esac
grep -q '/owrt-v0.29.0-1/meow-tiny_0.29.0-1_aarch64_cortex-a53.ipk$' "$TMP/srv/urls" && pass "the tiny ipk of the latest release is fetched" || fail "the tiny ipk of the latest release is fetched ($(cat "$TMP/srv/urls"))"
eq "mihomo links to meow" "$TMP/core/meow" "$(readlink "$TMP/core/mihomo")"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow-tiny.control" ] && pass "installed as a package" || fail "installed as a package"
eq "core_type is meow" meow "$(uci get clashwrt.config.core_type)"
eq "core_profile is tiny" tiny "$(uci get clashwrt.config.core_profile)"
eq "the mode stays: meow serves tproxy too" tproxy "$(uci get clashwrt.config.mode)"
eq "the release is noted" "owrt-v0.29.0-1 meow-tiny" "$(cat "$TMP/store/meow.note")"

eq "status: the core" meow "$(st core)"
eq "status: the profile" tiny "$(st profile)"
eq "status: installed" owrt-v0.29.0-1 "$(st installed)"
eq "status: current" current "$(st update)"
eq "no Go memory settings for meow" "" "$(upd core-env)"
out="$(upd core-store gz)"
case "$out" in *"stays on flash"*) pass "meow is not packed into RAM" ;; *) fail "meow is not packed into RAM ($out)" ;; esac

# the "Update core" button follows core_type
rm -f "$TMP/srv/urls"
out="$(upd core-install)"
grep -q 'meow-tiny_0.29.0-1' "$TMP/srv/urls" && pass "core-install updates meow" || fail "core-install updates meow ($out)"

# the package database says which release is installed, whatever the note
echo "owrt-v0.28.0-5 meow-tiny" > "$TMP/store/meow.note"
eq "status: installed, from the package database" owrt-v0.29.0-1 "$(st installed)"
eq "status: so still current" current "$(st update)"

# a package manager that fails over something unrelated (apk 3 with a broken
# package elsewhere) while this one went in: installed, with a warning
mv "$TMP/bin/opkg" "$TMP/bin/opkg.real"
printf '#!/bin/sh\n"$(dirname "$0")/opkg.real" "$@"\necho "1 error; 194.9 MiB in 514 packages"\nexit 1\n' > "$TMP/bin/opkg"; chmod +x "$TMP/bin/opkg"
out="$(upd core-install)"
case "$out" in *"reported an error, but meow-tiny owrt-v0.29.0-1 is installed"*) pass "an unrelated package error does not fail the install" ;; *) fail "an unrelated package error does not fail the install ($out)" ;; esac
eq "and the release is noted" "owrt-v0.29.0-1 meow-tiny" "$(cat "$TMP/store/meow.note")"
mv "$TMP/bin/opkg.real" "$TMP/bin/opkg"

# another profile replaces the one installed
out="$(upd core-use meow full)"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow-full.control" ] && [ ! -f "$TMP/pkg/usr/lib/opkg/info/meow-tiny.control" ] &&
	pass "full replaces tiny" || fail "full replaces tiny ($out)"
eq "and the link still holds" "$TMP/core/meow" "$(readlink "$TMP/core/mihomo")"

# a failed profile replacement restores the previous core and package
old_hash="$(sha256sum "$TMP/core/meow" | awk '{ print $1 }')"
mv "$TMP/bin/opkg" "$TMP/bin/opkg.real"
cat > "$TMP/bin/opkg" <<'X'
#!/bin/sh
case "$1" in
	install) exit 1 ;;
	remove) "$(dirname "$0")/opkg.real" "$@" ;;
esac
X
chmod +x "$TMP/bin/opkg"
out="$(upd core-use meow tiny)"; rc=$?
[ "$rc" -ne 0 ] && pass "a failed profile install fails" || fail "a failed profile install fails ($out)"
case "$out" in *"the old core is back"*) pass "and says the old core is back" ;; *) fail "and says the old core is back ($out)" ;; esac
eq "the old binary is back" "$old_hash" "$(sha256sum "$TMP/core/meow" 2>/dev/null | awk '{ print $1 }')"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow-full.control" ] && [ ! -f "$TMP/pkg/usr/lib/opkg/info/meow-tiny.control" ] &&
	pass "the old package record is back" || fail "the old package record is back"
grep -qx 'Package: meow-full' "$TMP/pkg/usr/lib/opkg/status" && ! grep -qx 'Package: meow-tiny' "$TMP/pkg/usr/lib/opkg/status" &&
	pass "and the package database is back" || fail "and the package database is back ($(cat "$TMP/pkg/usr/lib/opkg/status" 2>/dev/null))"
eq "and the core still reports its profile" full "$(st profile)"
eq "and the note is unchanged" "owrt-v0.29.0-1 meow-full" "$(cat "$TMP/store/meow.note")"
mv "$TMP/bin/opkg.real" "$TMP/bin/opkg"

# the UPX build of tiny has its own package name and assets
: > "$TMP/srv/urls"
out="$(upd core-use meow tiny-upx)"
grep -q '/owrt-v0.29.0-1/meow-tiny-upx_0.29.0-1_aarch64_cortex-a53.ipk$' "$TMP/srv/urls" &&
	pass "the tiny-upx ipk is fetched" || fail "the tiny-upx ipk is fetched ($(cat "$TMP/srv/urls"))"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow-tiny-upx.control" ] && pass "tiny-upx installs as its package" || fail "tiny-upx installs as its package"
eq "tiny-upx is recorded" tiny-upx "$(uci get clashwrt.config.core_profile)"
eq "status: tiny-upx profile" tiny-upx "$(st profile)"
# replacing the same package does not need the 1 MB margin for a profile switch
out="$(DF_FREE=10 upd core-use meow tiny-upx 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && pass "same-profile replacement works with tiny free space" || fail "same-profile replacement works with tiny free space ($out)"
out="$(upd core-use meow full)" >/dev/null 2>&1
# an explicit existing full profile stays full on core-install
: > "$TMP/srv/urls"
out="$(upd core-install)"
grep -q '/owrt-v0.29.0-1/meow-full_0.29.0-1_aarch64_cortex-a53.ipk$' "$TMP/srv/urls" &&
	pass "core-install keeps an existing full profile" || fail "core-install keeps an existing full profile ($(cat "$TMP/srv/urls"))"
eq "and records full" full "$(uci get clashwrt.config.core_profile)"
# UCI lost core_profile: the installed package keeps full, not lightweight
uci set clashwrt.config.core_profile=''
out="$(upd core-install)"
eq "missing core_profile keeps the installed full package" full "$(uci get clashwrt.config.core_profile)"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow-full.control" ] && [ ! -f "$TMP/pkg/usr/lib/opkg/info/meow.control" ] &&
	pass "and does not replace it with lightweight" || fail "and does not replace it with lightweight ($out)"

# an .apk is named the apk way (this release lists none, so it stops there)
out="$(CLASHWRT_PKG=apk upd core-use meow tiny)"
case "$out" in *"has no package for aarch64_cortex-a53 (meow-tiny-0.29.0-r1_aarch64_cortex-a53.apk)"*) pass "the apk file name; a release without it says so" ;; *) fail "the apk file name ($out)" ;; esac
eq "a file the release lacks changes nothing" meow-full "$(cut -d' ' -f2 "$TMP/store/meow.note")"

# a router meow has no build for
out="$(MEOW_ARCH='' upd core-use meow)"
case "$out" in *"no build for this router"*) pass "an unsupported arch is refused" ;; *) fail "an unsupported arch is refused ($out)" ;; esac

# a hand-installed meow binary with no package/note still reports a valid tag
rm -f "$TMP/pkg/usr/lib/opkg/info/meow-full.control" "$TMP/store/meow.note"
eq "status: hand-installed meow uses the release tag format" "owrt-v0.29.0-0" "$(st installed)"
printf 'Package: meow-full\nVersion: 0.29.0-1\nArchitecture: aarch64_cortex-a53\nInstalled-Size: 1\n' \
	> "$TMP/pkg/usr/lib/opkg/info/meow-full.control"
echo "owrt-v0.29.0-1 meow-full" > "$TMP/store/meow.note"

# and back to mihomo: the package goes once mihomo is in place
out="$(upd core-use mihomo)"
[ -f "$TMP/core/mihomo" ] && [ ! -L "$TMP/core/mihomo" ] && cmp -s "$TMP/core/mihomo" "$TMP/srv/mihomo" &&
	pass "mihomo is back on flash" || fail "mihomo is back on flash ($out)"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow-full.control" ] && fail "meow's package is removed" || pass "meow's package is removed"
[ -e "$TMP/store/meow.note" ] && fail "and its note" || pass "and its note"
eq "core_type is mihomo" mihomo "$(uci get clashwrt.config.core_type)"
eq "the mode stays with mihomo" tproxy "$(uci get clashwrt.config.mode)"
eq "status: the core" mihomo "$(st core)"

uci set clashwrt.config.mode=auto_redirect
upd core-use mihomo >/dev/null 2>&1
eq "auto_redirect, which mihomo cannot do, goes back to the test's mode" tproxy "$(uci get clashwrt.config.mode)"

# a failed switch from mihomo to meow restores mihomo even when its flash
# copy had to be removed first to make room
# tiny-upx is already compressed: on a compressing flash it needs its full
# size, not the 3/4 discount of the other Rust profiles
mv "$TMP/core/mihomo" "$TMP/mihomo.keep"
CLASHWRT_FLASH_COMPRESSES=1 DF_FREE=1110 out="$(upd core-use meow tiny-upx)"; rc=$?
[ "$rc" -ne 0 ] && case "$out" in *"not enough room"*) true ;; *) false ;; esac &&
	pass "tiny-upx needs its full flash size on compressing flash" || fail "tiny-upx needs its full flash size on compressing flash ($out)"
mv "$TMP/mihomo.keep" "$TMP/core/mihomo"

mihomo_hash="$(sha256sum "$TMP/core/mihomo" | awk '{ print $1 }')"
mv "$TMP/bin/opkg" "$TMP/bin/opkg.real"
cat > "$TMP/bin/opkg" <<'X'
#!/bin/sh
case "$1" in
	install) exit 1 ;;
	remove) "$(dirname "$0")/opkg.real" "$@" ;;
esac
X
chmod +x "$TMP/bin/opkg"
DF_FREE=900 out="$(upd core-use meow full)"; rc=$?
[ "$rc" -ne 0 ] && pass "a failed switch to meow fails" || fail "a failed switch to meow fails ($out)"
case "$out" in *"the old core is back"*) pass "and reports mihomo restored" ;; *) fail "and reports mihomo restored ($out)" ;; esac
eq "mihomo's binary is back" "$mihomo_hash" "$(sha256sum "$TMP/core/mihomo" 2>/dev/null | awk '{ print $1 }')"
eq "core_type is still mihomo" mihomo "$(uci get clashwrt.config.core_type)"
mv "$TMP/bin/opkg.real" "$TMP/bin/opkg"

# core-use meow with no profile defaults to lightweight, even when another
# profile was recorded before
uci set clashwrt.config.core_profile=full
out="$(upd core-use meow)"
eq "meow's default profile is lightweight" lightweight "$(uci get clashwrt.config.core_profile)"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow.control" ] && pass "the lightweight package is installed" || fail "the lightweight package is installed"
# core-install with no recorded profile also falls back to lightweight
uci set clashwrt.config.core_profile=''
out="$(upd core-install)"
eq "missing core_profile falls back to lightweight" lightweight "$(uci get clashwrt.config.core_profile)"
[ -f "$TMP/pkg/usr/lib/opkg/info/meow.control" ] && pass "and installs the lightweight package" || fail "and installs the lightweight package ($out)"
finish
