#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Guarded access to mihomo's config.yaml for the LuCI pages.
#
# The web UI never writes config.yaml directly. It stages content at a single
# fixed path and asks this script to install it, so the only thing the ACL has
# to grant is "write one file in /tmp" plus "run this script" -- rather than
# write access to arbitrary paths on the router.
#
# A config that fails to parse takes mihomo down on the next restart, and a
# router whose proxy will not start is a router with no internet. So nothing
# is installed before `mihomo -t` has accepted it, and the previous version is
# always kept.
#
# Usage: confctl.sh read|validate|apply|backups|restore <name>|delete-backup <name>|rename-backup <old> <new>
#        confctl.sh check-file /tmp/clashwrt-conf.XXXXXX   (for fw.sh)
#        confctl.sh export|import
#        confctl.sh subfetch <url>   print a subscription, for the wizard to
#                                    read the node names (countries) from

# shellcheck source=/dev/null
. "${CLASHWRT_FUNCTIONS:-/lib/functions.sh}"
# downloads go through the proxy first, as everywhere (net.sh)
if [ -f "$(dirname "$0")/net.sh" ]; then
	# shellcheck source=net.sh
	. "$(dirname "$0")/net.sh"
else
	cw_curl() { curl "$@"; }
fi
# shellcheck source=api.sh
. "$(dirname "$0")/api.sh"

NAME="clashwrt"
STAGING="/tmp/clashwrt-staging"
MAX_BACKUPS=10

config_load clashwrt
config_get MIHOMO_DIR config mihomo_dir /etc/mihomo
config_get API_PORT config api_port 9090

CONF="$MIHOMO_DIR/config.yaml"
BACKUP_DIR="$MIHOMO_DIR/backups"
AUTO_MANIFEST="$BACKUP_DIR/.clashwrt-auto"

die() { echo "ERROR: $*" >&2; exit 1; }

