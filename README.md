<div align="center">

# ClashWrt

**Transparent proxy for OpenWrt, built on [mihomo](https://github.com/MetaCubeX/mihomo)**<br>
LuCI interface · setup wizard · four interception modes · fits small routers

[![Release](https://img.shields.io/github/v/release/mrFrok/clashwrt?style=flat-square&color=2ea44f)](https://github.com/mrFrok/clashwrt/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/mrFrok/clashwrt/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/mrFrok/clashwrt/actions/workflows/ci.yml)
[![OpenWrt](https://img.shields.io/badge/OpenWrt-22.03%2B%20(fw4)-00B5E2?style=flat-square&logo=openwrt&logoColor=white)](https://openwrt.org)
[![License](https://img.shields.io/badge/license-GPL--3.0-blue?style=flat-square)](LICENSE)

**English** · [Русский](README.ru.md)

</div>

```sh
wget -qO- https://raw.githubusercontent.com/mrFrok/clashwrt/main/install.sh | sh
```

An alternative to ssclash, written because transparent proxying fails in ways that are hard to see: the rules look right, the counters go up, and the traffic quietly goes nowhere. ClashWrt makes those failures visible and gives you a mode that works on every kernel.

<p align="center">
<a href="#highlights">Highlights</a> ·
<a href="#requirements">Requirements</a> ·
<a href="#install">Install</a> ·
<a href="#storage-and-memory">Storage and memory</a> ·
<a href="#why-four-modes">Four modes</a> ·
<a href="#using-it">Using it</a> ·
<a href="#configuration">Configuration</a> ·
<a href="#how-it-works">How it works</a> ·
<a href="#troubleshooting">Troubleshooting</a> ·
<a href="#building-from-source">Building</a>
</p>

---

## Highlights

| | |
|---|---|
| 🧭 **Four interception modes** | TPROXY is not usable on every kernel, so there is a working fallback for each combination of what your kernel honours — and a **test that tells you which one to use**. |
| 🪄 **Setup wizard** | Paste a subscription URL or node links, pick DNS and a routing strategy, get a working `config.yaml` with inbounds matched to the mode. |
| 💾 **Fits small routers** | The 55 MB core can be kept **packed on flash** (22 MB) or **only in RAM**; the dashboard too. The installer works out what fits. |
| 🔐 **Checked downloads** | The core and ClashWrt's own updates must match the SHA-256 GitHub lists for them. |
| 🚀 **Kernel bypass** | What goes direct anyway skips mihomo in the kernel, so **flow offloading** and **SQM** work for it. |
| 🛡️ **Leak protection** | IPv6, DNS-over-TLS and DNS-over-HTTPS are refused while the proxy is on. |
| 🤖 **AI in one country** | ChatGPT, Claude, Gemini and others go through the fastest node of one country, and are blocked rather than sent direct when the VPN dies. |
| 🔀 **TCP/UDP split** | UDP through Hysteria2/TUIC, the rest through Reality/VLESS — one button, on any config. |
| 🧯 **Kill switches & watchdog** | Proxy, core or both off in one click; a watchdog goes direct — or blocks — when the VPN dies. |
| 📝 **Editors that validate** | Config and rule lists are checked with `mihomo -t` before anything is installed, with backups. |
| 🌐 **English and Russian** | The whole interface. |

ClashWrt owns the firewall and routing layer only. Your `config.yaml`, your proxies and your rules stay yours: the wizard writes one if you ask it to, the editors validate before touching it, and nothing is rewritten behind your back.

## Requirements

- **OpenWrt 22.03 or newer** with the **fw4/nftables** firewall; `apk` (25.12+) and `opkg` (23.05/24.10) both work. On 21.02 and older (fw3/iptables) the installer refuses rather than installing rules the firewall would silently ignore.
- `nftables`, `ip-full`, `kmod-nft-nat`, `kmod-tun`, `curl` — added by the installer if missing. `kmod-nft-tproxy` only for the TPROXY modes; `socat` only for the TPROXY self-test; `kmod-nft-socket` only for `router_bypass_cgroup`.
- A proxy core, downloaded for your CPU. New installs get **meow-openwrt** where it has a build; **mihomo** remains a supported alternative and is used on platforms meow does not build. mihomo builds cover arm64, armv5/6/7, x86_64, i386, mips/mipsel, mips64/mips64el and riscv64.

**Room.** mihomo itself uses 60–90 MB of RAM while running. Where its 55 MB binary lives is up to you:

| Core kept | Flash | Extra RAM | Needs |
|---|---|---|---|
| on flash | ~60 MB | — | any RAM |
| packed on flash | ~22 MB | ~55 MB | 256 MB RAM or more |
| only in RAM | — | ~55 MB | 256 MB RAM, GitHub reachable at boot |

The installer reads the core's exact unpacked size off the release before downloading it. NAND and NOR flash (UBIFS, JFFS2) compress what they store while `df` counts as if they did not, so there the core is counted at three fifths of its size: about 34 MB for arm64, which is why 36 MB "free" on an AX3000T is enough, as it is for SSClash. If the write still runs out of room, the old core is put back, and with the RAM for it the new one is kept packed or in RAM instead. "256 MB" means a 256 MB router: its MemTotal is lower (an AX3000T shows ~230 MB), so the line is drawn at 192 MB.

A router with 128 MB of RAM *and* little flash cannot run mihomo at all — give it the flash with [extroot](https://openwrt.org/docs/guide-user/additional-software/extroot_configuration) on a USB stick, or use meow-openwrt.

**meow-openwrt is the default for new installs.** [meow-openwrt](https://github.com/mrFrok/meow-openwrt) is a mihomo-compatible core in Rust: the same `config.yaml` and REST API, in a package of about 3.5–8 MB and a few MB of RAM. It has builds for `aarch64_*` (Filogic, Rockchip), ARMv7 — `arm_cortex-a7_neon-vfpv4` (IPQ40xx), `arm_cortex-a15_neon-vfpv4` (IPQ806x), `arm_cortex-a9_vfpv3-d16` (mvebu), `arm_cortex-a9_neon` and `arm_cortex-a9` (BCM53xx, no FPU) — `mipsel_24kc` (MT7621) and `mips_24kc` (ath79). New installs choose `lightweight` there when it fits (otherwise the smaller build that fits); platforms meow does not build use mihomo, and existing installs keep whichever core and profile they already have unless you choose another.

| Build | Protocols | Flash (unpacked) |
|---|---|---|
| `tiny-upx` | same protocols as `tiny`, UPX-packed (smallest; no symbols for `perf`/gdb, some scanners flag it) | ~4 MB |
| `tiny` | Trojan, VLESS (Vision, Reality), Hysteria2 | ~11 MB |
| `lightweight` | tiny plus Shadowsocks, VMess, AnyTLS, ShadowTLS | ~12 MB |
| `full` | every protocol meow has | ~18.5 MB |

`lightweight` covers all protocols the ClashWrt wizard supports except TUIC (VLESS/Reality, Trojan, Hysteria2, Shadowsocks, VMess) plus all ClashWrt interception modes and dashboards; TUIC is not implemented by meow in any profile, so use mihomo for TUIC nodes. `full` adds features ClashWrt does not require: Snell, VLESS encryption, the ECH-TLS tunnel/restls/JLS/kcptun transports, MASQUE, DoH HTTP/2, DoQ/DoH HTTP/3, a TLS API, extra inbounds, and the persistent logbook and traffic ledger. Native ECH in the shared TLS layer works in lightweight on little-endian builds; on big-endian `mips_24kc`, `full` is the `full-be` build and omits the BoringSSL-only extras and MASQUE (ECH, restls, JLS, DoQ/DoH HTTP/3, TLS API, MASQUE and the AnyTLS/VLESS inbound additions). Nodes of a protocol the chosen build lacks load as unavailable; the rest work. ClashWrt installs meow as the release's OpenWrt package (`.apk` on 25.x, `.ipk` before), checked against GitHub's SHA-256, and links `/usr/bin/mihomo` to `/usr/bin/meow`, so the rest of ClashWrt runs it as it runs mihomo. It always stays on flash, and the Go memory ceiling does not apply to it. Switch either way in **Settings → Storage and memory → Proxy core**, in the setup wizard, or:

```sh
/usr/libexec/clashwrt/updctl.sh core-use meow            # lightweight by default
/usr/libexec/clashwrt/updctl.sh core-use meow full       # or tiny-upx, tiny
/usr/libexec/clashwrt/updctl.sh core-use mihomo          # back; the meow package is removed
```

Developed and tested on OpenWrt 25.12 on a BananaPi BPI-R4 (`mediatek/filogic`). The 23.05 and 24.10 feeds and LuCI APIs were checked for compatibility; if something breaks there, please open an issue.

## Install

```sh
wget -qO- https://raw.githubusercontent.com/mrFrok/clashwrt/main/install.sh | sh
```

> [!TIP]
> **Quick start, about three minutes:** run the line above and press Enter at the first question (*quickly, with the recommended answers*). Open the address it prints at the end — the setup wizard — paste your subscription link, press **Next** twice and **Apply and switch on**. The wizard tests the router, applies the config, switches everything on and checks that the VPN answers.

The installer shows the router's RAM and free flash, then asks how to install: **quickly**, taking every recommended answer, or choosing each of these (Enter takes the recommendation, worked out from those numbers). It speaks Russian when LuCI is set to Russian.

1. **Version** — the latest release (checked against its SHA-256) or the development branch.
2. **Which core** — meow-openwrt (lightweight by default) or mihomo, and which meow build. Asked in the quick mode too, when both are possible; existing installs keep their current core unless you pick another, and platforms without a meow build get mihomo. On the command line: `... | CORE_TYPE=meow MEOW_PROFILE=tiny sh` (or `tiny-upx`, `lightweight`, `full`; `CORE_TYPE=mihomo` forces mihomo).
3. **Where to keep the core** — on flash, packed on flash, or only in RAM. Asked in the quick mode too; only what fits is offered, and what is left out says why. To choose it on the command line instead: `wget -qO- https://raw.githubusercontent.com/mrFrok/clashwrt/main/install.sh | CORE_STORE=ram sh` (`flash`, `gz` or `ram`). Not asked for meow, which stays on flash.
4. **Dashboard** — metacubexd, zashboard, Yacd-meta or none, and where to keep it.
5. **dnsmasq-full** — lets the bypass set take your config's domains (mihomo only: meow-openwrt fills the set itself, so it is not asked).

It sums up and asks before changing anything. Then it installs, and stops: **nothing is intercepted until you enable it**, so a bad install cannot take the network down. Re-running upgrades in place and keeps your configuration.

Then open **Services → ClashWrt → Setup wizard** (the Overview leads there too until it has been run). Three steps — your VPN, what goes through it, check and switch on — with the proxy core, DNS, the fastest-node group and the protocol split selected there. On the first run it tests whether this router's kernel honours TPROXY and uses it if so; changing the core in the wizard installs it before the configuration is applied and reports a failed install instead of switching silently.

> [!NOTE]
> The questions are read from the terminal even when the script comes through a pipe. Without a terminal — the **Update** button in LuCI — nothing is asked and the earlier answers are kept. If the CPU cannot be recognised, the installer asks for the mihomo build by name (`uname -m` says `mips` on both endiannesses, so OpenWrt's own `DISTRIB_ARCH` is read first).

### Updating

Overview → Maintenance has a button for each of the two things that update on their own: it shows the installed core version (mihomo or meow-openwrt) against the latest release, and ClashWrt's version against the latest one.

- **Update core** downloads the release for the installed core and this CPU — the meow-openwrt package and profile, or the mihomo build kept where Settings → Storage says — and restarts the daemon if it was running. A failed replacement puts the previous working core back.
- **Update ClashWrt** re-runs the installer, which keeps `/etc/config/clashwrt`, `config.yaml` and the core. Whether the core was on or off at boot is kept too. It runs detached, with the log on the page, because it replaces the LuCI pages and restarts `rpcd` — expect to log in again at the end.

**Every download is checked.** GitHub records a SHA-256 for every file attached to a release. A core whose `.gz` does not match is not installed (`core_verify '0'` allows releases GitHub gives no digest for); a ClashWrt release ships its own tarball and installer, and both must match too. This catches a download corrupted, cut short or swapped on the way — through a proxy node, say. It does not protect against a release that was bad at its source: neither mihomo nor ClashWrt signs its releases. The development branch has nothing to check against and says so.

**Downloads go through the proxy first**, directly only if that fails, so a blocked or throttled GitHub does not stop an update. The wizard's config has a listener for this, `clashwrt-fetch` on `127.0.0.1:7899`, that sends everything to the `Proxy` group whatever the rules say; a hand-written config without it falls back to its own `mixed-port` or `socks-port`. `fetch_via_proxy '0'` fetches directly. The watchdog's checks stay direct on purpose: they test the VPN from outside it.

```sh
/usr/libexec/clashwrt/updctl.sh core-status          # installed vs. latest, and where it is
/usr/libexec/clashwrt/updctl.sh core-install         # latest release
/usr/libexec/clashwrt/updctl.sh core-install v1.19.30
/usr/libexec/clashwrt/updctl.sh self-status
```

<details>
<summary><b>Spare cores</b></summary>

A mihomo binary is ~55 MB, because Go links its whole runtime into the file. Two copies kept by hand before an upgrade are most of a typical overlay — and keeping one is the obvious thing to do, so they accumulate.

Updating the core removes the spares afterwards, once the new one is installed and known good. What it removes is deliberately narrow: a file in `/usr/bin`, named `mihomo`-something, that is not the live `/usr/bin/mihomo`, is not running, and says it is Mihomo when asked. A differently named core next to it — `sing-box`, say — is never touched. Every deletion is printed.

```sh
/usr/libexec/clashwrt/updctl.sh cores        # what is there, and what is live
/usr/libexec/clashwrt/updctl.sh prune-cores  # remove the spares now
KEEP_OLD_CORES=1 ... core-install            # update without removing anything
```

</details>

### Uninstall

```sh
wget -qO- https://raw.githubusercontent.com/mrFrok/clashwrt/main/uninstall.sh | sh

KEEP_CORE=1 sh uninstall.sh        # leave the core installed
KEEP_CONFIG=1 sh uninstall.sh      # leave /etc/mihomo, the UCI config and state
ASSUME_YES=1 sh uninstall.sh       # do not ask
```

It takes the ruleset down *before* deleting the scripts that know how, removes the fw4 zone it created, removes known ClashWrt state files (leaving unknown user files and a custom `/etc/init.d/mihomo` alone) and cleans its `/tmp` update leftovers.

## Storage and memory

**Settings → Storage and memory.** The core and the dashboard are the only big things ClashWrt puts on a router. With meow-openwrt the core is one package on flash; with mihomo (about 60 MB on flash) it can be kept three ways, and the dashboard likewise:

| `core_store` / `ui_store` | On flash | At boot |
|---|---|---|
| `flash` | the binary / the dashboard directory | nothing to do |
| `gz` | the release's own `.gz` (22 MB) / the dashboard archive (2–10 MB) | unpacked into RAM, offline |
| `ram` | a one-line note of the version | downloaded into RAM |

`core_store` applies to mihomo; meow-openwrt is installed as an OpenWrt package and stays on flash.

In the RAM modes `/usr/bin/mihomo` and `/etc/mihomo/ui` become symlinks into `/tmp`, so everything that runs `mihomo` by name still finds it. Moving between modes copies first and deletes last — there is never a moment without a core — and nothing moves into RAM unless there is clearly room: the router has 256 MB or more, free RAM stays above max(32 MB, 15 %), and `/tmp` keeps a quarter free. A packed core is checked against its recorded SHA-256 before every unpack.

> [!WARNING]
> **Only in RAM** means a download at every boot. Until GitHub answers there is no core, and LAN traffic gets whatever **When the VPN fails** says; the download is retried every minute in the background, and mihomo starts as soon as it is there. **Packed on flash** has no such gap and is what the installer recommends when flash is short.

**Memory.** ClashWrt keeps mihomo's footprint down where it can:

- **A soft memory ceiling** for mihomo's Go runtime (`core_mem_limit`): `auto` sets 48 MB under 256 MB of RAM and 96 MB under 512 MB; a number of MB you set also gets `GOGC=50` (on a BPI-R4 a 64 MB ceiling alone kept ~37 MB of anonymous memory, 32 MB with `GOGC=50` ~16 MB), so the collector works harder instead of the heap growing. Nothing is killed past it.
- **No GeoIP database.** Private networks are matched by `IP-CIDR` rules, not `GEOIP,private`, which would make mihomo download an 8 MB `geoip.metadb` — and fail its config check while GitHub is out of reach.
- **Binary rule sets.** The wizard fetches geosite/geoip lists as `.mrs`, a fifth of the YAML's size and loaded without parsing.
- **No process lookups** (`find-process-mode: off`): the processes behind LAN connections are not on the router.
- **Fewer dnsmasq domains.** A name whose parent is also listed is dropped — dnsmasq matches subdomains anyway (−7 % on Re-filter).
- **Providers in RAM**, only while RAM can spare it — see [below](#providers-in-ram).

```sh
/usr/libexec/clashwrt/updctl.sh core-store flash|gz|ram
/usr/libexec/clashwrt/uictl.sh store flash|gz|ram
/usr/libexec/clashwrt/updctl.sh core-where           # where it is, flash and RAM free
```

## Why four modes

Transparent proxying has three usable mechanisms, and none of them works everywhere:

| Mechanism | TCP | UDP | Notes |
|---|:-:|:-:|---|
| **TPROXY** | ✅ | ✅ | The correct one. Keeps the original destination for both protocols without a tun device. Broken on some kernels. |
| **NAT redirect** | ✅ | ❌ | Always works, but there is no `SO_ORIGINAL_DST` for datagrams. |
| **TUN device** | ✅ | ✅ | Works everywhere, but every packet crosses userspace. |

TPROXY being "broken" is not hypothetical. On MediaTek's `mtk-openwrt-feeds` kernel the nft rule matches, the packet is marked and routed to the local table, the counter goes up — and the kernel never hands it to the `IP_TRANSPARENT` socket. Conntrack sits at `SYN_SENT [UNREPLIED]`, the client hangs. The same config works on stock OpenWrt. So the mode is a knob, not an assumption:

| `mode` | TCP path | UDP path | When to use |
|---|---|---|---|
| `tproxy` | TPROXY → `tproxy-port` | TPROXY → `tproxy-port` | Your kernel honours TPROXY. Fastest and most correct. |
| `tproxy_tun` | TPROXY → `tproxy-port` | fwmark → tun | TPROXY works for TCP but not UDP. |
| `tun` | fwmark → tun | fwmark → tun | Works everywhere. Simplest. |
| `redirect_tun` | NAT → `redir-port` | fwmark → tun | TPROXY unusable. TCP stays on the fast in-kernel path. |

Do not guess — press **Test TPROXY support**:

```
tproxy rule matched : 4 packets
socket received     : 0
client result       : rc=000

FAIL -- the rule matches but the socket never receives the connection.
This kernel cannot be used with TPROXY, no matter how it is configured.
Recommended mode: redirect_tun (or tun)
```

In the tun modes the wizard turns on **GSO** for the kernel stacks (`system`, `mixed`): mihomo gets whole 64 KB segments instead of single packets, which is most of what a fast link costs in TUN mode.


### `auto_redirect`: meow-openwrt captures by itself

With the [meow-openwrt](https://github.com/mrFrok/meow-openwrt) core there is a fifth mode, picked by hand: Auto chooses `tproxy` with meow too when the kernel honours it (meow's `tproxy-port` is mihomo's, TCP and UDP), and switching the core keeps the mode; going back to mihomo turns `auto_redirect` into the mode the wizard's test chose. The core's `tun.auto-redirect` installs its own nftables table (`inet meow`) and policy rules; ClashWrt writes the keys into `config.yaml`'s `tun:` block (after a `# ClashWrt:` comment line; everything from it to the end of `tun:` is rewritten) and switches the capture through the API.

What gets captured follows the routing, as the bypass set does in the other modes:

- **proxy except Russia** (`MATCH,<group>`): everything, except `bypass_net` and the address rules and `ipcidr` rule-sets sent `DIRECT` before the first proxying rule (`route-exclude-address`, `route-exclude-address-set`).
- **direct except the lists** (`MATCH,DIRECT`): only what the rules proxy. `route-address-dns: true` makes the core add the addresses of every DNS answer whose name its rules send anywhere but `DIRECT`; address rules and `ipcidr` rule-sets go to `route-address(-set)` for connections without a lookup. Everything else never reaches the core and keeps the kernel's flowtable and hardware offload. For the core to see the lookups, dnsmasq forwards to it alone (`127.0.0.1#1053`, `noresolv`; another general `server=`, such as an AdGuard Home, is left out meanwhile, while servers for one domain stay; to keep AdGuard Home filtering, make it the core's DNS in the wizard, *Local resolver (AdGuard Home etc.)*: dnsmasq → core → AdGuard Home) for as long as the mode is on, and gets its settings back afterwards. A proxying rule that neither can express (a port, `GEOIP`, a classical rule-set, `NOT`) turns the narrowing off and everything is captured; the Overview says why.

`block_dot`/`block_doh` become the core's `block-encrypted-dns` (its own list of resolvers, plus `doh_extra`). The core captures every interface but its own subnets, so `lan_device` and `bypass_src` do not narrow it. `setctl.sh core-routes` prints what the keys come out as, `fw.sh status` shows `core_capture`.

## Using it

Everything is under **Services → ClashWrt**:

| Page | What it is for |
|---|---|
| **Overview** | State at a glance, current node and delay, bypass state, kill switches, Maintenance (status, updates, split, dashboard, backup) |
| **Setup wizard** | Builds a `config.yaml` |
| **Configuration** | Editor, Backups, Rule files |
| **Settings** | Basic, Bypass, Storage and memory, Advanced |
| **Logs** | Live mihomo log and the system log |

### Overview and the kill switches

The Overview refreshes every 5 seconds. Under the status pill it shows the node `Proxy` is using right now — following `Auto` down to the node, with its last delay — and the state of the kernel bypass set. **Open dashboard** passes the API secret to the panel, so a dashboard that has never seen it still connects.

**Proxy** is the switch on display; the others are under **More switches**:

| Switch | When off |
|---|---|
| Proxy | Removes the rules that steer the LAN into mihomo. The router forwards directly, as if ClashWrt were not installed. |
| Core | Stops mihomo and disables it at boot. |
| Everything | Both, in the safe order: rules first when switching off, core first when switching on. |

Switching the core off while the proxy is on asks first, since the LAN would be steered into a core that is not there; switching the proxy on is refused while the core is down.

```sh
/usr/libexec/clashwrt/powerctl.sh status
/usr/libexec/clashwrt/powerctl.sh proxy|core|all on|off
```

### Fail-open watchdog

On by default (Settings → Basic, where it can be switched off). A procd daemon asks mihomo to time a request through the proxy group. After `watchdog_fail` failures in a row (3) it checks that the WAN itself works, and only then **bypasses** the proxy. If the WAN is down too, nothing changes — bypassing would not help. Before a failure counts, it asks mihomo to time the nodes of every `url-test` and `fallback` group again and probes once more: those groups check their nodes only every few minutes, so one dead node would otherwise keep `Auto` on it and look like a dead VPN. In a bypass it does the same at most once a minute, once the hold is over.

A bypass is held for at least `watchdog_hold` seconds (120) and lifted after `watchdog_ok` good probes (3). If it flaps again within 10 minutes the hold doubles, up to `watchdog_hold_max` (900). For `watchdog_grace` seconds after start (90) it only watches, so a slow boot is not mistaken for an outage. Your switch always wins.

**When the VPN fails** (`watchdog_action`) chooses what happens: `direct` (default) lets traffic out past the proxy; `block` is a **kill switch** — LAN traffic to anywhere but the LAN is refused until the path is back, and the Overview says **Blocked** in red.

```sh
/usr/libexec/clashwrt/watchdog.sh status|probe|reset
```

<details>
<summary><b>DNS during a bypass</b></summary>

If the router's dnsmasq forwards to mihomo's DNS port, a bypass takes that forward out of dnsmasq (the original server list is kept in `/etc/clashwrt-dns.bak` and put back afterwards), so the LAN keeps resolving through the normal upstream. If dnsmasq has no other upstream, DNS stays on mihomo and the Overview warns about it. The probe needs mihomo's `external-controller` and a group; leave `watchdog_group` empty for the group named by the config's final `MATCH` rule.

</details>

### Leak protection

While the proxy is on (Settings):

| Option | Default | Refuses |
|---|:-:|---|
| `block_ipv6` | on | LAN IPv6 leaving the LAN. Interception is IPv4 only, so IPv6 would show your real address; devices fall back to IPv4. |
| `block_dot` | on | DNS-over-TLS (port 853), e.g. Android Private DNS. |
| `block_doh` | on | HTTPS to public DoH resolvers ([dibdot's list](https://github.com/dibdot/DoH-IP-blocklists), refreshed daily, plus `doh_extra`). |
| `block_quic` | on | QUIC (UDP/443): browsers fall back to TCP, which the proxy carries more reliably where UDP is throttled. |

All are rejected rather than dropped, so devices fall back at once. **Several LAN networks:** `lan_device` is a list — add `guest`, `iot` or a device name, and each is intercepted and protected.

### Setup wizard

Builds a `config.yaml` from a subscription URL or node links (`vless://`, `vmess://`, `trojan://`, `ss://`, `hysteria2://`, `tuic://`). Choose DNS and a routing strategy — *everything direct except the selected lists*, or *everything through the proxy except Russia* — tick the rule sets, apply. Inbounds always match the interception mode.

Bundled lists: `ru-bundle` and `re:filter` ([legiz-ru](https://github.com/legiz-ru/mihomo-rule-sets)), and per-service sets for YouTube, Telegram, Discord, X, Instagram, ChatGPT and Gemini ([meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat)).

The form opens pre-filled — from the last answers, or read back from the installed `config.yaml`. Node links cannot be recovered from a config, so it warns before dropping inline nodes or replacing a hand-edited file.

**Adding a site.** Type a URL, a hostname or a service name (`youtube`, `claude`, `netflix`, …) and press *Add*: it becomes `DOMAIN-SUFFIX` rules ahead of the lists, sent to the group you pick. Known services expand to their handful of domains, so no big geosite list is loaded for one website. **Add to current config only** inserts just those rules into a hand-written config.

- **DNS.** Quad9 over DoH by default: with `redir-host` mihomo resolves every name itself, and over plain UDP the ISP would see — and could rewrite — each lookup. **Fake-IP** is optional: connections start sooner, but the bypass set is held back. **Russian sites through Yandex DNS** (on by default): the `category-ru` domains are resolved by Yandex over DoH, so they point at nearby CDN nodes rather than the ones closest to a resolver abroad; the set is used for DNS only, never for routing.
- **TUN stack.** `system` (fastest, default), `gvisor` or `mixed` for kernels where it misbehaves, `mips` for slow MIPS routers.
- **Fastest node.** A `url-test` group `Auto` follows the fastest node with a 50 ms tolerance; it is the first member of `Proxy`, which stays a `select` group.
- **AI services in one country** (on by default). ChatGPT, Claude, Gemini, Perplexity and Grok flag or block accounts whose address keeps changing country, which is exactly what `Auto` does. A `url-test` group `AI` picks the fastest node — any protocol, Hysteria2 included, over TCP and UDP, whatever the routing strategy — but only among the nodes of **one country**, so the address may change provider but never country; pin a node in the dashboard to choose it yourself. The services are matched by the small [meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat) sets `openai`, `anthropic`, `google-gemini`, `xai` and `perplexity` (a few hundred bytes each). Nodes in countries the services refuse (Russia, Belarus, China, Hong Kong, Macau, Iran, North Korea, Cuba, Syria) cannot be chosen. The country is read from the flag or name in the node's name: the wizard downloads the subscription on the router, lists the countries it finds and picks the one with most nodes. Only when no node name says a country does `AI` take every node outside those countries. If the watchdog lets traffic go direct, the AI services are **blocked** by name (dnsmasq answers NXDOMAIN) instead of going out from the home address; a device that resolved them shortly before may still reach them until its DNS cache expires. Other sites can be sent to `AI` with *Add a site*.

### TCP/UDP protocol split

Hysteria2 and TUIC carry datagrams natively; Reality, VLESS and Trojan tunnel them over TCP. One button in Maintenance sends UDP to the former and the rest to the latter — on **whatever config is installed**, the wizard's or your own. The file is edited line by line, so comments survive, and validated before it replaces anything.

```yaml
proxy-groups:
  - {name: Proxy,    type: select, use: [sub1], filter: '(?i)(reality|vless|trojan)'}
  - {name: ProxyUDP, type: select, use: [sub1], filter: '(?i)(hysteria|hy2|tuic)'}
rules:
  - AND,((NETWORK,udp),(RULE-SET,ru_bundle)),ProxyUDP
  - RULE-SET,ru_bundle,Proxy
  - MATCH,DIRECT
```

`filter:` is Go's RE2, which has **no lookahead** — write exclusions as positive patterns.

### Kernel bypass set

A set of destinations that skip mihomo, matched in the kernel before any marking. A connection mihomo never touches stays an ordinary routed one, so **flow offloading** can take it over after the first packets and **SQM** sees each device on its own. A `DIRECT` rule inside mihomo is not the same: that connection still ends on the router and is relayed through userspace.

> [!TIP]
> Traffic that goes *through* mihomo can never be offloaded — it is relayed by the CPU. Hardware offloading (e.g. MediaTek PPE) speeds up only what the bypass lets past. The **Flow offloading** switch on the Bypass tab sets fw4's own option and shows whether the flowtable is active in software or hardware. SQM does not work together with hardware offloading.

What skips depends on mihomo's default — read from your config, not guessed:

| mihomo's last rule | meaning | what skips the proxy |
|---|---|---|
| `MATCH,DIRECT` | direct unless a rule says otherwise | everything except the list |
| `MATCH,<group>` | proxied unless a rule says otherwise | the list |

If neither the config nor the wizard's answers say, the list is refused rather than loaded backwards.

**Your own rules go in too** (`bypass_set_from_config`, the default since 1.2.2): `IP-CIDR`, `DOMAIN`, `DOMAIN-SUFFIX` and `RULE-SET` rules, by direction. Domains go through dnsmasq (`nftset=`), which needs **dnsmasq-full** — the installer offers it, so does the Bypass tab. The set is held back by itself — everything then goes to mihomo, which only costs speed — whenever the config proxies something it cannot hold (domains without dnsmasq-full, DNS hijack on, `GEOSITE`, `DOMAIN-KEYWORD`…). The status block says which.

**With meow-openwrt the core fills the set itself** ([`dns.nftset`](https://github.com/mrFrok/meow-openwrt/blob/main/docs/nftset.md)): under "direct except the lists" ClashWrt writes the key into `config.yaml` and points dnsmasq at the core, and meow adds the address of every answer its rules send to a proxy — `GEOSITE`, keyword and rule-set domains included, with no domain list in dnsmasq and no dnsmasq-full. Only a rule no address can stand for (a port, a source) still holds the set back.

### Router's own traffic and explicit bypass rules

Four options are off by default and set in `/etc/config/clashwrt`:

- `router_proxy '1'` sends the router's own TCP and UDP traffic into the tun (filesystem checks, package manager, bots) — useful when the router resolves names through mihomo with fake-ip. It needs a tun mode (`tun`, `tproxy_tun`, `redirect_tun`); `router_bypass_user` (users such as `dnsmasq`, `ntp`) and `router_bypass_cgroup` (procd services such as `tailscale`) keep chosen programs direct. Cgroup matching needs `kmod-nft-socket`; a service not running is skipped. The watchdog calls `fw.sh check` while the remembered cgroup state exists, so a restarted bypassed service gets its rule refreshed.
- `bypass_mark` (mark or `value/mask`), `bypass_dscp` and `bypass_port` (a port, range, or `tcp:`/`udp:` prefix) skip interception for traffic another package or QoS policy marked, or for chosen ports. They run after the DoT/DoH/QUIC rejects, so a bypass cannot let encrypted DNS or QUIC out, and never apply to fake-ip destinations.
- In `auto_redirect` mode the core captures by itself, so `router_proxy` and the `bypass_*` options have no effect there and are logged as ignored.

```sh
/usr/libexec/clashwrt/setctl.sh detect        # the direction, and where it came from
/usr/libexec/clashwrt/setctl.sh status        # list age, what is in the kernel
/usr/libexec/clashwrt/setctl.sh from-config   # what config.yaml adds, and what it could not
/usr/libexec/clashwrt/setctl.sh offload [off|sw|hw]
```

### Providers in RAM

mihomo rewrites its providers on every refresh — tens of MB a day with Re-filter — and on NAND each rewrite is wear. With `providers_in_ram` (on by default) they move to `/tmp` **only while RAM can spare it** (same rules as above, routers under 256 MB never move), and back to flash as soon as that stops holding. A flash copy is kept, so a reboot refills RAM without downloading anything.

### Configuration, backups, logs, dashboard

- **Configuration** edits `config.yaml` with syntax checks, backups and one-click restore; *Rule files* manages the lists file-backed providers point at. Nothing is installed until `mihomo -t` accepts it.
- **Settings backup** (Maintenance) downloads one archive with `/etc/config/clashwrt`, `config.yaml` and your rule files, and restores it — after checking it. Restoring a different storage mode moves the core and the dashboard, with the same room checks.
- **Logs**: mihomo's own log streamed from its API (which rule matched, which node carried it), and the system log around it.
- **Proxies**: the groups of `config.yaml`, the node each one uses and a delay test, right in LuCI — enough to switch nodes on a router with no room for a web dashboard (meow-openwrt tiny on 16 MB of flash). The router asks the core, so its API may listen on `127.0.0.1` only.
- **Web dashboard**: metacubexd, zashboard, Yacd, or any `.tar.gz` with an `index.html`. The API listens on every interface, so every config the wizard writes has a random `secret:` — enter it in the panel. The core's `external-controller` and `secret` in `config.yaml` are the single source of truth for the API address; UCI `api_port` is only the fallback used when the file names no usable endpoint (and the default for configs the wizard generates).

## Configuration

**Services → ClashWrt → Settings**, or `/etc/config/clashwrt` — every option has a safe default and a one-line reason next to it.

```
config clashwrt 'config'
	option enabled '1'            # owned by the Proxy switch on the Overview
	option mode 'redirect_tun'
	option lan_device 'auto'       # or a list: lan, guest, iot …
	option wan_device 'auto'
	option tun_device 'clash-tun'
	option mihomo_dir '/etc/mihomo'
	option self_mark '2'
	option block_ipv6 '1'
	option watchdog '1'
	option core_store 'flash'     # mihomo: flash | gz | ram
	option ui_store 'flash'
	option core_type 'meow'       # meow | mihomo; upgrades without it keep mihomo
	option core_profile 'lightweight'  # lightweight | full | tiny | tiny-upx
	option core_mem_limit 'auto'  # auto | off | MB
	option core_verify '1'
```

`auto` asks netifd which device backs `lan`/`wan`, so renamed bridges, PPPoE and DSA ports work as they are. Listening ports are **read from `config.yaml`**, so the firewall cannot drift from the daemon. The core's `external-controller` and `secret` are read from the same file; `api_port` is only the fallback and the wizard's generation default.

A few engineering options stay out of the LuCI form and are set in `/etc/config/clashwrt`: `extra_ports` (a list of extra local-service ports never intercepted), `bypass_set_max_domains` (the dnsmasq domain cap; by default about one domain per 4 KB of RAM, clamped to 20,000–300,000), `watchdog_url` and `watchdog_ctl_url` (lists of HTTP 204 probe URLs through the proxy and directly out of the WAN), and the firewall marks, routing tables, rule preference, tun wait and `manage_zone` which are in Settings → Advanced.

Your mihomo config needs, depending on mode:

```yaml
routing-mark: 2          # every mode
tproxy-port: 7894        # tproxy, tproxy_tun
redir-port: 7893         # redirect_tun
tun:                     # every mode except plain tproxy
  enable: true
  device: clash-tun
  stack: system
  auto-route: false      # ClashWrt does the routing
  auto-redirect: false
```

**Only the current mode's inbounds stay on.** On Save & Apply ClashWrt comments out the ports the mode does not use (`# ClashWrt-off: redir-port: 7893`, the number kept for later) and sets `tun.enable: false` where no tun is needed, so the core does not hold idle listeners; switching the mode puts them back. mihomo picks this up with a reload, meow-openwrt restarts. A missing port or tun is added with the defaults above. Setting `tproxy_port`/`redir_port` in UCI leaves the file alone.

`routing-mark` matters more than it looks: mihomo tags its own sockets with it and the marking chain returns early on it. Without it, mihomo's connection to your server is intercepted and fed back into mihomo.

## How it works

ClashWrt creates one nftables table, `inet clashwrt`, with a marking chain on `prerouting` and (in `redirect_tun`) a NAT chain ahead of fw4's. It adds `ip rule`s and routing tables 100 (tproxy local delivery) and 151 (tun default route), an fw4 **zone** for the tun device, and `route_localnet=1`. All of it comes down again on `stop`.

<details>
<summary><b>Why a zone rather than an nft rule</b></summary>

Forwarded traffic to and from the tun device is judged by fw4's `forward` chain, `policy drop`. An accept in another table does **not** save the packet: every base chain on a hook is evaluated in priority order, and one chain's accept does not stop a later one from rejecting. The symptom is confusing — your own chain's counter goes up, yet `tcpdump -i <tun>` sees nothing. Declaring a zone in UCI puts the fix inside fw4, which regenerates it on every reload.

</details>

<details>
<summary><b>The stale-route trap</b></summary>

The tun policy route (`default dev clash-tun table 151`) is interface-scoped, so the kernel deletes it whenever the tun device is recreated — on **every mihomo restart**. Nothing reports an error: marked packets fall through to the main table and leave unproxied, which looks exactly like working. A hotplug hook repairs the route the moment the device reappears.

</details>

<details>
<summary><b>Command reference</b></summary>

```sh
/etc/init.d/clashwrt start|stop|reload|status
/usr/libexec/clashwrt/fw.sh status|check|detect|selftest
/usr/libexec/clashwrt/setctl.sh detect|status|from-config|offload
/usr/libexec/clashwrt/powerctl.sh status | proxy|core|all on|off
/usr/libexec/clashwrt/watchdog.sh status|probe|reset
/etc/init.d/mihomo start|stop|restart
/usr/libexec/clashwrt/updctl.sh core-status|core-install [version]|core-store flash|gz|ram|core-where
/usr/libexec/clashwrt/updctl.sh cores|prune-cores|self-status|self-update|log
/usr/libexec/clashwrt/uictl.sh install <name>|store flash|gz|ram|status
```

Stopping mihomo by hand leaves the ruleset up, and in the TPROXY and NAT modes intercepted traffic then fails outright. Use the **Everything** switch (or `powerctl.sh all off`): it takes the rules away first.

</details>

## Troubleshooting

<details>
<summary><b>Everything looks configured, but traffic is not proxied</b></summary>

Test with a real forwarded client, not from the router's shell — the marking chain hooks `prerouting`, which the router's own packets never pass:

```sh
ip netns add test
ip link add veth-c type veth peer name veth-s
ip link set veth-s master br-lan; ip link set veth-s up
ip link set veth-c netns test
ip netns exec test ip addr add 192.168.1.211/24 dev veth-c
ip netns exec test ip link set veth-c up
ip netns exec test ip route add default via 192.168.1.1
ip netns exec test curl -s -o /dev/null -w '%{http_code}\n' https://1.1.1.1/
```

Then see what mihomo did with it, on the Logs page or with `wget -q -O- 'http://127.0.0.1:9090/logs?level=info'`:

```
[TCP] 192.168.1.211:45178 --> 104.21.32.39:443 match RuleSet(refilter_ipsum) using Proxy[XHTTP Reality]
```

> [!IMPORTANT]
> `traceroute` showing real hops means the traffic is **bypassing** the proxy. Genuinely proxied UDP shows `*` — the proxy does not generate ICMP TTL-exceeded.

</details>

<details>
<summary><b>A newly installed dashboard still looks like the old one</b></summary>

Dashboards ship a service worker that keeps serving the old app. ClashWrt replaces it with one that unregisters itself, but an already-registered worker only picks that up on the next navigation: reload the panel tab once.

</details>

<details>
<summary><b>The core is missing after a reboot</b></summary>

With **Only in RAM**, the core is downloaded at boot and retried every minute in the background; `logread | grep clashwrt` shows the attempts. If GitHub is often out of reach from your WAN, switch to **Packed on flash**.

</details>

<details>
<summary><b>"Could not check for updates" / the Update button does nothing (1.4.0, 1.4.1)</b></summary>

Two bugs in those releases, both fixed in 1.4.2:

- **Updating from 1.3.x to 1.4.0 stopped right at the start** and left the router on 1.3.x: the installer ended silently on a setting older routers did not have yet. Press **Update ClashWrt** again — it now gets 1.4.1 or later.
- **After 1.4.0/1.4.1, "could not check for updates"**, and the Update button refuses: the installer recorded the release tarball's address instead of the tag's, and the update check did not recognise it. The button cannot get past this by itself, so once, from the shell, either re-run the installer (Enter answers every question; answer *no* to updating the core if you do not want it):

  ```sh
  sh -c 'wget -qO- https://raw.githubusercontent.com/mrFrok/clashwrt/main/install.sh | sh'
  ```

  or only fix the record, and then press **Update ClashWrt**:

  ```sh
  sh -c "sed -i 's#releases/download/\(v[^/]*\)/clashwrt-v[^/]*\.tar\.gz#archive/refs/tags/\1.tar.gz#' /usr/libexec/clashwrt/.install-info"
  ```

What the last update did is in `/usr/libexec/clashwrt/updctl.sh log`.

</details>

<details>
<summary><b>The system log looks empty / a LuCI button does nothing</b></summary>

`logread` only reads logd's buffer; with rsyslog or syslog-ng the log is in `/var/log/messages` — the Logs page detects this. For a silent button, reproduce what the page does and look for an ACL denial:

```sh
ubus call file exec '{"command":"/usr/libexec/clashwrt/fw.sh","params":["status"]}'
logread | grep rpcd
```

</details>

## Building from source

```sh
echo "src-git clashwrt https://github.com/mrFrok/clashwrt.git" >> feeds.conf.default
./scripts/feeds update clashwrt && ./scripts/feeds install -a -p clashwrt
make package/clashwrt/compile package/luci-app-clashwrt/compile
```

```
clashwrt/                base package — firewall engine, init script, UCI config
  files/usr/libexec/clashwrt/
    fw.sh                the engine: ruleset and policy routing
    setctl.sh            kernel bypass set, DoH list, flow offloading
    updctl.sh            core builds, storage and updates; self-update
    uictl.sh             dashboards and where they are kept
    provctl.sh           providers in RAM
    powerctl.sh          the kill switches
    watchdog.sh          fail-open watchdog (procd daemon)
    confctl.sh           validated config writes, settings backup
    net.sh               downloads through the proxy, SHA-256 checks
luci-app-clashwrt/       LuCI pages (client-side JS), menu, ACL, translations
tests/                   shell and node tests, run in busybox by CI
tools/po2lmo.py          dependency-free .po → .lmo compiler
install.sh · uninstall.sh
```

## Translating

Strings live in `luci-app-clashwrt/po/`. Copy `templates/clashwrt.pot` to `<lang>/clashwrt.po`, translate, and compile with `python3 tools/po2lmo.py <po> <lmo>` — a dependency-free reimplementation of LuCI's `po2lmo`. Compiled `.lmo` files are committed, since the installer runs on routers without Python.

## Credits

- [mihomo](https://github.com/MetaCubeX/mihomo) — the proxy core.
- [ssclash](https://github.com/zerolabnet/ssclash) — the project this one set out to replace.
- [legiz-ru/mihomo-rule-sets](https://github.com/legiz-ru/mihomo-rule-sets), [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat), [dibdot/DoH-IP-blocklists](https://github.com/dibdot/DoH-IP-blocklists) — the lists.

## License

[GPL-3.0-or-later](LICENSE).
