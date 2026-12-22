#!/bin/sh
# uictl.sh ui_store: the dashboard on flash, packed on flash and unpacked into
# RAM at boot, or fetched again into RAM -- and moved between them.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
L="$T/../clashwrt/files/usr/libexec/clashwrt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/db" "$TMP/mihomo" "$TMP/srv/yacd-gh-pages"
cp "$T"/shim/uci "$T"/shim/logger "$TMP/bin/"
echo '<html>yacd</html>' > "$TMP/srv/yacd-gh-pages/index.html"
echo 'self.addEventListener("fetch", function () {});' > "$TMP/srv/yacd-gh-pages/sw.js"
tar czf "$TMP/srv/ui.tar.gz" -C "$TMP/srv" yacd-gh-pages

cat > "$TMP/bin/curl" <<'X'
#!/bin/sh
[ -e "$NET_DOWN" ] && exit 7
o=""; prev=""
for a; do [ "$prev" = -o ] && o="$a"; prev="$a"; done
cp "$SRV/ui.tar.gz" "$o"
X
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/pidof"
# room checks read df: report a roomy tmpfs so the test does not depend on
# how full the host's /tmp is
cat > "$TMP/bin/df" <<'X'
#!/bin/sh
echo "Filesystem 1K-blocks Used Available Use% Mounted on"
echo "tmpfs 2097152 1 1048576 1% /"
X
chmod +x "$TMP/bin/"*
mem() { printf 'MemTotal: %s kB\nMemAvailable: %s kB\n' "$1" "$2" > "$TMP/meminfo"; }
mem 524288 400000
export PATH="$TMP/bin:$PATH" UCI_DB="$TMP/db" SRV="$TMP/srv" NET_DOWN="$TMP/down" \
	CLASHWRT_FUNCTIONS="$T/shim/functions.sh" CLASHWRT_STORE_DIR="$TMP/store" \
	CLASHWRT_UI_RAM="$TMP/ram/ui" CLASHWRT_MEMINFO="$TMP/meminfo" UI_RETRIES=1
uci set "clashwrt.config.mihomo_dir=$TMP/mihomo"
U() { sh "$L/uictl.sh" "$@" 2>&1; }
UI="$TMP/mihomo/ui"; RAM="$TMP/ram/ui"
served() { [ "$(cat "$UI/index.html" 2>/dev/null)" = '<html>yacd</html>' ]; }
linked() { [ -L "$UI" ] && [ "$(readlink "$UI")" = "$RAM" ] && served; }
reboot() { rm -rf "$TMP/ram"; }

out="$(U install yacd)"
[ -d "$UI" ] && [ ! -L "$UI" ] && served && pass "flash: installed as a directory" || fail "flash: installed as a directory ($out)"
grep -q unregister "$UI/sw.js" && pass "the service worker is replaced" || fail "the service worker is replaced"
eq "and labelled" "yacd" "$(U current)"

cp "$TMP/srv/ui.tar.gz" "$TMP/ui.good"
mkdir -p "$TMP/evil"
echo pwn > "$TMP/evil/pwn"
(cd "$TMP/evil" && tar czPf "$TMP/srv/ui.tar.gz" ../evil/pwn)
out="$(U install-url https://example/evil.tar.gz)"
case "$out" in *"could not be extracted"*) pass "a path-traversing dashboard archive is refused" ;; *) fail "a path-traversing dashboard archive is refused ($out)" ;; esac
served && pass "the previous dashboard is untouched" || fail "the previous dashboard is untouched"

# symlinks and hard links in an archive are refused before extraction
mkdir -p "$TMP/evil/yacd"
echo '<html>bad</html>' > "$TMP/evil/yacd/index.html"
ln -s /etc/passwd "$TMP/evil/yacd/link"
tar czf "$TMP/srv/ui.tar.gz" -C "$TMP/evil" yacd
out="$(U install-url https://example/link.tar.gz)"
case "$out" in *"could not be extracted"*) pass "a dashboard archive with a symlink is refused" ;; *) fail "a dashboard archive with a symlink is refused ($out)" ;; esac
served && pass "the previous dashboard is untouched after the symlink archive" || fail "the previous dashboard is untouched after the symlink archive"

