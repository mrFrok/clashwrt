'use strict';
/* The setup wizard renders, walks its three steps and refuses to go on
 * without nodes -- under node, with a tiny stand-in for the DOM. */
var assert = require('assert');
var L = require('./loadjs');

function El(tag, attrs, kids) {
	this.tagName = tag; this.attrs = attrs || {}; this.style = {}; this.children = [];
	this.listeners = {}; this.value = ''; this.checked = false; this.disabled = false;
	this.options = []; this.selectedIndex = 0;
	if (typeof this.attrs.style === 'string') this.style.cssText = this.attrs.style;
	if (/display:none/.test(this.attrs.style || '')) this.style.display = 'none';
	/* LuCI's E() takes event handlers as attributes */
	for (var a in this.attrs) if (typeof this.attrs[a] === 'function') this.listeners[a] = [ this.attrs[a] ];
	this.append(kids);
}
El.prototype.append = function (k) {
	if (this.tagName === 'select' && k instanceof El && k.tagName === 'option')
		k.disabledOpt = k.attrs.disabled !== null && k.attrs.disabled !== undefined;
	var self = this;
	if (k === undefined || k === null || k === '') return;
	if (Array.isArray(k)) { k.forEach(function (x) { self.append(x); }); return; }
	if (!(k instanceof El)) { this.children.push(String(k)); return; }
	this.children.push(k);
	if (this.tagName === 'select' && k.tagName === 'option') {
		this.options.push({ value: k.attrs.value, text: k.text(), disabled: !!k.disabledOpt });
		if (!this.value) this.value = k.attrs.value;
	}
	if (this.tagName === 'textarea' && typeof k === 'string') this.value = k;
};
El.prototype.appendChild = function (k) { this.append(k); return k; };
El.prototype.addEventListener = function (ev, fn) { (this.listeners[ev] = this.listeners[ev] || []).push(fn); };
El.prototype.text = function () { return this.children.map(function (c) { return c instanceof El ? c.text() : c; }).join(''); };
El.prototype.focus = El.prototype.scrollIntoView = function () {};
El.prototype.find = function (pred, acc) {
	acc = acc || [];
	if (pred(this)) acc.push(this);
	this.children.forEach(function (c) { if (c instanceof El) c.find(pred, acc); });
	return acc;
};
function E(tag, attrs, kids) {
	if (Array.isArray(attrs) || typeof attrs === 'string' || attrs instanceof El) { kids = attrs; attrs = {}; }
	if (tag === 'textarea' && typeof kids === 'string') { var t = new El(tag, attrs); t.value = kids; return t; }
	return new El(tag, attrs, kids);
}
global.E = E;
global.window = { crypto: require('crypto').webcrypto, setTimeout: setTimeout, location: { hostname: 'r' }, fetch: function () { return Promise.reject(new Error('x')); } };
global.L = { url: function () { return '/x'; } };
String.prototype.format = function () { var a = arguments, i = 0; return this.replace(/%[sd]/g, function () { return a[i++]; }); };

var store = {};
var written = '';
var SUB = 'proxies:\n  - { name: "🇳🇱 Amsterdam", type: vless, server: a }\n  - { name: "🇳🇱 NL hy2", type: hysteria2, server: b }\n' +
	'  - { name: "🇷🇺 Moscow", type: vless, server: c }\n  - { name: "Info: 12 days", type: vless, server: d }\n';
var uci = {
	get: function (c, s, k) { return k === undefined ? (store[s] ? {} : undefined) : (store[s] || {})[k]; },
	set: function (c, s, k, v) { (store[s] = store[s] || {})[k] = v; },
	unset: function (c, s, k) { if (store[s]) delete store[s][k]; },
	add: function (c, t, n) { store[n] = {}; },
	save: function () { return Promise.resolve(); },
	apply: function () { return Promise.resolve(); },
	load: function () { return Promise.resolve(); }
};
var dom = { content: function (n, k) { n.children = []; if (n.tagName === 'select') { n.options = []; n.value = ''; } n.append(k); } };
var gen = L.gen();
var modals = [];
var calls = [];
var failCore = false;
var failValidate = false;
var fsStub = {
	exec: function (cmd, args) {
		calls.push(args || []);
		if (failCore && args && args[0] === 'core-use')
			return Promise.resolve({ code: 1, stderr: 'core download failed' });
		if (failValidate && args && args[0] === 'validate')
			return Promise.resolve({ code: 1, stderr: 'invalid config' });
		if (args && args[0] === 'subfetch')
			return Promise.resolve({ code: 0, stdout: SUB });
		return Promise.resolve({ code: 0, stdout: '' });
	},
	write: function (path, text) { written = text; return Promise.resolve(); }
};
var power = {
	set: function () { return Promise.resolve({ ok: true }); },
	describe: function (e) {
		if (!e) return '';
		if (e.stdout || e.stderr) return (e.stdout || '') + (e.stderr || '');
		return String(e.message || e);
	}
};
var shared = L.load('clashwrt/shared.js', {
	baseclass: L.baseclass, fs: fsStub, dom: dom, gen: gen, power: power,
	_: function (s) { return s; }
});
var view = L.load('view/clashwrt/setup-wizard.js', {
	view: { extend: function (o) { return o; } },
	fs: fsStub,
	ui: { showModal: function (title) { modals.push(title); }, hideModal: function () {} },
	uci: uci, dom: dom, gen: gen, power: power, shared: shared,
	_: function (s) { return s; }
});

