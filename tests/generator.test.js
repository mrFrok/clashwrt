'use strict';
var assert = require('assert');
var gen = require('./loadjs').gen();

var n = 0;
function t(name, fn) { fn(); n++; console.log('ok - ' + name); }

var BASE = [
	'proxy-groups:',
	'  - name: Proxy',
	'    type: select',
	'    use:',
	'      - sub1',
	'  - name: Auto Select',
	'    type: url-test',
	'    proxies:',
	'      - n1',
	'  - { name: "HK Fast", type: select, proxies: [a, b] }',
	"  - {name: 'It''s mine', type: select}",
	'  - name: "Quoted: yes" # comment',
	'    type: select',
	'  - { name: Flow Plain, type: select }',
	'rules:',
	'  - DOMAIN-SUFFIX,local,DIRECT',
	'  - RULE-SET,ru,DIRECT',
	'  - MATCH,Proxy',
	''
].join('\n');

t('groupNames reads multiword, quoted and flow names', function () {
	assert.deepStrictEqual(gen.groupNames(BASE.split('\n')),
		['Proxy', 'Auto Select', 'HK Fast', "It's mine", 'Quoted: yes', 'Flow Plain']);
});

t('groupNames with CRLF line endings', function () {
	assert.deepStrictEqual(gen.groupNames(BASE.replace(/\n/g, '\r\n').split('\n')).slice(0, 2),
		['Proxy', 'Auto Select']);
});

t('addSiteRules targets a multiword group', function () {
	var out = gen.addSiteRules(BASE, ['example.com'], { group: 'Auto Select' });
	assert.ok(out.indexOf('  - DOMAIN-SUFFIX,example.com,Auto Select\n') >= 0);
	assert.ok(out.indexOf('example.com') < out.indexOf('RULE-SET,ru,DIRECT'));
});

t('addSiteRules rejects an unknown group and an unusable one', function () {
	assert.throws(function () { gen.addSiteRules(BASE, ['example.com'], { group: 'Auto' }); }, /no proxy-group/);
	assert.throws(function () { gen.addSiteRules(BASE, ['example.com'], { group: 'a,b' }); }, /cannot be used/);
});

t('addSiteRules rejects a bad domain', function () {
	assert.throws(function () { gen.addSiteRules(BASE, ['bad host'], { group: 'Proxy' }); }, /not a valid domain/);
	assert.throws(function () { gen.addSiteRules(BASE, ['x\n  - MATCH,DIRECT'], { group: 'Proxy' }); }, /not a valid domain/);
});

t('addSiteRules is idempotent', function () {
	var once = gen.addSiteRules(BASE, ['example.com'], { group: 'Proxy' });
	assert.strictEqual(gen.addSiteRules(once, ['example.com'], { group: 'Proxy' }), once);
});

t('addSiteRules brings Telegram\'s data-centre addresses along', function () {
	var out = gen.addSiteRules(BASE, gen.siteDomains('telegram'), { group: 'Proxy' });
	assert.ok(out.indexOf('  - DOMAIN-SUFFIX,telegram.org,Proxy\n') >= 0);
	assert.ok(out.indexOf('  - IP-CIDR,149.154.160.0/20,Proxy,no-resolve\n') >= 0);
	assert.ok(out.indexOf('  - IP-CIDR6,2001:67c:4e8::/48,Proxy,no-resolve\n') >= 0);
	assert.ok(out.indexOf('149.154.160.0/20') < out.indexOf('RULE-SET,ru,DIRECT'));
	assert.strictEqual(gen.addSiteRules(out, gen.siteDomains('t.me'), { group: 'Proxy' }), out);
	/* a site with no addresses brings none */
	assert.strictEqual(gen.addSiteRules(BASE, ['example.com'], { group: 'Proxy' }).indexOf('IP-CIDR'), -1);
});