rm -rf "$TMP/evil"; mkdir -p "$TMP/evil/yacd"
echo '<html>bad</html>' > "$TMP/evil/yacd/index.html"
ln "$TMP/evil/yacd/index.html" "$TMP/evil/yacd/copy.html"
tar czf "$TMP/srv/ui.tar.gz" -C "$TMP/evil" yacd
out="$(U install-url https://example/link.tar.gz)"
case "$out" in *"could not be extracted"*) pass "a dashboard archive with a hard link is refused" ;; *) fail "a dashboard archive with a hard link is refused ($out)" ;; esac
served && pass "the previous dashboard is untouched after the hardlink archive" || fail "the previous dashboard is untouched after the hardlink archive"

# BusyBox tar -tv prints hard links with '-' type and ' -> target'
mkdir -p "$TMP/tarwrap"
cat > "$TMP/tarwrap/tar" <<'X'
#!/bin/sh
case " $* " in
	*" -tvzf "*) echo "-rw-r--r-- user/group 10 2024-01-01 00:00 yacd/index.html -> /etc/passwd" ;;
	*" -tzf "*) echo "yacd/index.html" ;;
	*) exit 1 ;;
esac
X
chmod +x "$TMP/tarwrap/tar"
out="$(PATH="$TMP/tarwrap:$PATH" sh "$L/uictl.sh" install-url https://example/link.tar.gz 2>&1)"
case "$out" in *"could not be extracted"*) pass "a BusyBox-style hardlink listing is refused" ;; *) fail "a BusyBox-style hardlink listing is refused ($out)" ;; esac
served && pass "the previous dashboard is untouched after the BusyBox listing" || fail "the previous dashboard is untouched after the BusyBox listing"
rm -rf "$TMP/tarwrap"
cp "$TMP/ui.good" "$TMP/srv/ui.tar.gz"

out="$(U store gz)"
linked && [ -s "$TMP/store/ui.tar.gz" ] && pass "gz: packed on flash, served from RAM" || fail "gz: packed on flash, served from RAM ($out)"
out="$(U store gz)"
case "$out" in *"already kept as 'gz'"*) pass "storing the active mode is a no-op" ;; *) fail "storing the active mode is a no-op ($out)" ;; esac
rm -f "$TMP/store/ui.tar.gz"
out="$(U store gz)"
linked && [ -s "$TMP/store/ui.tar.gz" ] && pass "a missing archive is packed again" || fail "a missing archive is packed again ($out)"
reboot; out="$(U prepare)"
linked && pass "gz: unpacked again after a reboot" || fail "gz: unpacked again after a reboot ($out)"
eq "and still labelled" "yacd" "$(U current)"

out="$(U store ram)"
[ ! -e "$TMP/store/ui.tar.gz" ] && linked && pass "ram: nothing packed on flash" || fail "ram: nothing packed on flash ($out)"
reboot; out="$(U prepare)"
linked && pass "ram: fetched again after a reboot" || fail "ram: fetched again after a reboot ($out)"
reboot; : > "$TMP/down"; out="$(U prepare)"
case "$out" in *"could not download"*) pass "ram: a failed fetch says so" ;; *) fail "ram: a failed fetch says so ($out)" ;; esac
rm -f "$TMP/down"; U prepare >/dev/null

out="$(U store flash)"
[ -d "$UI" ] && [ ! -L "$UI" ] && served && [ ! -e "$RAM" ] && pass "flash: a directory again, RAM emptied" || fail "flash: a directory again, RAM emptied ($out)"

uci set clashwrt.config.ui_store=gz
out="$(U install yacd)"
linked && [ -s "$TMP/store/ui.tar.gz" ] && pass "install straight into gz" || fail "install straight into gz ($out)"
case "$(U status)" in *"store:     gz"*"location:  ram"*) pass "status" ;; *) fail "status" ;; esac
U store flash >/dev/null

mem 131072 90000
out="$(U store ram)"
case "$out" in *"under 256 MB"*) pass "under 256 MB of RAM: refused" ;; *) fail "under 256 MB of RAM: refused ($out)" ;; esac
[ -d "$UI" ] && [ ! -L "$UI" ] && served && pass "and the dashboard stays on flash" || fail "and the dashboard stays on flash"

finish