var n = 0;
function t(name, fn) { fn(); n++; console.log('ok - ' + name); }

t('Yandex DNS for RU sites is on unless a config of ours turned it off', function () {
	var hand = 'proxies: []\nrules:\n  - MATCH,DIRECT\n';
	assert.strictEqual(view.answersFromConfig(gen.parseConfig(hand)).yandexDns, true, 'a config written elsewhere');
	var off = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list', yandexDns: false });
	assert.strictEqual(view.answersFromConfig(gen.parseConfig(off)).yandexDns, false, 'ours, turned off');
	var on = gen.generate({ proxies: [], mode: 'tproxy', routing: 'direct_except_list', yandexDns: true });
	assert.strictEqual(view.answersFromConfig(gen.parseConfig(on)).yandexDns, true, 'ours, on');
});

t('the installer placeholder does not pin its old DNS in the wizard', function () {
	var ph = '# Placeholder written by the clashwrt installer.\nmode: rule\ndns:\n  enable: true\n' +
		'  nameserver:\n    - 9.9.9.9\n    - 149.112.112.112\nrules:\n  - MATCH,DIRECT\n';
	var p = view.render([ null, { code: 0, stdout: ph } ]);
	var sel = p.find(function (e) {
		return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'quad9-doh'; });
	})[0];
	assert.strictEqual(sel.value, gen.DEFAULT_DNS);
});

t('a supported fresh install defaults the wizard core to meow lightweight', function () {
	var shipped = require('fs').readFileSync(require('path').join(__dirname, '..', 'clashwrt', 'files', 'etc', 'config', 'clashwrt'), 'utf8');
	var defType = (shipped.match(/option core_type '([^']+)'/) || [])[1];
	var defProfile = (shipped.match(/option core_profile '([^']+)'/) || [])[1];
	assert.strictEqual(defType, 'meow', 'shipped UCI default core');
	assert.strictEqual(defProfile, 'lightweight', 'shipped UCI default profile');
	store.config = store.config || {};
	store.config.core_type = defType;
	store.config.core_profile = defProfile;
	var p = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' }, { code: 0, stdout: 'aarch64_generic' },
		{ code: 0, stdout: 'core:      mihomo\nlocation:  none\n' } ]);
	var sel = p.find(function (e) {
		return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'meow:full'; });
	})[0];
	assert.ok(sel, 'core selector offers meow');
	assert.ok(sel.options.some(function (o) { return o.value === 'meow:tiny-upx'; }), 'and tiny-upx');
	assert.strictEqual(sel.value, 'meow:lightweight');
	delete store.config.core_type;
	delete store.config.core_profile;
});

t('a meow config without core_profile falls back to lightweight', function () {
	store.config = { core_type: 'meow' };
	var p = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' },
		{ code: 0, stdout: 'aarch64_generic' }, { code: 0, stdout: 'core:      meow\nlocation:  flash 10000K\n' } ]);
	var sel = p.find(function (e) {
		return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'meow:full'; });
	})[0];
	assert.strictEqual(sel.value, 'meow:lightweight');
	delete store.config.core_type;
});

t('an installed meow profile is kept when UCI lost core_profile', function () {
	store.config = { core_type: 'meow' };
	var p = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' },
		{ code: 0, stdout: 'aarch64_generic' }, { code: 0, stdout: 'core:      meow\nprofile:   full\nlocation:  flash 10000K\n' } ]);
	var sel = p.find(function (e) {
		return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'meow:full'; });
	})[0];
	assert.strictEqual(sel.value, 'meow:full');
	delete store.config.core_type;
});

