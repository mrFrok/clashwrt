#!/bin/sh
# fw.sh: what apply_nft hands to nft -f, line by line.
T="$(cd "$(dirname "$0")" && pwd)"
. "$T/lib.sh"
FWSH="$T/../clashwrt/files/usr/libexec/clashwrt/fw.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin"
# nft: lists nothing, keeps a copy of every script it is handed
cat > "$TMP/bin/nft" <<'X'
#!/bin/sh
[ "$1" = -f ] && cp "$2" "$NFT_BATCH_COPY"
[ "$1 $2" = "list tables" ] && printf 'table inet clashwrt\ntable inet meow\n'
exit 0
X
chmod +x "$TMP/bin/nft"
export PATH="$TMP/bin:$PATH" NFT_BATCH_COPY="$TMP/batch" CLASHWRT_TEST=1 \
	CLASHWRT_FUNCTIONS="$T/shim/functions.sh" CLASHWRT_NETWORK="$T/shim/network.sh" \
	CLASHWRT_LIBEXEC="$T/../clashwrt/files/usr/libexec/clashwrt" \
	CLASHWRT_RUNDIR="$TMP/run"
mkdir -p "$TMP/run"

# shellcheck source=/dev/null
. "$FWSH"
log() { printf '%s\n' "$*" >> "$TMP/log"; }

TABLE="inet clashwrt"; self_mark=2; lan_device=br-lan; set_mode=off; mode=tun
resolve_devices
dns_port=1053; api_port=9090; mark_tproxy=1; mark_tun=3

block_ipv6=1
apply_nft
grep -q 'add chain inet clashwrt leak6 { type filter hook forward' "$TMP/batch" &&
	pass "IPv6 leak chain on the forward hook" || fail "IPv6 leak chain on the forward hook"
grep -q 'iifname { "br-lan" } meta nfproto ipv6 oifname != { "br-lan" } reject' "$TMP/batch" &&
	pass "LAN IPv6 leaving the LAN is rejected" || fail "LAN IPv6 leaving the LAN is rejected"

block_ipv6=0
apply_nft
grep -q leak6 "$TMP/batch" && fail "block_ipv6 off: no chain" || pass "block_ipv6 off: no chain"

block_ipv6=0; block_dot=1; block_doh=1
apply_nft
grep -q 'th dport 853 reject' "$TMP/batch" && pass "DoT rejected" || fail "DoT rejected"
grep -q 'ip daddr @doh4 meta l4proto { tcp, udp } th dport 443 reject' "$TMP/batch" && pass "DoH resolvers rejected" || fail "DoH resolvers rejected"
grep -q 'add set inet clashwrt doh4 ' "$TMP/batch" && pass "doh4 set declared" || fail "doh4 set declared"
block_dot=0; block_doh=0
apply_nft
grep -q 'dport 853\|@doh4 ' "$TMP/batch" && fail "both off: no rules" || pass "both off: no rules"

# several LAN interfaces, by device or by network name
network_get_device() { case "$2" in guest) eval "$1=br-guest" ;; *) return 1 ;; esac; }
lan_device="br-lan guest br-lan iot0"; resolve_devices
eq "devices resolved, deduplicated, in order" "br-lan br-guest iot0" "$lan_devices"
eq "the first stays lan_device" "br-lan" "$lan_device"
apply_nft
grep -q 'mangle iifname != { "br-lan", "br-guest", "iot0" } return' "$TMP/batch" &&
	pass "every LAN is intercepted" || fail "every LAN is intercepted"

# replies to connections that came in from outside, and the router itself
lan_device=br-lan; resolve_devices; mode=tun
apply_nft
grep -q "mangle ct direction reply ct status dnat return" "$TMP/batch" && pass "replies of port-forwarded connections are not steered" || fail "replies of port-forwarded connections are not steered"
grep -q "mangle fib daddr type { local, broadcast, anycast, multicast } return" "$TMP/batch" && pass "the router's own addresses are not steered" || fail "the router's own addresses are not steered"