# Validate a candidate without ever putting it where mihomo could load it.
# A config references its rule-set files by relative path, so the probe
# directory mirrors the real one by symlink and only config.yaml is replaced.
validate_file() {
	local candidate="$1" probe

	[ -s "$candidate" ] || { echo "candidate is empty" >&2; return 1; }

	# a fresh directory of its own: a name in /tmp that is merely likely to
	# be unused is one somebody else can create first
	probe="$(mktemp -d /tmp/clashwrt-probe.XXXXXX)" || return 1

	local entry base
	for entry in "$MIHOMO_DIR"/* "$MIHOMO_DIR"/.[!.]*; do
		[ -e "$entry" ] || continue
		base="$(basename "$entry")"
		[ "$base" = "config.yaml" ] && continue
		ln -sf "$entry" "$probe/$base"
	done
	cp "$candidate" "$probe/config.yaml"

	# mihomo rejects absolute paths that fall outside its working directory
	# unless they are whitelisted, and a real config routinely points at one
	# (external-ui, provider paths). Since the probe directory is not the
	# real home, the real home has to be named explicitly or every valid
	# config would fail validation.
	local out rc
	out="$(SAFE_PATHS="$MIHOMO_DIR" mihomo -t -d "$probe" 2>&1)"
	rc=$?
	rm -rf "$probe"

	if [ $rc -ne 0 ]; then
		echo "$out" | clean_validation_error >&2
		return 1
	fi
	return 0
}

# mihomo reports a rejected config as a logfmt line -- a timestamp, a level and
# the real message buried in msg="..." -- followed by a line naming the file it
# tested. Neither shape is worth showing.
#
# The timestamp and level are noise on a one-shot syntax check. The filename is
# worse than noise: it names the probe directory, a temporary copy that this
# function has already deleted by the time anyone reads the message, so it
# sends the reader looking for a file that never existed and was never theirs.
# What locates the mistake is the line number inside msg, and that is what is
# left.
#
# Anything that does not match the expected shape is passed through untouched
# rather than dropped -- a message nobody anticipated is exactly the one worth
# seeing in full.
clean_validation_error() {
	awk '
		/level=(error|fatal)/ {
			if (match($0, /msg="/)) {
				m = substr($0, RSTART + RLENGTH)
				sub(/"[[:space:]]*$/, "", m)
				print m
				seen = 1
				next
			}
		}
		# names the probe copy, which is gone by now
		/test failed$/ { next }
		/^time=.*level=info/ { next }
		{ rest = rest $0 "\n" }
		END { if (!seen) printf "%s", rest }
	' | head -20
}

# Backups ClashWrt creates are tracked by name in .clashwrt-auto: rotation only
# removes names from that manifest, so user-kept backups (including legacy
# config.yaml.bak-* and config-*.yaml not made here) are never deleted
# automatically. The sequence is in the name, independent of uptime and the
# system clock, and is zero-padded so lexical order is creation order across
# reboots.
auto_list() {
	[ -f "$AUTO_MANIFEST" ] || return 0
	local n x
	while IFS= read -r n; do
		case "$n" in
			config-auto-*.yaml)
				x="${n#config-auto-}"; x="${x%.yaml}"
				case "$x" in ''|*[!0-9]*) continue ;; esac
				printf '%s\n' "$n"
				;;
		esac
	done < "$AUTO_MANIFEST"
}

auto_forget() {
	[ -f "$AUTO_MANIFEST" ] || return 0
	grep -Fxv -- "$1" "$AUTO_MANIFEST" > "$AUTO_MANIFEST.tmp" || true
	if [ -s "$AUTO_MANIFEST.tmp" ]; then
		mv -f "$AUTO_MANIFEST.tmp" "$AUTO_MANIFEST"
	else
		rm -f "$AUTO_MANIFEST.tmp" "$AUTO_MANIFEST"
	fi
}

auto_rotate() {
	local names n old
	names="$(auto_list)"
	[ -n "$names" ] || return 0
	n="$(printf '%s\n' "$names" | grep -c .)"
	[ "$n" -gt "$MAX_BACKUPS" ] || return 0
	for old in $(printf '%s\n' "$names" | sort | head -n "$((n - MAX_BACKUPS))"); do
		rm -f "$BACKUP_DIR/$old"
	done
	printf '%s\n' "$names" | sort | tail -n "$MAX_BACKUPS" > "$AUTO_MANIFEST.tmp" &&
		mv -f "$AUTO_MANIFEST.tmp" "$AUTO_MANIFEST"
}

make_auto_backup() {
	local names name num max=0 n
	mkdir -p "$BACKUP_DIR" || return 1
	names="$(auto_list)"
	while IFS= read -r name; do
		[ -n "$name" ] || continue
		num="${name#config-auto-}"; num="${num%.yaml}"
		num="$(printf '%s' "$num" | sed 's/^0*//')"; [ -n "$num" ] || num=0
		[ "$num" -le "$max" ] || max="$num"
	done <<EOF
$names
EOF
	n=$((max + 1))
	while :; do
		name="$(printf 'config-auto-%09d.yaml' "$n")"
		[ -e "$BACKUP_DIR/$name" ] || [ -L "$BACKUP_DIR/$name" ] || break
		n=$((n + 1))
	done
	cp "$CONF" "$BACKUP_DIR/.auto.$$" &&
		mv -f "$BACKUP_DIR/.auto.$$" "$BACKUP_DIR/$name" || {
			rm -f "$BACKUP_DIR/.auto.$$"
			return 1
		}
	{
		[ -n "$names" ] && printf '%s\n' "$names"
		printf '%s\n' "$name"
	} > "$AUTO_MANIFEST.tmp" && mv -f "$AUTO_MANIFEST.tmp" "$AUTO_MANIFEST" || {
		rm -f "$AUTO_MANIFEST.tmp" "$BACKUP_DIR/$name"
		return 1
	}
	auto_rotate
}

do_read() {
	[ -f "$CONF" ] || die "no config at $CONF"
	cat "$CONF"
}

# The staged file is moved out of /tmp before anything looks at it: what is
# validated is then exactly what gets installed, and nobody can swap or
# relink the file in between. A symlink or anything but a plain file is not
# a staged config.
take_staged() {
	local f
	[ -f "$STAGING" ] && [ ! -L "$STAGING" ] || { echo "nothing staged at $STAGING" >&2; return 1; }
	f="$(mktemp /tmp/clashwrt-staged.XXXXXX)" || return 1
	mv -f "$STAGING" "$f" || { rm -f "$f"; return 1; }
	echo "$f"
}

do_validate() {
	[ -f "$STAGING" ] && [ ! -L "$STAGING" ] || die "nothing staged at $STAGING"
	if validate_file "$STAGING"; then
		echo "OK: configuration is valid"
		return 0
	fi
	die "configuration is not valid"
}

do_discard() {
	rm -f "$STAGING"
}

