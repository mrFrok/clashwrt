#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Removes clashwrt and, unless told otherwise, the mihomo core it installed.
#
#   wget -qO- https://raw.githubusercontent.com/mrFrok/clashwrt/main/uninstall.sh | sh
#
# Order matters here. The firewall rules and policy routes come down first,
# because removing the files that know how to tear them down would strand a
# ruleset that silently keeps intercepting traffic until the next reboot.
#
# Environment:
#   KEEP_CORE=1     leave /usr/bin/mihomo in place
#   KEEP_CONFIG=1   leave /etc/mihomo, /etc/config/clashwrt and ClashWrt's
#                   state files (/etc/clashwrt, DNS backups) in place
#   ASSUME_YES=1    do not ask

# Deliberately no `set -e`. Aborting an uninstall partway is worse than either
# finishing or not starting: it leaves the firewall rules up with the scripts
# that remove them already gone. Every step here is independently safe to fail,
# so each one is allowed to.

MIHOMO_DIR="$(uci -q get clashwrt.config.mihomo_dir 2>/dev/null || echo /etc/mihomo)"

# The directory comes from a free-text setting and is removed with rm -rf, so
# it has to look like a directory of its own: absolute, at least two levels
# deep, no '..', and not one of the system's own.
mihomo_dir_safe() {
	case "$1" in
		/*/*) ;;
		*) return 1 ;;
	esac
	case "$1" in
		*..*|*" "*|/etc|/etc/|/usr|/usr/*|/bin*|/sbin*|/lib*|/proc*|/sys*|/dev*|/rom*|/overlay|/overlay/|/www|/www/|/root|/root/|/tmp|/tmp/|/var|/var/) return 1 ;;
	esac
	[ -d "$1" ] && [ ! -L "$1" ]
}

# Reset the systems that need it and leave nothing of ClashWrt's own state
# behind. Only known state/config filenames are removed; an unknown file in
# /etc/clashwrt keeps the directory, so hand-placed data is not wiped.
clean_clashwrt_state() {
	local d=/etc/clashwrt
	if [ -d "$d" ] && [ ! -L "$d" ]; then
		rm -f "$d"/bypass4.list "$d"/bypass4.stamp \
			"$d"/config4.list "$d"/config4.list.[0-9]* \
			"$d"/config-domains.list "$d"/config-domains.list.[0-9]* \
			"$d"/config.notes "$d"/config.notes.[0-9]* \
			"$d"/config.sig "$d"/config.sig.[0-9]* \
			"$d"/doh4.list "$d"/doh4.list.[0-9]* "$d"/doh4.stamp \
			"$d"/.recs.[0-9]* "$d"/.ips.[0-9]* "$d"/.doms.[0-9]* \
			"$d"/.notes.[0-9]* "$d"/.gap.[0-9]* "$d"/.core.[0-9]* \
			"$d"/.load.[0-9]*
		if [ -d "$d/store" ] && [ ! -L "$d/store" ]; then
			rm -f "$d/store/ui.tar.gz" "$d/store/ui.note" \
				"$d/store/mihomo.gz" "$d/store/mihomo.note" "$d/store/meow.note"
			rmdir "$d/store" 2>/dev/null || true
		fi
		rmdir "$d" 2>/dev/null || true
	fi
	rm -f /etc/clashwrt-dns.bak /etc/clashwrt-ai-dns.list /etc/clashwrt-dns-core.state
}

say()  { echo "==> $*"; }
warn() { echo "[!] $*" >&2; }

[ "$(id -u)" = "0" ] || { echo "run this as root" >&2; exit 1; }

if [ "${ASSUME_YES:-0}" != "1" ]; then
	# The documented way to run this is `wget -qO- .../uninstall.sh | sh`, which
	# makes the script's own text the shell's stdin. A plain `read` there does
	# not reach the user at all -- it hits EOF, the answer comes back empty, and
	# the uninstall always "aborts". So ask on the terminal directly.
	# Test by actually opening it: the device node exists with usable
	# permissions even in a session that has no controlling terminal, so
	# `[ -w /dev/tty ]` says yes and the open then fails.
	if { true > /dev/tty; } 2>/dev/null; then
		{
			printf 'Remove clashwrt'
			[ "${KEEP_CORE:-0}" = "1" ]   || printf ', the mihomo core'
			[ "${KEEP_CONFIG:-0}" = "1" ] || printf ', and %s' "$MIHOMO_DIR"
			printf '? [y/N] '
		} > /dev/tty
		read -r ans < /dev/tty
		case "$ans" in y|Y|yes|YES) ;; *) echo "aborted"; exit 0 ;; esac
	else
		echo "no terminal available to confirm on; re-run with ASSUME_YES=1" >&2
		exit 1
	fi
fi

# --------------------------------------------------------------------------
# stop intercepting first
# --------------------------------------------------------------------------

say "tearing down firewall rules and policy routing"
if [ -x /usr/libexec/clashwrt/fw.sh ]; then
	/usr/libexec/clashwrt/fw.sh flush >/dev/null 2>&1 || true
else
	nft delete table inet clashwrt 2>/dev/null || true
fi

/etc/init.d/clashwrt stop    >/dev/null 2>&1 || true
/etc/init.d/clashwrt disable >/dev/null 2>&1 || true

# --------------------------------------------------------------------------
# fw4 zone
# --------------------------------------------------------------------------
# Left behind, this points at a device that will never exist again, and fw4
# complains on every reload.

say "removing the fw4 zone"
TUN_DEV="$(uci -q get clashwrt.config.tun_device 2>/dev/null || echo clash-tun)"
ZONE_NAME=""
removed=0

# Deleting by index shifts every later index down, so the slot is re-examined
# rather than advanced past after a delete.
i=0
while uci -q get "firewall.@zone[$i]" >/dev/null 2>&1; do
	name="$(uci -q get "firewall.@zone[$i].name" 2>/dev/null)"
	devs="$(uci -q get "firewall.@zone[$i].device" 2>/dev/null)"

	match=0
	case " $devs " in
		*" $TUN_DEV "*) match=1 ;;
	esac
	if [ "$name" = "mihomo" ] || [ "$name" = "clashwrt" ]; then
		match=1
	fi

	if [ "$match" = "1" ]; then
		[ -n "$name" ] && ZONE_NAME="$name"
		uci -q delete "firewall.@zone[$i]"
		removed=1
	else
		i=$((i + 1))
	fi
done

# Forwardings that referenced the zone would otherwise point at a name that no
# longer resolves, which fw4 complains about on every reload.
i=0
while uci -q get "firewall.@forwarding[$i]" >/dev/null 2>&1; do
	src="$(uci -q get "firewall.@forwarding[$i].src" 2>/dev/null)"
	dst="$(uci -q get "firewall.@forwarding[$i].dest" 2>/dev/null)"

	match=0
	for n in mihomo clashwrt $ZONE_NAME; do
		if [ "$src" = "$n" ] || [ "$dst" = "$n" ]; then
			match=1
		fi
	done

	if [ "$match" = "1" ]; then
		uci -q delete "firewall.@forwarding[$i]"
		removed=1
	else
		i=$((i + 1))
	fi
done

if [ "$removed" = "1" ]; then
	uci -q commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
fi

# --------------------------------------------------------------------------
# files
# --------------------------------------------------------------------------

say "removing package files"
rm -rf /usr/libexec/clashwrt
rm -f  /etc/init.d/clashwrt
rm -f  /etc/hotplug.d/net/30-clashwrt
rm -f  /etc/sysctl.d/99-clashwrt.conf
# the file only takes effect at boot; the running value stays until reset
sysctl -w net.ipv4.conf.all.route_localnet=0 >/dev/null 2>&1
sysctl -w net.ipv4.conf.default.route_localnet=0 >/dev/null 2>&1
rm -f  /etc/uci-defaults/99-clashwrt

rm -rf /www/luci-static/resources/view/clashwrt
rm -rf /www/luci-static/resources/clashwrt
rm -rf /usr/share/clashwrt
rm -f  /usr/share/luci/menu.d/luci-app-clashwrt.json
rm -f  /usr/share/rpcd/acl.d/luci-app-clashwrt.json
rm -f  /usr/lib/lua/luci/i18n/clashwrt.*.lmo

rm -f /tmp/clashwrt-staging

# the scheduled list refresh would otherwise keep firing at a missing script
# (sed rather than grep -v, which fails when that was the only line and so
# used to leave it in place)
if [ -f /etc/crontabs/root ]; then
	sed -i '\|/usr/libexec/clashwrt/setctl.sh|d' /etc/crontabs/root
	/etc/init.d/cron restart >/dev/null 2>&1 || true
fi
rm -rf /tmp/clashwrt-update.log /tmp/clashwrt-selfupdate.sh \
	/tmp/clashwrt-selfupdate-run.sh /tmp/clashwrt-selfupdate.*

# --------------------------------------------------------------------------
# core and configuration
# --------------------------------------------------------------------------

if [ "${KEEP_CORE:-0}" != "1" ]; then
	say "removing the mihomo core"
	if [ -f /etc/init.d/mihomo ]; then
		/etc/init.d/mihomo stop    >/dev/null 2>&1 || true
		/etc/init.d/mihomo disable >/dev/null 2>&1 || true
		if grep -q '^# written by clashwrt' /etc/init.d/mihomo ||
			grep -qF 'procd_set_param command "$MIHOMO_BIN" -d "$MIHOMO_DIR"' /etc/init.d/mihomo; then
			rm -f /etc/init.d/mihomo
		else
			warn "keeping your own /etc/init.d/mihomo; remove it by hand if it is no longer needed"
		fi
	fi
	rm -f /usr/bin/mihomo
	# meow-openwrt came as a package, and goes as one
	for p in meow-tiny-upx meow-tiny meow meow-full; do
		if [ -f "/usr/lib/opkg/info/$p.control" ]; then
			opkg remove "$p" >/dev/null 2>&1 || warn "could not remove the $p package"
		elif [ -f "/lib/apk/packages/$p.list" ]; then
			apk del "$p" >/dev/null 2>&1 || warn "could not remove the $p package"
		fi
	done
else
	say "keeping the mihomo core"
fi

if [ "${KEEP_CONFIG:-0}" != "1" ]; then
	if mihomo_dir_safe "$MIHOMO_DIR"; then
		say "removing $MIHOMO_DIR and /etc/config/clashwrt"
		rm -rf "$MIHOMO_DIR"
	else
		warn "not removing '$MIHOMO_DIR': it does not look like mihomo's own directory; remove it by hand if it is"
	fi
	rm -f /etc/config/clashwrt
	say "removing ClashWrt state files"
	clean_clashwrt_state
else
	say "keeping $MIHOMO_DIR, /etc/config/clashwrt and ClashWrt state files"
fi

rm -f /tmp/luci-indexcache* 2>/dev/null || true
/etc/init.d/rpcd restart >/dev/null 2>&1 || true

say "done"
echo
echo "Traffic is no longer intercepted. Verify with:  nft list ruleset | grep clashwrt"