# marks and DSCP classes that stay out of the proxy
MIHOMO_CONF="$TMP/config.yaml"
printf "dns:\n  enable: true\n" > "$MIHOMO_CONF"
bypass_mark="0x08000000/0x08000000 7"; bypass_dscp="4 8"
apply_nft
grep -q "mangle meta mark and 0x08000000 == 0x08000000 return" "$TMP/batch" && pass "bypass_mark with a mask" || fail "bypass_mark with a mask"
grep -q "mangle meta mark 7 return" "$TMP/batch" && pass "bypass_mark, a plain value" || fail "bypass_mark, a plain value"
grep -q "mangle ip dscp { 4,8 } return" "$TMP/batch" && pass "bypass_dscp" || fail "bypass_dscp"
printf "dns:\n  enable: true\n  enhanced-mode: fake-ip\n  fake-ip-range: 198.18.0.1/16\n" > "$MIHOMO_CONF"
eq "fake-ip range as a network" "198.18.0.0/16" "$(fake_ip_net)"
apply_nft
grep -q "mangle ip dscp { 4,8 } ip daddr != 198.18.0.0/16 return" "$TMP/batch" && pass "a fake-ip address is never bypassed by DSCP" || fail "a fake-ip address is never bypassed by DSCP"
printf "dns:\n  enhanced-mode: fake-ip\n  fake-ip-range: 10.200.3.9/20\n" > "$MIHOMO_CONF"
eq "fake-ip range, an odd prefix" "10.200.0.0/20" "$(fake_ip_net)"
printf "dns:\n  enhanced-mode: redir-host\n" > "$MIHOMO_CONF"
eq "no fake-ip, no range" "" "$(fake_ip_net)"
bypass_mark=""; bypass_dscp=""; bypass_port=""
apply_nft
grep -q "dscp\|meta mark and" "$TMP/batch" && fail "none set: no rules" || pass "none set: no rules"

# ports that go direct, for both protocols or one
bypass_port="3389 udp:53 tcp:5000-5100"
apply_nft
grep -q "mangle tcp dport { 3389,5000-5100 } return" "$TMP/batch" && pass "bypass_port, TCP" || fail "bypass_port, TCP"
grep -q "mangle udp dport { 3389,53 } return" "$TMP/batch" && pass "bypass_port, UDP" || fail "bypass_port, UDP"
printf "dns:\n  enhanced-mode: fake-ip\n" > "$MIHOMO_CONF"
apply_nft
grep -q "mangle tcp dport { 3389,5000-5100 } ip daddr != 198.18.0.0/16 return" "$TMP/batch" && pass "bypass_port leaves fake-ip addresses to the proxy" || fail "bypass_port leaves fake-ip addresses to the proxy"
bypass_port=""
apply_nft
grep -q 'add chain inet clashwrt mangle { type filter hook prerouting priority mangle + 1 ; }' "$TMP/batch" && pass "mangle chain runs after fw4's same-priority marks" || fail "mangle chain runs after fw4's same-priority marks"

# leak protections reject before the explicit bypass rules
printf "dns:\n  enhanced-mode: redir-host\n" > "$MIHOMO_CONF"
block_dot=1; block_doh=1; block_quic=1
bypass_mark="7"; bypass_dscp="4"; bypass_port="853 udp:443 22"
apply_nft
line_of() { awk -v s="$1" 'index($0, s) { print NR; exit }' "$TMP/batch"; }
dot="$(line_of 'th dport 853 reject')"
doh="$(line_of '@doh4 meta l4proto { tcp, udp } th dport 443 reject')"
quic="$(line_of 'meta l4proto udp udp dport 443 reject')"
bm="$(line_of 'mangle meta mark 7 return')"
bd="$(line_of 'mangle ip dscp { 4 } return')"
bp="$(line_of 'mangle udp dport { 853,443,22 } return')"
[ -n "$dot" ] && [ -n "$doh" ] && [ -n "$quic" ] && [ -n "$bm" ] && [ -n "$bd" ] && [ -n "$bp" ] &&
	[ "$dot" -lt "$bm" ] && [ "$doh" -lt "$bm" ] && [ "$quic" -lt "$bm" ] &&
	[ "$dot" -lt "$bd" ] && [ "$quic" -lt "$bp" ] &&
	pass "bypass_* comes after the DNS/QUIC rejects" || fail "bypass_* comes after the DNS/QUIC rejects ($dot $doh $quic $bm $bd $bp)"
block_dot=0; block_doh=0; block_quic=0; bypass_mark=""; bypass_dscp=""; bypass_port=""