t('generate sends the fetch listener to Proxy by rule, first', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' });
	assert.ok(/\nrules:\n  - IN-NAME,clashwrt-fetch,Proxy\n/.test(y));
	assert.ok(y.indexOf('  - name: clashwrt-fetch') >= 0);
});

t('generate emits Telegram\'s addresses with its suffixes', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list',
		extraDomains: gen.siteDomains('telegram'), extraGroup: 'Proxy' });
	assert.ok(y.indexOf('  - IP-CIDR,91.108.56.0/22,Proxy,no-resolve\n') >= 0);
	assert.ok(y.indexOf('  - DOMAIN-SUFFIX,telegram.org,Proxy') < y.indexOf('IP-CIDR,91.108.56.0/22'));
});

t('parseConfig ignores DOMAIN-SUFFIX,local,DIRECT', function () {
	var c = gen.parseConfig(BASE);
	assert.strictEqual(c.extraGroup, 'Proxy');
	assert.deepStrictEqual(c.extraDomains, []);
});

t('parseConfig picks the first rule that names a proxy-group', function () {
	var txt = BASE.replace('  - RULE-SET,ru,DIRECT',
		'  - DOMAIN-SUFFIX,corp.lan,DIRECT\n  - DOMAIN-SUFFIX,Example.com,Auto Select\n  - DOMAIN-SUFFIX,other.org,Proxy\n  - RULE-SET,ru,DIRECT');
	var c = gen.parseConfig(txt);
	assert.strictEqual(c.extraGroup, 'Auto Select');
	assert.deepStrictEqual(c.extraDomains, ['example.com']);
	assert.ok(c.groups.indexOf('Auto Select') >= 0);
});

t('siteDomains keeps an unlisted host as typed', function () {
	assert.deepStrictEqual(gen.siteDomains('https://foo.github.io/x'), ['foo.github.io']);
	assert.deepStrictEqual(gen.siteDomains('news.bbc.co.uk'), ['news.bbc.co.uk']);
	assert.deepStrictEqual(gen.siteDomains('www.example.com'), ['example.com']);
});

t('siteDomains expands presets and rejects junk', function () {
	assert.ok(gen.siteDomains('youtube').length > 1);
	assert.ok(gen.siteDomains('https://music.youtube.com/watch').indexOf('youtube.com') >= 0);
	['', 'a b', '1.2.3.4', '[::1]', 'localhost', '<script>', 'http://'].forEach(function (x) {
		assert.deepStrictEqual(gen.siteDomains(x), [], x);
	});
});

t('every preset suffix is a valid host', function () {
	Object.keys(gen.SITE_PRESETS).forEach(function (k) {
		gen.SITE_PRESETS[k].suffixes.forEach(function (s) {
			gen.addSiteRules(BASE, [s], { group: 'Proxy' });
		});
	});
});

t('enableSplit/disableSplit round-trip on a multiword base group', function () {
	var on = gen.enableSplit(BASE, { tcpGroup: 'Auto Select' });
	assert.ok(gen.detectSplit(on).group);
	assert.ok(gen.groupNames(on.split('\n')).indexOf(gen.UDP_GROUP) >= 0);
	assert.ok(gen.groupNames(on.split('\n')).indexOf('HK Fast') >= 0);
	assert.deepStrictEqual(gen.groupNames(gen.disableSplit(on).split('\n')),
		gen.groupNames(BASE.split('\n')));
});

/* A vmess link is base64 JSON from somebody else. */
function vmess(o) { return 'vmess://' + Buffer.from(JSON.stringify(o)).toString('base64'); }
var NODE = { ps: 'n', add: 'h.example', port: 443, net: 'tcp' };
function topKeys(y) {
	return y.split('\n').filter(function (l) { return /^[A-Za-z]/.test(l); })
		.map(function (l) { return l.split(':')[0]; });
}

