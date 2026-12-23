/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Small shared pieces of the LuCI pages: runtime paths and version, the
 * result banner, restarting the core, and the proxy-group picker used by the
 * add-site controls. Page-specific layout and lifecycles stay in the pages.
 */
'use strict';
'require baseclass';
'require fs';
'require dom';
'require clashwrt.generator as gen';
'require clashwrt.power as power';

var STAGING = '/tmp/clashwrt-staging';
var CONFCTL = '/usr/libexec/clashwrt/confctl.sh';
var SETCTL = '/usr/libexec/clashwrt/setctl.sh';
var UPDCTL = '/usr/libexec/clashwrt/updctl.sh';
var UICTL = '/usr/libexec/clashwrt/uictl.sh';
var FW = '/usr/libexec/clashwrt/fw.sh';
var LOGCTL = '/usr/libexec/clashwrt/logctl.sh';
var FILECTL = '/usr/libexec/clashwrt/filectl.sh';
var APICTL = '/usr/libexec/clashwrt/apictl.sh';
var PROVCTL = '/usr/libexec/clashwrt/provctl.sh';
var UI_VERSION = '1.10.0';

function say(node, ok, text) {
	if (!text && ok) {
		dom.content(node, '');
		return;
	}
	dom.content(node, E('div', {
		'class': ok ? 'alert-message success' : 'alert-message warning',
		'style': 'white-space:pre-wrap;margin:8px 0 0 0'
	}, [ text || _('No output.') ]));
}

/* Restart the core and resolve {ok, text}; transport errors are folded into
 * the same shape so callers have one path. */
function restartCore() {
	return fs.exec('/etc/init.d/mihomo', ['restart']).then(function (res) {
		var text = ((res.stdout || '') + (res.stderr || '')).trim();
		return { ok: res.code === 0, text: text || (res.code === 0 ? _('mihomo restarted.') : _('No output.')) };
	}).catch(function (e) {
		return { ok: false, text: power.describe(e) };
	});
}

/* Fill a group picker with Proxy, DIRECT and the groups parsed from text,
 * keeping `keep` selected when it still exists. */
function fillSiteGroups(select, text, keep) {
	var names = ['Proxy', 'DIRECT'];
	try {
		gen.parseConfig(text || '').groups.forEach(function (n) {
			if (n !== gen.UDP_GROUP && n !== gen.AUTO_UDP_GROUP && names.indexOf(n) < 0)
				names.push(n);
		});
	} catch (e) { /* keep the two that always exist */ }
	dom.content(select, names.map(function (n) {
		return E('option', { 'value': n, 'selected': n === keep ? '' : null }, [ n ]);
	}));
	return names;
}

return baseclass.extend({
	STAGING: STAGING,
	CONFCTL: CONFCTL,
	SETCTL: SETCTL,
	UPDCTL: UPDCTL,
	UICTL: UICTL,
	FW: FW,
	LOGCTL: LOGCTL,
	FILECTL: FILECTL,
	APICTL: APICTL,
	PROVCTL: PROVCTL,
	UI_VERSION: UI_VERSION,
	say: say,
	restartCore: restartCore,
	fillSiteGroups: fillSiteGroups
});
