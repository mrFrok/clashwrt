#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Which core is installed: /usr/bin/mihomo is a link to /usr/bin/meow when
# meow-openwrt's package is live. The CLASHWRT_* overrides exist for tests
# and match the paths used by fw.sh, setctl.sh and updctl.sh. Sourced.
core_is_meow() {
	local bin meow
	bin="${CLASHWRT_CORE_BIN:-${CLASHWRT_BIN_DIR:-/usr/bin}/mihomo}"
	meow="${CLASHWRT_MEOW_BIN:-${CLASHWRT_BIN_DIR:-/usr/bin}/meow}"
	[ -L "$bin" ] && [ "$(readlink "$bin")" = "$meow" ]
}