t('a vmess field that is an object is refused, not written as a nested map', function () {
	var evil = Object.assign({}, NODE,
		{ id: { 'x: 1}\nsecret: attacker\nlisteners: [{port: 1080}]\nz: #': 1 } });
	var r = gen.parseLinks(vmess(evil));
	assert.strictEqual(r.proxies.length, 0);
	assert.strictEqual(r.failed, 1);
});

t('line breaks in a node name stay inside its quoted scalar', function () {
	var r = gen.parseLinks(vmess(Object.assign({}, NODE, { id: 'u', ps: "a'\nsecret: x\n" })));
	var y = gen.generate({ proxies: r.proxies, mode: 'tproxy', routing: 'direct_except_list' });
	assert.strictEqual(topKeys(y).indexOf('secret'), -1);
});

t('inlineMap refuses a key that is not the generator\'s own', function () {
	assert.throws(function () {
		gen.generate({ proxies: [{ name: 'n', type: 'ss', server: 's', port: 1, 'a\nb': 1 }],
			mode: 'tproxy', routing: 'direct_except_list' });
	});
});

t('the controller gets the secret it is given, and parseConfig reads it back', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list', secret: 'S3cret' });
	assert.ok(/^secret: S3cret$/m.test(y));
	assert.strictEqual(gen.parseConfig(y).secret, 'S3cret');
	var none = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' });
	assert.strictEqual(topKeys(none).indexOf('secret'), -1);
});

t('autoBest adds url-test groups first in Proxy and ProxyUDP', function () {
	var proxies = gen.parseLinks([
		'vless://u@a.example:443?security=tls#V1',
		'hysteria2://p@b.example:443#H1'
	].join('\n')).proxies;
	var y = gen.generate({ proxies: proxies, mode: 'tproxy', routing: 'direct_except_list', udpSplit: true });
	var groups = gen.groupNames(y.split('\n'));
	assert.deepStrictEqual(groups, ['Proxy', 'ProxyUDP', 'Auto', 'Auto UDP', 'AI']);
	assert.ok(/- name: Auto\n    type: url-test/.test(y));
	assert.ok(/- name: Proxy\n    type: select\n    proxies:\n      - Auto\n/.test(y));
	assert.ok(/- name: ProxyUDP\n    type: select\n    proxies:\n      - 'Auto UDP'\n      - H1\n/.test(y));
	assert.ok(/- name: Auto UDP\n    type: url-test[\s\S]*?proxies:\n      - H1\n/.test(y));
	assert.ok(y.indexOf('url: https://www.google.com/generate_204') > 0);
	assert.strictEqual(y.indexOf('gstatic'), -1);
	assert.strictEqual(gen.parseConfig(y).autoBest, true);
	var off = gen.generate({ proxies: proxies, mode: 'tproxy', routing: 'direct_except_list', autoBest: false });
	assert.deepStrictEqual(gen.groupNames(off.split('\n')), ['Proxy', 'AI']);
});

t('DNS defaults to DoH, with plain-address bootstrap', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' });
	assert.ok(/  enhanced-mode: redir-host\n/.test(y));
	assert.ok(/  default-nameserver:\n    - 9\.9\.9\.9\n    - 149\.112\.112\.112\n  nameserver:\n    - 'https:\/\/dns\.quad9\.net\/dns-query'\n/.test(y));
	var custom = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list',
		dnsServers: ['https://dns.example/dns-query', '1.1.1.1'] });
	assert.ok(/  default-nameserver:\n    - 1\.1\.1\.1\n  nameserver:/.test(custom));
});

