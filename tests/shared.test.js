'use strict';
var assert = require('assert');
var L = require('./loadjs');
var gen = L.gen();

function El(tag, attrs, kids) {
	this.tagName = tag; this.attrs = attrs || {}; this.children = [];
	this.append(kids);
}
El.prototype.append = function (k) {
	if (k === undefined || k === null || k === '') return;
	if (Array.isArray(k)) { var self = this; k.forEach(function (x) { self.append(x); }); return; }
	if (!(k instanceof El)) { this.children.push(String(k)); return; }
	this.children.push(k);
	if (this.tagName === 'select' && k.tagName === 'option')
		this.options = (this.options || []).concat([ { value: k.attrs.value, selected: k.attrs.selected !== null && k.attrs.selected !== undefined } ]);
};
El.prototype.text = function () {
	return this.children.map(function (c) { return c instanceof El ? c.text() : c; }).join('');
};
function E(tag, attrs, kids) { return new El(tag, attrs, kids); }
global.E = E;

var dom = {
	content: function (n, k) {
		n.children = [];
		if (n.tagName === 'select') { n.options = []; n.value = ''; }
		n.append(k);
	}
};
var calls = [];
var fsStub = {
	exec: function (cmd, args) {
		calls.push(args);
		if (fsStub.fail) return Promise.reject(new Error('no router'));
		if (fsStub.code !== 0) return Promise.resolve({ code: fsStub.code, stdout: '', stderr: 'restart failed' });
		return Promise.resolve({ code: 0, stdout: '', stderr: '' });
	}
};
var power = {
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

var n = 0;
function t(name, fn) { fn(); n++; console.log('ok - ' + name); }

t('UI_VERSION is the package version', function () {
	var fs = require('fs');
	var mk = fs.readFileSync(__dirname + '/../clashwrt/Makefile', 'utf8');
	assert.strictEqual(shared.UI_VERSION, /PKG_VERSION:=(\S+)/.exec(mk)[1]);
});

t('say clears on an empty success and warns on an empty failure', function () {
	var node = new El('div');
	shared.say(node, true, '');
	assert.strictEqual(node.children.length, 0);
	shared.say(node, false, '');
	assert.ok(/No output\./.test(node.text()));
	node = new El('div');
	shared.say(node, true, 'done');
	assert.ok(/success/.test(node.children[0].attrs['class']));
});

t('fillSiteGroups keeps Proxy/DIRECT, parsed groups and a valid selection', function () {
	var text = 'proxy-groups:\n  - name: Proxy\n    type: select\n  - name: Auto\n    type: url-test\n  - name: ProxyUDP\n    type: select\n  - name: DIRECT\n    type: select\n';
	var sel = new El('select');
	shared.fillSiteGroups(sel, text, 'Auto');
	assert.deepStrictEqual(sel.options.map(function (o) { return o.value; }), [ 'Proxy', 'DIRECT', 'Auto' ]);
	assert.deepStrictEqual(sel.options.filter(function (o) { return o.selected; }).map(function (o) { return o.value; }), [ 'Auto' ]);
	shared.fillSiteGroups(sel, text, 'gone');
	assert.deepStrictEqual(sel.options.filter(function (o) { return o.selected; }), []);
	shared.fillSiteGroups(sel, 'not: [valid', undefined);
	assert.deepStrictEqual(sel.options.map(function (o) { return o.value; }), [ 'Proxy', 'DIRECT' ]);
});

function restartCase(desc, setup) {
	setup();
	return shared.restartCore().then(function (r) {
		t('restartCore ' + desc, function () {
			assert.strictEqual(r.ok, fsStub.code === 0 && !fsStub.fail);
			assert.ok(r.text.length > 0);
			assert.deepStrictEqual(calls[calls.length - 1], ['restart']);
		});
	});
}

restartCase('success', function () { calls = []; fsStub.fail = false; fsStub.code = 0; })
	.then(function () { return restartCase('failure exit', function () { fsStub.fail = false; fsStub.code = 1; }); })
	.then(function () { return restartCase('rejection', function () { fsStub.fail = true; fsStub.code = 0; }); })
	.then(function () { console.log(n + ' shared tests passed'); })
	.catch(function (e) { console.error(e); process.exit(1); });