# the router's own traffic
router_proxy=0
apply_nft
grep -q "clashwrt router" "$TMP/batch" && fail "router_proxy off: no chain" || pass "router_proxy off: no chain"
router_proxy=1; mode=tproxy; tproxy_port=7894
apply_nft
grep -q "clashwrt router" "$TMP/batch" && fail "router_proxy without a tun: no chain" || pass "router_proxy without a tun: no chain"
mode=tun
mkdir -p "$TMP/cg/services/tailscale" "$TMP/cg/services/mihomo"
printf "root:x:0:0:root:/root:/bin/ash\ndnsmasq:x:453:453:dnsmasq:/var/run/dnsmasq:/bin/false\n" > "$TMP/passwd"
CGROUP_ROOT="$TMP/cg"; CLASHWRT_PASSWD="$TMP/passwd"
# without the kernel module for it, no cgroup rule at all (nft would refuse the lot)
SYSMODULE="$TMP/nomodules"; modprobe() { return 1; }
router_bypass_cgroup="tailscale"
apply_nft
grep -q "cgroupv2" "$TMP/batch" && fail "no nft_socket: cgroups are left out" || pass "no nft_socket: cgroups are left out"
grep -qx "add rule inet clashwrt router meta mark set 3" "$TMP/batch" && pass "no nft_socket: the rest is still built" || fail "no nft_socket: the rest is still built"
[ ! -e "$RUNDIR/router-cgroups" ] && pass "no nft_socket: no cgroup state to watch" || fail "no nft_socket: no cgroup state to watch"
mkdir -p "$TMP/sysmod/nft_socket"; SYSMODULE="$TMP/sysmod"
# no service cgroup exists yet: remember an empty state so a service starting
# later is noticed by do_check and the watchdog
mkdir -p "$TMP/emptycg"; CGROUP_ROOT="$TMP/emptycg"; router_bypass_cgroup="tailscale"
apply_nft
[ -e "$RUNDIR/router-cgroups" ] && [ ! -s "$RUNDIR/router-cgroups" ] &&
	pass "nft_socket with no service cgroup yet: an empty state is remembered" ||
	fail "nft_socket with no service cgroup yet: an empty state is remembered"
mkdir -p "$TMP/emptycg/services/tailscale"
[ "$(router_cgroup_state)" != "$(cat "$RUNDIR/router-cgroups")" ] &&
	pass "a service starting later is noticed" || fail "a service starting later is noticed"
CGROUP_ROOT="$TMP/cg"
router_bypass_user="dnsmasq 123 nosuchuser d.smasq"; router_bypass_cgroup="/services/tailscale/ notrunning mihomo"
bypass_net="10.0.0.0/8 192.168.0.0/16"
apply_nft
grep -q "add chain inet clashwrt router { type route hook output priority mangle + 1 ; }" "$TMP/batch" && pass "router chain on the output hook, type route" || fail "router chain on the output hook, type route"
grep -q "router meta mark 2 return" "$TMP/batch" && pass "mihomo's own sockets are left alone" || fail "mihomo's own sockets are left alone"
grep -q "router ip daddr { 10.0.0.0/8,192.168.0.0/16 } return" "$TMP/batch" && pass "bypass_net applies to the router" || fail "bypass_net applies to the router"
grep -q "router meta skuid { 453,123 } return" "$TMP/batch" && pass "users by name and by number, unknown ones dropped" || fail "users by name and by number, unknown ones dropped"
grep -q "router socket cgroupv2 level 2 \"services/tailscale\" return" "$TMP/batch" && pass "a running service is bypassed" || fail "a running service is bypassed"
grep -q "notrunning" "$TMP/batch" && fail "a service without a cgroup is skipped" || pass "a service without a cgroup is skipped"
eq "mihomo is listed once even if configured" "1" "$(grep -c 'router socket cgroupv2 level 2 "services/mihomo" return' "$TMP/batch")"
grep -qx "add rule inet clashwrt router meta mark set 3" "$TMP/batch" && pass "what is left goes to the tun" || fail "what is left goes to the tun"
grep -q "router udp sport 68 udp dport 67 return" "$TMP/batch" && pass "the router DHCP client is left alone" || fail "the router DHCP client is left alone"
RUNDIR="$TMP/run"; mkdir -p "$RUNDIR" "$TMP/cg/services/mihomo"
apply_nft
grep -q "router socket cgroupv2 level 2 \"services/mihomo\" return" "$TMP/batch" && pass "the core service is left alone as well" || fail "the core service is left alone as well"
eq "the services found are remembered" "$(router_cgroup_state)" "$(cat "$RUNDIR/router-cgroups")"
rmdir "$TMP/cg/services/tailscale"; mkdir "$TMP/cg/services/other" "$TMP/cg/services/tailscale"
[ "$(router_cgroup_state)" != "$(cat "$RUNDIR/router-cgroups")" ] && pass "a restarted service is noticed" || fail "a restarted service is noticed"
printf "dns:\n  enhanced-mode: fake-ip\n  fake-ip-range: 198.018.0.1/16\n" > "$MIHOMO_CONF"
eq "fake-ip range with a leading zero" "198.18.0.0/16" "$(fake_ip_net)"
printf "dns:\n  enhanced-mode: fake-ip\n  fake-ip-range: 10.1.2.3/32\n" > "$MIHOMO_CONF"
eq "fake-ip range /32" "10.1.2.3/32" "$(fake_ip_net)"
printf "dns:\n  enhanced-mode: fake-ip\n  fake-ip-range: 10.1.2.3/0\n" > "$MIHOMO_CONF"
eq "fake-ip range /0" "0.0.0.0/0" "$(fake_ip_net)"
printf "dns:\n  enhanced-mode: redir-host\n" > "$MIHOMO_CONF"