t('parseConfig marks the installer placeholder and leaves real configs alone', function () {
	var ph = '# Placeholder written by the clashwrt installer.\nmode: rule\ndns:\n  nameserver:\n    - 9.9.9.9\n';
	assert.strictEqual(gen.parseConfig(ph).placeholder, true);
	assert.strictEqual(gen.parseConfig(gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' })).placeholder, false);
	assert.strictEqual(gen.parseConfig(BASE).placeholder, false);
});

t('proxy servers are resolved over plain DNS when the resolver is encrypted', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' });
	assert.ok(/'https:\/\/dns\.quad9\.net\/dns-query'\n  proxy-server-nameserver:\n    - 9\.9\.9\.9\n    - 149\.112\.112\.112\n/.test(y));
	var plain = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list', dnsPreset: 'quad9' });
	assert.ok(!/proxy-server-nameserver/.test(plain), 'plain resolvers need no second list');
});

t('fakeIp writes fake-ip with a filter, and parseConfig reads it back', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list', fakeIp: true });
	assert.ok(/  enhanced-mode: fake-ip\n  fake-ip-range: 198\.18\.0\.1\/16\n  fake-ip-filter:\n/.test(y));
	assert.ok(/    - '\*\.lan'\n/.test(y));
	assert.strictEqual(gen.parseConfig(y).fakeIp, true);
	assert.strictEqual(gen.parseConfig(gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' })).fakeIp, false);
});

t('the Yandex DNS set is used for DNS only, never as a proxy rule', function () {
	[false, true].forEach(function (split) {
		var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list',
			ruleSets: Object.keys(gen.RULESETS).slice(0, 1), yandexDns: true, udpSplit: split });
		var rules = y.slice(y.indexOf('\nrules:'));
		assert.ok(/\n  ru_domains:\n/.test(y), 'provider present');
		assert.ok(/'rule-set:ru_domains'/.test(y), 'nameserver-policy present');
		assert.strictEqual(rules.indexOf('ru_domains'), -1, 'not in rules (split=' + split + ')');
	});
});

t('mihomo logs at warning by default', function () {
	assert.ok(/^log-level: warning$/m.test(gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list' })));
});

t('the fetch listener sends the router downloads to Proxy, on loopback', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list', fetchPort: '7899' });
	assert.ok(/\nlisteners:\n  - name: clashwrt-fetch\n    type: mixed\n    port: 7899\n    listen: 127\.0\.0\.1\n    proxy: Proxy\n/.test(y));
});

t('the TUN stack is written as chosen, read back, and anything else is system', function () {
	gen.TUN_STACKS.forEach(function (k) {
		var y = gen.generate({ proxies: [], mode: 'tun', routing: 'direct_except_list', tunStack: k });
		assert.ok(new RegExp('\n  stack: ' + k + '\n').test(y), k);
		assert.strictEqual(gen.parseConfig(y).tunStack, k);
	});
	var bad = gen.generate({ proxies: [], mode: 'tun', routing: 'direct_except_list', tunStack: 'x\ny: 1' });
	assert.ok(/\n  stack: system\n/.test(bad));
});

t('TUN gets GSO on the kernel stacks only', function () {
	['system', 'mixed', 'gvisor', 'mips'].forEach(function (k) {
		var y = gen.generate({ proxies: [], mode: 'tun', routing: 'direct_except_list', tunStack: k });
		assert.strictEqual(/\n  gso: true\n  gso-max-size: 65536\n/.test(y), k === 'system' || k === 'mixed', k);
	});
});

t('every inbound is written whatever the mode, so Settings can switch it', function () {
	['tproxy', 'tproxy_tun', 'tun', 'redirect_tun'].forEach(function (m) {
		var y = gen.generate({ proxies: [], mode: m, routing: 'direct_except_list' });
		assert.ok(/\ntproxy-port: 7894\n/.test(y) && /\nredir-port: 7893\n/.test(y) && /\ntun:\n  enable: true\n/.test(y), m);
	});
});

t('no process lookups, and no GEOIP that would pull geoip.metadb', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'proxy_except_ru' });
	assert.ok(/\nfind-process-mode: off\n/.test(y));
	assert.ok(!/GEOIP/.test(y));
	assert.ok(/\n  - IP-CIDR,192\.168\.0\.0\/16,DIRECT,no-resolve\n/.test(y));
	assert.ok(/\n  - IP-CIDR,10\.0\.0\.0\/8,DIRECT,no-resolve\n/.test(y));
});