# Asks the running mihomo to load config.yaml again (PUT /configs), with the
# controller address and secret of the file now installed -- which the old
# process still listens on unless this very change moved them, in which case
# the call fails and the caller restarts instead.
api_reload() {
	local base secret
	base="$(api_base_url "$CONF" "$API_PORT")"
	secret="$(api_secret "$CONF")"
	curl -s -o /dev/null -f -m 15 -X PUT \
		${secret:+-H "Authorization: Bearer $secret"} \
		"$base/configs?force=true" -d '{"path":"","payload":""}' 2>/dev/null
}

do_apply() {
	# global, not local: the EXIT trap runs after this function has returned
	STAGED="$(take_staged)" || exit 1
	trap 'rm -f "$STAGED"' EXIT
	validate_file "$STAGED" || die "refusing to install an invalid configuration"

	mkdir -p "$BACKUP_DIR" || die "cannot create $BACKUP_DIR"
	if [ -f "$CONF" ]; then
		make_auto_backup || die "could not back up $CONF; refusing to replace it"
	fi

	# Written beside config.yaml and renamed: an interrupted write leaves the
	# previous config intact instead of a truncated file the core cannot load.
	local tmp="$MIHOMO_DIR/.config.yaml.$$" rc=0
	cp "$STAGED" "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$CONF" || {
		rm -f "$tmp"
		die "could not install $CONF; the previous one is unchanged"
	}
	echo "installed $CONF"
	# with the core capturing by itself (auto_redirect), the new file gets
	# its tun keys before the core reads it
	/usr/libexec/clashwrt/fw.sh core-sync --no-reload >/dev/null 2>&1

	# a new config may name new provider directories
	/usr/libexec/clashwrt/provctl.sh place >/dev/null 2>&1

	if pidof mihomo >/dev/null 2>&1; then
		# Reloaded in place through the API when it can be: connections and
		# the tun device survive, and a sites-only change costs nothing.
		# mihomo recreates the tun only if its own settings changed. A
		# restart is the fallback, for a config whose API moved or vanished.
		if api_reload; then
			echo "mihomo reloaded the configuration"
		elif /etc/init.d/mihomo restart >/dev/null 2>&1; then
			echo "mihomo restarted"
		else
			echo "config.yaml is installed, but mihomo did not restart; check its log and restart it" >&2
			rc=1
		fi
		# the tun device is recreated by that restart, taking its policy
		# route with it; hotplug normally repairs this, but ask explicitly
		# so the answer is already correct by the time the page refreshes
		sleep 2
		/usr/libexec/clashwrt/fw.sh check >/dev/null 2>&1
	fi

	# The bypass set and dnsmasq's domains are read from the config's rules
	# and providers, so they follow it; otherwise they kept the old config's
	# until the next firewall rebuild or the nightly refresh. In the
	# background and after a pause: mihomo fetches new providers just after
	# its reload, and this call should not wait for that.
	if command -v setsid >/dev/null 2>&1; then
		setsid sh -c 'sleep 30; /usr/libexec/clashwrt/setctl.sh load' >/dev/null 2>&1 </dev/null &
	else
		( sleep 30; /usr/libexec/clashwrt/setctl.sh load ) >/dev/null 2>&1 </dev/null &
	fi
	return "$rc"
}

do_backups() {
	[ -d "$BACKUP_DIR" ] || return 0
	ls -1 "$BACKUP_DIR" 2>/dev/null | grep '^config-' | sort -r
}

do_restore() {
	local which="$1"
	[ -n "$which" ] || die "which backup?"
	# the same rule as rename and delete, rather than a looser one of its own
	valid_backup_name "$which" || die "invalid backup name"
	local src="$BACKUP_DIR/$which"
	[ -f "$src" ] && [ ! -L "$src" ] || die "no such backup: $which"
	# staged through a new file of its own rather than the shared name in /tmp
	local tmp
	tmp="$(mktemp /tmp/clashwrt-staged.XXXXXX)" || die "could not create a temporary file"
	cp "$src" "$tmp" || { rm -f "$tmp"; die "could not stage $which"; }
	rm -f "$STAGING"
	mv -f "$tmp" "$STAGING" || { rm -f "$tmp"; die "could not stage $which"; }
	do_apply
}

