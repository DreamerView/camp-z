const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const html = fs.readFileSync(path.join(__dirname, '../tools/web_shell.html'), 'utf8').replace(/\r\n/g, '\n');
const body = html.slice(html.indexOf('const yieldLoaderTurn'), html.indexOf('try {\n\t\t\t\tawait new Promise'));
assert.ok(body.startsWith('const yieldLoaderTurn'));
const end = 'globalThis.startContentLoader = startContentLoader;';
function rig(packs, fetcher) {
	const elements = new Map();
	const marks = [];
	const errors = [];
	class FakeNode {
		constructor(id) {
			this.hidden = id === 'retry';
			this.textContent = '';
			this.value = 0;
			this.classList = { remove() {}, add() {} };
		}
		querySelectorAll() { return []; }
		hasAttribute(key) { return key === 'value' && this.value > 0; }
		removeAttribute() {}
		addEventListener() {}
		focus() { this.focused = true; }
	}
	const document = {addEventListener(){}, getElementById: (id) => {
		if (!elements.has(id)) elements.set(id, new FakeNode(id));
		return elements.get(id);
	}};
	const env = vm.createContext({
		document, matchMedia: () => ({matches:false,addEventListener(){}}), window: {campZPacks: packs}, setInterval, clearInterval, setTimeout(fn, ms) { const t = setTimeout(fn, Math.min(ms, 30)); if (ms >= 22000) {clearTimeout(t);} return t; },
		clearTimeout, AbortController, TransformStream, DecompressionStream, Response, Intl, Uint8Array, fetch: fetcher,
		console: {error: (...args) => errors.push(args)}, performance: {now: () => 1300, mark(name) { marks.push(name); }, getEntriesByName(name) { return marks.filter(x => x === name); }}
	});
	vm.runInContext(body + end, env);
	return {env, get: document.getElementById, marks, errors};
}
const specs = [
	{name: 'camp',stage:'menu',size:3,url:'camp',rev:'camp-v1'},
	{name: 'models',stage:'content',size:3,url:'models',rev:'models-v1'},
];
(async () => {
	const reads = [];
	const copies = [];
	const ok = rig(specs, async (url) => {reads.push(url); return new Response(new Uint8Array([2,3,5]));});
	ok.env.startContentLoader({copyToFS: (path, data) => copies.push([path, Array.from(data)])});
	ok.env.window.campZMenuReady();
	assert.deepEqual(ok.marks, ['camp-z-first-menu-frame']);
	assert.equal(ok.get('status').hidden, false);
	ok.env.window.campZLoadingDone('cancel');
	assert.equal(ok.get('status').hidden, false);
	await ok.env.window.campZStartContent();
	assert.deepEqual(reads, ['camp','models']);
	assert.deepEqual(copies, [['/tmp/camp-z-camp-camp-v1.pck',[2,3,5]],['/tmp/camp-z-models-models-v1.pck',[2,3,5]]]);
	await ok.env.window.campZStartContent();
	assert.equal(reads.length, 2);
	ok.env.window.campZLoadingReport(0.99, 'Warming required assets');
	assert.equal(ok.get('status').hidden, false);
	assert.equal(ok.get('progress').value, 0.99);
	assert.deepEqual(ok.marks, ['camp-z-first-menu-frame']);
	ok.env.window.campZLoadingDone('playable');
	assert.equal(ok.get('status').hidden, true);
	ok.env.window.campZLoadingShow();
	assert.equal(ok.get('status').hidden, false);
	ok.env.window.campZLoadingDone('match');
	assert.equal(ok.get('status').hidden, true);
	assert.deepEqual(ok.marks, ['camp-z-first-menu-frame','camp-z-ready','camp-z-match-ready']);

	let attempts = 0;
	const fault = rig(specs, async (url) => {
		if (url === 'camp') return new Response(new Uint8Array([2,3,5]));
		attempts++;
		return new Response('bad', {status:503});
	});
	fault.env.startContentLoader({copyToFS: () => {}});
	fault.env.window.campZMenuReady();
	await fault.env.window.campZStartContent();
	assert.equal(attempts, 3);
	assert.equal(fault.get('status').hidden, false);
	assert.equal(fault.get('retry').hidden, false);
	assert.equal(fault.get('retry').focused, true);
	assert.equal(fault.get('progress').hidden, true);
	assert.doesNotMatch(fault.get('message').textContent, /503|[.]pck/);
	fault.env.window.campZLoadingDone('playable');
	assert.equal(fault.get('status').hidden, false);
	assert.deepEqual(fault.marks, ['camp-z-first-menu-frame','camp-z-startup-failed']);
	console.log('PASS loading: menu/play/match gates, stage order, exact archive bytes, retries and non-dismissible error');
})().catch(err => { console.error(err); process.exit(1); });