t('geosite and geoip rule-sets are fetched as mrs', function () {
	var y = gen.generate({ proxies: [], mode: 'tproxy', routing: 'proxy_except_ru' });
	assert.ok(/geo\/geosite\/category-ru\.mrs/.test(y));
	assert.ok(/geo\/geoip\/ru\.mrs/.test(y));
	assert.ok(!/meta-rules-dat.*\.yaml/.test(y));
});

t('one box: subscriptions, node links and noise are told apart', function () {
	var r = gen.splitNodeLines('  https://sub.example/a \nvless://x@h:443?y#n\n\njunk line\nHYSTERIA2://p@h:1\nhttp://b\n');
	assert.deepStrictEqual(r.subs, ['https://sub.example/a', 'http://b']);
	assert.deepStrictEqual(r.links, ['vless://x@h:443?y#n', 'HYSTERIA2://p@h:1']);
	assert.strictEqual(r.other, 1);
	assert.deepStrictEqual(gen.splitNodeLines(''), { subs: [], links: [], other: 0 });
});

t('TUN leaves the system DNS alone', function () {
	assert.ok(/\n  dns-mode: disabled\n/.test(gen.generate({ proxies: [], mode: 'tun', routing: 'direct_except_list' })));
});

t('the format number is written and read back; older configs read as 1', function () {
	var y = gen.generate({ proxies: [], mode: 'tun', routing: 'direct_except_list' });
	assert.strictEqual(gen.parseConfig(y).genFormat, gen.GEN_FORMAT);
	assert.strictEqual(gen.parseConfig('# Generated by clashwrt. Regenerating overwrites hand edits.\nmode: rule\n').genFormat, 1);
	assert.strictEqual(gen.parseConfig('mode: rule\n').genFormat, 0);
});

var AI_NODES = [
	{ name: 'n1', type: 'vless', server: 'a.example', port: 443, uuid: 'u' },
	{ name: 'h1', type: 'hysteria2', server: 'b.example', port: 443, password: 'p' }
];

t('AI services go through one url-test group by default, via the geosite sets', function () {
	['direct_except_list', 'proxy_except_ru'].forEach(function (r) {
		var y = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: r, udpSplit: true, ruleSets: ['openai'] });
		assert.ok(/\n  - name: AI\n    type: url-test\n/.test(y), r);
		var g = y.slice(y.indexOf('  - name: AI\n'));
		assert.ok(g.indexOf('      - n1\n') > 0 && g.indexOf('      - h1\n') > 0, r);
		assert.ok(g.split('\n  - name:')[0].indexOf('Auto') < 0, 'no Auto in AI: ' + r);
		Object.keys(gen.AI_RULESETS).forEach(function (n) {
			assert.ok(y.indexOf('\n  - RULE-SET,' + n + ',AI\n') > 0, n + ' ' + r);
			assert.strictEqual(y.split('\n  ' + n + ':\n').length, 2, 'one provider ' + n + ' ' + r);
		});
		assert.ok(/geo\/geosite\/anthropic\.mrs/.test(y));
		var rules = y.slice(y.indexOf('\nrules:'));
		var first = rules.indexOf(',AI\n');
		['NETWORK,udp', 'MATCH,', 'RULE-SET,geosite_openai,Proxy'].forEach(function (x) {
			if (rules.indexOf(x) >= 0) assert.ok(first < rules.indexOf(x), x + ' after AI: ' + r);
		});
		var c = gen.parseConfig(y);
		assert.strictEqual(c.aiGroup, true);
		assert.deepStrictEqual(c.extraDomains, []);
	});
});

t('proxy_except_ru: AI rules come after the DIRECT ones the bypass set reads', function () {
	var y = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: 'proxy_except_ru' });
	var rules = y.slice(y.indexOf('\nrules:'));
	assert.ok(rules.indexOf('RULE-SET,ru_ips,DIRECT') < rules.indexOf(',AI\n'));
	assert.ok(rules.indexOf('IP-CIDR,192.168.0.0/16,DIRECT') < rules.indexOf(',AI\n'));
});

