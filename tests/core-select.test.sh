#!/bin/sh
# install.sh select_core: new installs default to meow-openwrt lightweight
# where it fits; existing installs keep their core and profile; unsupported
# platforms use mihomo; explicit choices are kept.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
INSTALL="$T/../install.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

sed -n '/^meow_package_profile() {/,/^}/p' "$INSTALL" > "$TMP/meow_package_profile.sh"
sed -n '/^select_core() {/,/^}/p' "$INSTALL" > "$TMP/select_core.sh"
sed -n -e 's/^\(CORE_MIN_KB\|CORE_EST_KB\|CORE_GZ_KB\|MEOW_[A-Z_]*_KB\)=\([0-9][0-9]*\).*/\1=\2/p' \
	"$INSTALL" > "$TMP/constants.sh"
. "$TMP/constants.sh"
. "$TMP/meow_package_profile.sh"
. "$TMP/select_core.sh"

t() { printf '%s' "$1"; }
ask() { printf '%s' "$2"; }
mb() { echo "$(( ($1 + 512) / 1024 )) MB"; }
die() { echo "DIE: $*" >&2; exit 1; }

setup() {
	SKIP_CORE=0; WANT_TYPE=""; WANT_PROFILE=""; MEOW_PROFILE=""
	INTERACTIVE=0; QUICK=0; RAM_OK=1; MEOW_ARCH_OK=1
	FLASH_KB=262144; CUR_TYPE=mihomo; CUR_PROFILE=""; HAVE_CORE=0
	unset _mihomo_ok MEOW_OK
}

setup; select_core
eq "fresh supported install chooses meow" "meow" "$CORE_TYPE"
eq "fresh supported install chooses lightweight" "lightweight" "$MEOW_PROFILE"

setup; HAVE_CORE=1; CUR_TYPE=mihomo
select_core
eq "existing mihomo install stays on mihomo" "mihomo" "$CORE_TYPE"
eq "existing mihomo has no meow profile" "" "$MEOW_PROFILE"

setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=lightweight
select_core
eq "existing meow install stays on meow" "meow" "$CORE_TYPE"
eq "existing meow keeps its profile" "lightweight" "$MEOW_PROFILE"

mkdir -p "$TMP/pkgroot/usr/lib/opkg/info" "$TMP/pkgroot/lib/apk/packages"
: > "$TMP/pkgroot/usr/lib/opkg/info/meow-full.control"
setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=""
CLASHWRT_PKG_ROOT="$TMP/pkgroot"
select_core
unset CLASHWRT_PKG_ROOT
eq "installed full package is kept when core_profile is missing" "meow" "$CORE_TYPE"
eq "with its installed full profile" "full" "$MEOW_PROFILE"

rm -f "$TMP/pkgroot/usr/lib/opkg/info/meow-full.control"
: > "$TMP/pkgroot/lib/apk/packages/meow-tiny-upx.list"
setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=""
CLASHWRT_PKG_ROOT="$TMP/pkgroot"
select_core
unset CLASHWRT_PKG_ROOT
eq "installed apk package profile is resolved" "tiny-upx" "$MEOW_PROFILE"

setup; WANT_TYPE=mihomo; select_core
eq "explicit CORE_TYPE=mihomo is kept" "mihomo" "$CORE_TYPE"

setup; FLASH_KB=60000; RAM_OK=0; MEOW_ARCH_OK=0; select_core
eq "unsupported arch uses mihomo" "mihomo" "$CORE_TYPE"

out="$(setup; MEOW_ARCH_OK=0; WANT_TYPE=meow; select_core 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && case "$out" in *"CORE_TYPE=meow is not possible"*) true ;; *) false ;; esac &&
	pass "explicit meow on unsupported arch is refused" || fail "explicit meow on unsupported arch is refused ($out)"

setup; FLASH_KB=$((MEOW_LIGHT_KB + 100)); RAM_OK=0; select_core
eq "flash fitting only lightweight suggests lightweight" "meow" "$CORE_TYPE"
eq "and picks the lightweight profile" "lightweight" "$MEOW_PROFILE"

setup; FLASH_KB=$((MEOW_TINY_KB + 100)); RAM_OK=0; select_core
eq "flash fitting only tiny picks tiny" "tiny" "$MEOW_PROFILE"

setup; FLASH_KB=$((MEOW_TINY_UPX_KB + 100)); RAM_OK=0; select_core
eq "flash fitting only tiny-upx picks tiny-upx" "tiny-upx" "$MEOW_PROFILE"

setup; FLASH_KB=$((MEOW_TINY_UPX_KB - 2000)); RAM_OK=0; select_core
eq "fresh install with too little flash uses mihomo" "mihomo" "$CORE_TYPE"

setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=tiny-upx; FLASH_KB=$((MEOW_TINY_UPX_KB - 2000)); RAM_OK=0; select_core
eq "existing meow survives low free flash" "meow" "$CORE_TYPE"
eq "and keeps tiny-upx" "tiny-upx" "$MEOW_PROFILE"

setup; HAVE_CORE=0; CUR_TYPE=meow; CUR_PROFILE=full; FLASH_KB=$((MEOW_TINY_UPX_KB - 2000)); RAM_OK=0; select_core
eq "dangling meow symlink on low flash falls back to mihomo" "mihomo" "$CORE_TYPE"
eq "and does not inherit a stale meow profile" "" "$MEOW_PROFILE"

setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=full; FLASH_KB=262144; select_core
eq "existing full stays full on roomy flash" "meow" "$CORE_TYPE"
eq "without migrating to the new default" "full" "$MEOW_PROFILE"

setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=full; FLASH_KB=$((MEOW_LIGHT_KB + 100)); RAM_OK=0; select_core
eq "existing full is kept when thresholds only offer lightweight" "meow" "$CORE_TYPE"
eq "with its own profile" "full" "$MEOW_PROFILE"

setup; HAVE_CORE=1; CUR_TYPE=meow; CUR_PROFILE=full; WANT_PROFILE=full; FLASH_KB=$((MEOW_LIGHT_KB + 100)); RAM_OK=0; select_core
eq "explicit same profile is accepted on low flash" "full" "$MEOW_PROFILE"

setup; WANT_PROFILE=full; select_core
eq "explicit MEOW_PROFILE=full is kept" "full" "$MEOW_PROFILE"

out="$(setup; WANT_PROFILE=full; FLASH_KB=$((MEOW_LIGHT_KB + 100)); RAM_OK=0; select_core 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && case "$out" in *"MEOW_PROFILE=full does not fit"*) true ;; *) false ;; esac &&
	pass "a new profile that does not fit is refused" || fail "a new profile that does not fit is refused ($out)"

setup; WANT_PROFILE=tiny; select_core
eq "explicit MEOW_PROFILE is kept" "tiny" "$MEOW_PROFILE"

setup; SKIP_CORE=1; CUR_TYPE=meow; CUR_PROFILE=full; select_core
eq "SKIP_CORE keeps the installed core type" "meow" "$CORE_TYPE"
eq "SKIP_CORE leaves the profile empty" "" "$MEOW_PROFILE"

finish