# Names that rename/delete will touch. A bare file name of the shape the
# backup rotation itself produces (config-*.yaml), from a closed character set:
# no slash, so no path can be smuggled in, and nothing that could be read as an
# option or a hidden file. Anything else is refused before the filesystem is
# looked at.
valid_backup_name() {
	case "$1" in
		*[!A-Za-z0-9._-]*) return 1 ;;
		config-?*.yaml) ;;
		*) return 1 ;;
	esac
	[ "${#1}" -le 100 ]
}

do_delete_backup() {
	local name="$1"
	valid_backup_name "$name" || die "invalid backup name"
	local src="$BACKUP_DIR/$name"
	[ -f "$src" ] && [ ! -L "$src" ] || die "no such backup: $name"
	rm -f "$src" || die "could not delete $name"
	auto_forget "$name"
	echo "deleted $name"
}

do_rename_backup() {
	local old="$1" new="$2"
	valid_backup_name "$old" || die "invalid backup name"
	valid_backup_name "$new" || die "invalid new name (use config-<anything>.yaml, letters, digits, . _ -)"
	[ "$old" != "$new" ] || die "the new name is the same as the old one"
	local src="$BACKUP_DIR/$old" dst="$BACKUP_DIR/$new"
	[ -f "$src" ] && [ ! -L "$src" ] || die "no such backup: $old"
	[ ! -e "$dst" ] && [ ! -L "$dst" ] || die "a backup named $new already exists"
	mv "$src" "$dst" || die "could not rename $old"
	# a renamed backup is the user's now: rotation must not remove it
	auto_forget "$old"
	echo "renamed $old -> $new"
}

# ---------------------------------------------------------------------------
# settings export / import
# ---------------------------------------------------------------------------
#
# One archive with what a person set up: /etc/config/clashwrt, config.yaml
# and the hand-kept rule files. Downloaded lists, providers and backups are
# left out -- they come back by themselves. LuCI fetches and uploads the
# archive at a fixed path, the way its own backup page does.

EXPORT_FILE="/tmp/clashwrt-settings.tar.gz"
IMPORT_FILE="/tmp/clashwrt-settings-restore.tar.gz"