# the API endpoint follows config.yaml, not UCI api_port
printf "external-controller: 0.0.0.0:9111 # custom\nsecret: 'top secret'\nmode: rule\n" > "$MIHOMO_CONF"
api_port=9090; tproxy_port=""; redir_port=""
resolve_ports
eq "resolve_ports takes the API port from config.yaml" "9111" "$api_port"
apply_nft
grep -q 'tcp dport { 1053,9111 } return' "$TMP/batch" && pass "the firewall excludes the config's API port" || fail "the firewall excludes the config's API port"
curl() { printf '%s\n' "$*" > "$TMP/curl.args"; }
core_api PATCH /configs '{"tun":{"enable":true}}'
grep -q 'http://127.0.0.1:9111/configs' "$TMP/curl.args" && pass "core_api uses the config endpoint" || fail "core_api uses the config endpoint ($(cat "$TMP/curl.args"))"
grep -q 'Authorization: Bearer top secret' "$TMP/curl.args" && pass "core_api sends the config secret" || fail "core_api sends the config secret"
unset -f curl
api_port=9090
printf "dns:\n  enhanced-mode: redir-host\n" > "$MIHOMO_CONF"

# auto_redirect: no router chain, and the cgroup state from before is dropped
: > "$RUNDIR/router-cgroups"; : > "$TMP/log"
bypass_port="22"
apply_nft_core
[ ! -e "$RUNDIR/router-cgroups" ] && pass "auto_redirect drops stale router-cgroups state" || fail "auto_redirect drops stale router-cgroups state"
grep -q "bypass_mark/bypass_dscp/bypass_port do nothing in mode auto_redirect" "$TMP/log" && pass "auto_redirect logs ignored bypass options" || fail "auto_redirect logs ignored bypass options"
bypass_port=""
router_proxy=0; router_bypass_user=""; router_bypass_cgroup=""; tproxy_port=""
bypass_net="0.0.0.0/8 10.0.0.0/8 127.0.0.0/8 192.168.0.0/16"

# kill switch: the LAN cut off from everything but the LAN
lan_device=br-lan; resolve_devices
apply_block
grep -q 'add chain inet clashwrt killswitch { type filter hook forward' "$TMP/batch" &&
	pass "kill switch on the forward hook" || fail "kill switch on the forward hook"
grep -q 'iifname { "br-lan" } oifname != { "br-lan" } reject' "$TMP/batch" &&
	pass "LAN to anywhere else is rejected" || fail "LAN to anywhere else is rejected"
grep -q 'mangle\|tproxy' "$TMP/batch" && fail "nothing is steered meanwhile" || pass "nothing is steered meanwhile"

# the flag says which action is active; an old empty flag means direct
RUNDIR="$TMP"; FLAG="$TMP/autobypass"
rm -f "$FLAG"; flag_action >/dev/null && fail "no flag, no action" || pass "no flag, no action"
: > "$FLAG"; eq "an empty flag is direct" "direct" "$(flag_action)"
echo block > "$FLAG"; eq "block" "block" "$(flag_action)"

finish