t('AI sets are not read back as ticked lists', function () {
	var y = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: 'direct_except_list', ruleSets: ['youtube'] });
	assert.deepStrictEqual(gen.parseConfig(y).ruleSets, ['youtube']);
	var both = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: 'direct_except_list', ruleSets: ['openai'] });
	assert.deepStrictEqual(gen.parseConfig(both).ruleSets, ['openai']);
});

t('AI group can be switched off, and a site sent elsewhere goes ahead of it', function () {
	var off = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: 'direct_except_list', aiGroup: false });
	assert.ok(off.indexOf('name: AI') < 0 && off.indexOf(',AI\n') < 0 && off.indexOf('geosite_anthropic') < 0);
	assert.strictEqual(gen.parseConfig(off).aiGroup, false);
	var y = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: 'direct_except_list',
		extraDomains: ['claude.ai'], extraGroup: 'Proxy' });
	assert.ok(y.indexOf('DOMAIN-SUFFIX,claude.ai,Proxy') < y.indexOf('RULE-SET,geosite_anthropic,AI'));
});

t('sites sent to the AI group read back as sites', function () {
	var y = gen.generate({ proxies: AI_NODES, mode: 'tun', routing: 'direct_except_list',
		extraDomains: ['mistral.ai'], extraGroup: 'AI' });
	var c = gen.parseConfig(y);
	assert.strictEqual(c.extraGroup, 'AI');
	assert.deepStrictEqual(c.extraDomains, ['mistral.ai']);
});

t('countryOf: flag, names in two languages, upper-case code only', function () {
	var cases = { '🇩🇪 Germany 1': 'DE', 'Нидерланды #2': 'NL', 'US-West': 'US', '[DE] hy2': 'DE',
		'Helsinki hy2': 'FI', '🇷🇺 Москва': 'RU', 'Plus node': '', 'Осталось 12 дней': '', 'de lower': '', 'Login IN': '' };
	Object.keys(cases).forEach(function (k) { assert.strictEqual(gen.countryOf(k), cases[k], k); });
});

t('AI takes every protocol, never the refused countries, whatever the TCP filter', function () {
	var proxies = gen.parseLinks([
		'vless://u@a.example:443?security=tls#🇷🇺 RU',
		'hysteria2://p@b.example:443#🇳🇱 NL hy2',
		'vless://u@c.example:443?security=tls#Finland'
	].join('\n')).proxies;
	var y = gen.generate({ proxies: proxies, subscriptions: ['https://s/x'], mode: 'tun',
		routing: 'direct_except_list', tcpFilter: '(?i)vless' });
	var g = y.slice(y.indexOf('  - name: AI\n')).split('\n\n')[0];
	assert.ok(g.indexOf("'🇳🇱 NL hy2'") > 0 && g.indexOf('Finland') > 0, g);
	assert.ok(g.indexOf('RU\'') < 0 && g.indexOf('🇷🇺 RU') < 0, g);
	assert.ok(/\n    exclude-filter: /.test(g) && !/\n    filter: /.test(g), g);
	var nl = gen.generate({ proxies: proxies, subscriptions: ['https://s/x'], mode: 'tun',
		routing: 'direct_except_list', aiCountry: 'NL' });
	var gn = nl.slice(nl.indexOf('  - name: AI\n')).split('\n\n')[0];
	assert.ok(gn.indexOf('NL hy2') > 0 && gn.indexOf('Finland') < 0, gn);
	assert.ok(/\n    filter: /.test(gn) && !/exclude-filter/.test(gn), gn);
	assert.strictEqual(gen.parseConfig(nl).aiCountry, 'NL');
});