do_export() {
	local dir lists
	config_get lists config list_subdir lst
	case "$lists" in ''|*/*|.*|*..*) lists=lst ;; esac
	dir="$(mktemp -d /tmp/clashwrt-export.XXXXXX)" || die "cannot create a temporary directory"
	mkdir -p "$dir/settings/lists"
	cp /etc/config/clashwrt "$dir/settings/clashwrt.uci" || { rm -rf "$dir"; die "cannot read /etc/config/clashwrt"; }
	[ -f "$CONF" ] && cp "$CONF" "$dir/settings/config.yaml"
	[ -d "$MIHOMO_DIR/$lists" ] && cp -a "$MIHOMO_DIR/$lists/." "$dir/settings/lists/"
	rm -f "$EXPORT_FILE"
	tar -czf "$EXPORT_FILE" -C "$dir" settings || { rm -rf "$dir"; die "could not write the archive"; }
	rm -rf "$dir"
	echo "$EXPORT_FILE"
}

# Unpacked into a private directory, nothing taken from it but the three
# known things, each checked before anything is replaced: the UCI file must
# parse, config.yaml must pass mihomo -t. The current config.yaml is backed
# up by the same apply path as any other change.
do_import() {
	local dir s lists
	[ -f "$IMPORT_FILE" ] && [ ! -L "$IMPORT_FILE" ] || die "nothing uploaded at $IMPORT_FILE"
	dir="$(mktemp -d /tmp/clashwrt-import.XXXXXX)" || die "cannot create a temporary directory"
	trap 'rm -rf "$dir" "$IMPORT_FILE"' EXIT
	tar_safe "$IMPORT_FILE" || die "not a safe ClashWrt settings archive"
	tar -xzf "$IMPORT_FILE" -C "$dir" 2>/dev/null || die "not a ClashWrt settings archive"
	s="$dir/settings"
	[ -f "$s/clashwrt.uci" ] && [ ! -L "$s/clashwrt.uci" ] || die "the archive has no ClashWrt settings"
	mkdir -p "$dir/uci" && cp "$s/clashwrt.uci" "$dir/uci/clashwrt"
	uci -c "$dir/uci" -q show clashwrt >/dev/null 2>&1 || die "the settings in the archive do not parse"

	if [ -f "$s/config.yaml" ] && [ ! -L "$s/config.yaml" ]; then
		validate_file "$s/config.yaml" || die "the config.yaml in the archive is not accepted by mihomo; nothing was changed"
	fi

	# Where the core and the dashboard are kept is not just a setting: the
	# files have to move. So the old values go back into UCI and the scripts
	# that move them are asked to, with their room checks.
	local old_core old_ui new_core new_ui
	old_core="$(uci -q get clashwrt.config.core_store)"
	old_ui="$(uci -q get clashwrt.config.ui_store)"
	cp "$s/clashwrt.uci" /etc/config/clashwrt.new.$$ &&
		chmod 600 /etc/config/clashwrt.new.$$ &&
		mv -f /etc/config/clashwrt.new.$$ /etc/config/clashwrt ||
		{ rm -f /etc/config/clashwrt.new.$$; die "could not write /etc/config/clashwrt"; }
	echo "settings restored"
	new_core="$(uci -q get clashwrt.config.core_store)"
	new_ui="$(uci -q get clashwrt.config.ui_store)"
	if [ "${new_core:-flash}" != "${old_core:-flash}" ] || [ "${new_ui:-flash}" != "${old_ui:-flash}" ]; then
		uci -q set "clashwrt.config.core_store=${old_core:-flash}"
		uci -q set "clashwrt.config.ui_store=${old_ui:-flash}"
		uci -q commit clashwrt
		[ "${new_core:-flash}" != "${old_core:-flash}" ] &&
			{ /usr/libexec/clashwrt/updctl.sh core-store "${new_core:-flash}" || echo "the core stays where it was"; }
		[ "${new_ui:-flash}" != "${old_ui:-flash}" ] &&
			{ /usr/libexec/clashwrt/uictl.sh store "${new_ui:-flash}" || echo "the dashboard stays where it was"; }
	fi
	config_load clashwrt
	config_get lists config list_subdir lst
	if [ -d "$s/lists" ]; then
		case "$lists" in */*|.*|"") lists=lst ;; esac
		mkdir -p "$MIHOMO_DIR/$lists"
		find "$s/lists" -maxdepth 1 -type f | while read -r f; do
			cp "$f" "$MIHOMO_DIR/$lists/"
		done
		echo "rule files restored"
	fi
	local yaml=""
	[ -f "$s/config.yaml" ] && [ ! -L "$s/config.yaml" ] && { cp "$s/config.yaml" "$STAGING"; yaml=1; }
	# done with the archive; do_apply sets a trap of its own
	rm -rf "$dir" "$IMPORT_FILE"
	trap - EXIT
	/etc/init.d/clashwrt reload >/dev/null 2>&1
	[ -n "$yaml" ] && do_apply
	return 0
}

# The wizard cannot fetch a subscription from the browser (another origin),
# so the router does. Only http(s), and the answer is capped: it goes back
# through rpcd to the page. The User-Agent asks for Clash YAML, which names
# the nodes the way mihomo will see them.
do_subfetch() {
	local url="$1"
	case "$url" in
		http://*|https://*) ;;
		*) die "not a subscription URL" ;;
	esac
	case "$url" in *[[:space:]]*) die "not a subscription URL" ;; esac
	[ "${#url}" -le 2048 ] || die "the URL is too long"
	cw_curl -sSL --fail --proto '=http,https' --proto-redir '=http,https' -m 25 \
		--max-filesize 2097152 -A 'clash.meta' "$url" || die "could not download the subscription"
}

case "${1:-}" in
	read)     do_read ;;
	export)   do_export ;;
	import)   do_import ;;
	validate) do_validate ;;
	discard)  do_discard ;;
	apply)    do_apply ;;
	backups)  do_backups ;;
	restore)  do_restore "${2:-}" ;;
	delete-backup) do_delete_backup "${2:-}" ;;
	rename-backup) do_rename_backup "${2:-}" "${3:-}" ;;
	subfetch) do_subfetch "${2:-}" ;;
	# fw.sh's rewrite of the tun keys, tested before it replaces config.yaml;
	# only the temporary files fw.sh makes, never a path of anyone's choosing
	check-file)
		case "${2:-}" in /tmp/clashwrt-conf.*) ;; *) die "not a candidate of fw.sh: ${2:-}" ;; esac
		[ -f "$2" ] && [ ! -L "$2" ] || die "no such file: $2"
		validate_file "$2" || exit 1
		;;
	*) echo "usage: $0 read|validate|discard|apply|backups|restore <name>|delete-backup <name>|rename-backup <old> <new>|export|import|subfetch <url>" >&2; exit 1 ;;
esac