t('an unsupported platform hides the meow core choices', function () {
	var p = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' }, { code: 1, stderr: 'no build' } ]);
	assert.ok(!p.find(function (e) {
		return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'meow:full'; });
	}).length);
});

var page = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' }, { code: 0, stdout: 'aarch64_generic' } ]);
var steps = page.find(function (e) { return e.attrs['data-step']; });
var shown = function () { return steps.filter(function (s) { return s.style.display !== 'none'; }).map(function (s) { return s.attrs['data-step']; }); };
var btnIn = function (pg, label) { return pg.find(function (e) { return e.tagName === 'button' && e.text() === label; }); };
var btn = function (label) { return btnIn(page, label); };
var click = function (b) { b.listeners.click.forEach(function (f) { f({ preventDefault: function () {}, target: b, currentTarget: b }); }); };

t('three steps, the first shown', function () {
	assert.strictEqual(steps.length, 3);
	assert.deepStrictEqual(shown(), [ '1' ]);
});

t('Apply without switching on refuses an empty node list', function () {
	var before = modals.length;
	click(btn('Apply without switching on')[0]);
	assert.strictEqual(modals.length, before, 'no replace dialog without nodes');
	assert.strictEqual(written, '', 'nothing written');
});

t('Next refuses without nodes and says so at the field', function () {
	click(btn('Next')[0]);
	assert.deepStrictEqual(shown(), [ '1' ]);
	var err = page.find(function (e) { return e.attrs.id === 'cw-nodes-err'; })[0];
	assert.ok(/Paste a subscription URL/.test(err.text()));
});

t('one box takes a subscription and a link; Next, Next, Back', function () {
	var box = page.find(function (e) { return e.attrs['aria-describedby'] === 'cw-nodes-err'; })[0];
	box.value = 'https://sub.example/x\nvless://u@h:443?security=none#n';
	box.listeners.input.forEach(function (f) { f({ target: box }); });
	click(btn('Next')[0]);
	assert.deepStrictEqual(shown(), [ '2' ]);
	click(btn('Next')[1]);
	assert.deepStrictEqual(shown(), [ '3' ]);
	assert.ok(/1 subscription\(s\), 1 node link\(s\)/.test(page.text()));
	assert.ok(/Interception: Auto/.test(page.text()));
	click(btn('Back')[1]);
	assert.deepStrictEqual(shown(), [ '2' ]);
});

var aiSel = page.find(function (e) { return e.tagName === 'select' && e.options.some(function (o) { return /Looking for countries|node\(s\)/.test(o.text); }); })[0];