t('AI with no node of the country keeps the inline nodes rather than none', function () {
	var proxies = gen.parseLinks('vless://u@a.example:443?security=tls#Finland').proxies;
	var y = gen.generate({ proxies: proxies, mode: 'tun', routing: 'direct_except_list', aiCountry: 'NL' });
	assert.ok(y.slice(y.indexOf('  - name: AI\n')).split('\n\n')[0].indexOf('Finland') > 0);
});

t('subNodeNames reads Clash YAML, share links and base64', function () {
	assert.deepStrictEqual(gen.subNodeNames('proxies:\n  - { name: "🇳🇱 A", type: vless }\n  - name: \'B C\'\n    type: trojan\nproxy-groups:\n  - name: G\n'),
		['🇳🇱 A', 'B C']);
	var links = 'vless://u@h:443?security=none#%F0%9F%87%A9%F0%9F%87%AA%20DE\nhysteria2://p@h:443#NL';
	assert.deepStrictEqual(gen.subNodeNames(links), ['🇩🇪 DE', 'NL']);
	assert.deepStrictEqual(gen.subNodeNames(Buffer.from(links).toString('base64')), ['🇩🇪 DE', 'NL']);
	assert.deepStrictEqual(gen.subNodeNames(''), []);
});

	t('enableSplit works with CRLF and a rules header comment', function () {
	var cfg = 'proxy-groups:\r\n  - { name: Proxy, type: select, proxies: [n1] }\r\n' +
		'rules: # comment\r\n  - DOMAIN-SUFFIX,example.com,Proxy\r\n  - MATCH,DIRECT\r\n';
	var out = gen.enableSplit(cfg, { udpFilter: '(?i)hy2' });
	assert.ok(/  - AND,\(\(NETWORK,udp\),\(DOMAIN-SUFFIX,example\.com\)\),ProxyUDP\r?\n/.test(out), out);
	var prov = 'proxy-groups:\n  - name: Proxy\n    type: select\n    use: [sub]\nrules:\n  - MATCH,Proxy\n';
	out = gen.enableSplit(prov, { udpFilter: '(?i)hy2' });
	assert.ok(/filter: '\(\?i\)hy2'/.test(out), out);
});

t('enableSplit skips a column-0 comment inside rules and keeps the rules after it', function () {
	var cfg = 'proxy-groups:\n  - { name: Proxy, type: select, proxies: [n1] }\n' +
		'rules:\n  - DOMAIN-SUFFIX,a.example,Proxy\n# comment at column 0\n' +
		'  - DOMAIN-SUFFIX,b.example,Proxy\n  - MATCH,DIRECT\n';
	var out = gen.enableSplit(cfg);
	assert.ok(out.indexOf('AND,((NETWORK,udp),(DOMAIN-SUFFIX,a.example)),ProxyUDP') >= 0, out);
	assert.ok(out.indexOf('AND,((NETWORK,udp),(DOMAIN-SUFFIX,b.example)),ProxyUDP') >= 0, out);
});

t('enableSplit refuses a config with no rules section', function () {
	assert.throws(function () {
		gen.enableSplit('proxy-groups:\n  - { name: Proxy, type: select }\n');
	}, /no rules.*section found/);
	assert.throws(function () {
		gen.enableSplit('proxy-groups:\n  - { name: Proxy, type: select }\nrules: [MATCH,DIRECT]\n');
	}, /no rules.*section found/);
});

t('DEFAULT_UDP_FILTER is the default and can be overridden', function () {
	assert.strictEqual(gen.DEFAULT_UDP_FILTER, '(?i)(hysteria|hy2|tuic)');
	var opts = { subscriptions: ['https://s/x'], mode: 'tun', routing: 'direct_except_list', udpSplit: true };
	var y = gen.generate(opts);
	assert.ok(y.indexOf("filter: '(?i)(hysteria|hy2|tuic)'") >= 0, y);
	var z = gen.generate(Object.assign({}, opts, { udpFilter: '(?i)tuic' }));
	assert.ok(z.indexOf("filter: '(?i)tuic'") >= 0, z);
});

console.log(n + ' generator tests passed');