/* the one button, end to end, with every call answering well */
global.window.setTimeout = function (f) { return setTimeout(f, 0); };
global.window.fetch = function () { return Promise.resolve({ ok: true, json: function () { return { delay: 48 }; } }); };
var coreSel = page.find(function (e) {
	return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'meow:full'; });
})[0];
coreSel.value = 'meow:full';
click(btn('Next')[1]);
click(btn('Apply and switch on')[0]);
setTimeout(function () {
	t('Apply and switch on: checks config, switches core, tests the mode once, applies, switches on, checks', function () {
		var vi = calls.findIndex(function (a) { return a[0] === 'validate'; });
		var ci = calls.findIndex(function (a) { return a[0] === 'core-use' && a[1] === 'meow' && a[2] === 'full'; });
		var ai = calls.findIndex(function (a) { return a[0] === 'apply'; });
		assert.ok(ci >= 0, 'the selected core is installed');
		assert.ok(vi >= 0 && vi < ci, 'the config is validated before switching the core');
		assert.ok(ai >= 0 && ci < ai, 'and applied after the core switch');
		/* the stand-in selftest says nothing about TPROXY: the safe mode, kept */
		assert.strictEqual(store.config.mode_auto, 'redirect_tun');
		assert.strictEqual(store.config.mode, 'redirect_tun');
		assert.strictEqual(store.wizard.mode_choice, 'auto');
		assert.ok(store.wizard, 'answers saved');
		assert.ok(/Done: the VPN works \(48 ms\)/.test(page.text()), page.text().slice(-300));
	});
	t('AI country: found in the subscription, refused ones off, the top one applied', function () {
		var nl = aiSel.options.filter(function (o) { return o.value === 'NL'; })[0];
		var ru = aiSel.options.filter(function (o) { return o.value === 'RU'; })[0];
		assert.ok(nl && /2 node/.test(nl.text) && !nl.disabled, JSON.stringify(aiSel.options));
		assert.ok(ru && ru.disabled);
		assert.strictEqual(aiSel.value, 'NL', 'the allowed country with most nodes is chosen');
		assert.strictEqual(gen.parseConfig(written).aiCountry, 'NL', 'and reaches the applied config');
		assert.ok(!aiSel.options.some(function (o) { return o.value === ''; }), 'no "any country" choice');
		assert.ok(/5 node\(s\), 3 with a country/.test(page.text()), 'one inline link and four from the subscription');
		aiSel.value = 'NL';
		var form = page.find(function (e) { return e.listeners.change && e.tagName === 'div'; })[0];
		form.listeners.change.forEach(function (f) { f({ target: aiSel }); });
		var preview = page.find(function (e) { return e.tagName === 'textarea' && /^# Generated/.test(e.value); })[0];
		assert.strictEqual(gen.parseConfig(preview.value).aiCountry, 'NL');
	});

	/* a missing core is installed even when UCI already names the same core,
	 * and a failed install writes no config and reports the reason */
	store.config = { core_type: 'meow', core_profile: 'full', mode: 'redirect_tun', mode_auto: 'tproxy' };
	var beforeWizard = JSON.stringify(store.wizard || {});
	calls.length = 0;
	written = '';
	failCore = true;
	var page2 = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' },
		{ code: 0, stdout: 'aarch64_generic' }, { code: 0, stdout: 'core:      mihomo\nlocation:  none\n' } ]);
	var box2 = page2.find(function (e) { return e.attrs['aria-describedby'] === 'cw-nodes-err'; })[0];
	box2.value = 'https://sub.example/x';
	box2.listeners.input.forEach(function (f) { f({ target: box2 }); });
	click(btnIn(page2, 'Apply and switch on')[0]);
	setTimeout(function () {
		t('a missing core is installed despite matching UCI, and a failed install is reported', function () {
			assert.ok(calls.some(function (a) { return a[0] === 'core-use' && a[1] === 'meow' && a[2] === 'full'; }),
				'the missing core is installed');
			assert.ok(!calls.some(function (a) { return a[0] === 'apply'; }), 'no config is applied');
			assert.strictEqual(written, '', 'no config is staged');
			assert.strictEqual(store.config.mode, 'redirect_tun', 'mode is not committed on failure');
			assert.strictEqual(JSON.stringify(store.wizard || {}), beforeWizard, 'wizard answers are not committed on failure');
			assert.ok(/Something went wrong\./.test(page2.text()) && /core download failed/.test(page2.text()),
				page2.text().slice(-400));
		});

		/* a present core whose config is rejected keeps UCI untouched and
		 * discards the staged file */
		failCore = false; failValidate = true;
		store.config = { core_type: 'mihomo', core_profile: '', mode: 'redirect_tun', mode_auto: 'tproxy' };
		var beforeWizard3 = JSON.stringify(store.wizard || {});
		calls.length = 0;
		written = '';
		var page3 = view.render([ null, { code: 0, stdout: '# Placeholder written by the clashwrt installer.\nmode: rule\n' },
			{ code: 0, stdout: 'aarch64_generic' }, { code: 0, stdout: 'core:      mihomo\nlocation:  flash 56000K\n' } ]);
		var coreSel3 = page3.find(function (e) {
			return e.tagName === 'select' && e.options.some(function (o) { return o.value === 'meow:full'; });
		})[0];
		coreSel3.value = 'meow:full';
		var box3 = page3.find(function (e) { return e.attrs['aria-describedby'] === 'cw-nodes-err'; })[0];
		box3.value = 'https://sub.example/x';
		box3.listeners.input.forEach(function (f) { f({ target: box3 }); });
		click(btnIn(page3, 'Apply and switch on')[0]);
		setTimeout(function () {
			t('a rejected config discards the staged file and leaves UCI and the core alone', function () {
				assert.ok(calls.some(function (a) { return a[0] === 'validate'; }), 'validate ran');
				assert.ok(calls.some(function (a) { return a[0] === 'discard'; }), 'staged config discarded');
				assert.ok(!calls.some(function (a) { return a[0] === 'core-use'; }), 'core not switched');
				assert.ok(!calls.some(function (a) { return a[0] === 'apply'; }), 'config not applied');
				assert.strictEqual(store.config.mode, 'redirect_tun', 'mode is not committed on failure');
				assert.strictEqual(JSON.stringify(store.wizard || {}), beforeWizard3, 'wizard answers are not committed on failure');
				assert.ok(/configuration was rejected/.test(page3.text()) && /invalid config/.test(page3.text()),
					page3.text().slice(-400));
			});
			console.log(n + ' wizard tests passed');
		}, 150);
	}, 150);
}, 200);
