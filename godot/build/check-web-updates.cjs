const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { runInNewContext } = require('node:vm');

const html = readFileSync(process.argv[2] || join(__dirname, '../tools/web_shell.html'), 'utf8');
const script = html.match(/<script id="campz-updates">([\s\S]*?)<\/script>/)[1];

function fixture(version = '3.6.0', { sw = true, storage = new Map() } = {}) {
  const currentHash = 'loaded-build';
  const nodes = { update: { hidden: true }, 'update-text': {}, 'update-now': new EventTarget() };
  const document = new EventTarget();
  const worker = new EventTarget();
  const messages = [];
  let info = { version, revision: currentHash };
  let checks = 0, reloads = 0, betweenChecks, fallback;
  document.getElementById = id => nodes[id];
  worker.getRegistration = async () => ({
    update: async () => { checks++; },
    waiting: { postMessage: message => messages.push(message) },
  });
  const ctx = {
    window: {}, document, navigator: sw ? { serviceWorker: worker } : {},
    location: { reload: () => { reloads++; } },
    sessionStorage: { getItem: key => storage.get(key), setItem: (key, data) => storage.set(key, data) },
    fetch: async (url, options) => {
      assert.match(url, /^version\.json\?t=\d+$/);
      assert.equal(options.cache, 'no-store');
      if (info instanceof Error) throw info;
      return { ok: true, json: async () => info };
    },
    setTimeout: fn => { fallback = fn; },
    setInterval: fn => { betweenChecks = fn; },
  };
  runInNewContext(script, ctx);
  const page = ctx.window.campZUpdates(version, currentHash);
  return {
    page, nodes, messages, worker,
    deploy: value => { info = value; },
    poll: () => betweenChecks(),
    fallback: () => fallback?.(),
    checks: () => checks,
    reloads: () => reloads,
    click: () => nodes['update-now'].dispatchEvent(new Event('click')),
  };
}

(async () => {
  const same = fixture();
  await same.page.watch();
  assert.equal(same.nodes.update.hidden, true, 'waiting worker must not advertise the loaded release');
  same.click();
  assert.deepEqual(same.messages, []);
  assert.equal(same.reloads(), 0);
  same.deploy({ version: '3.6.0', revision: 'rebuilt-same-version' });
  assert.equal(await same.page.refreshBeforeStart(), false, 'same release with a different hash is not a startup update');
  await same.poll();
  assert.equal(same.nodes.update.hidden, true);
  assert.equal(same.checks(), 0, 'same release needs no worker activation');

  const compare = fixture('3.6.9');
  await compare.page.watch();
  for (const value of [{version: '3.6.8', revision: 'old'}, {version: 'oops', revision: 'broken'}, new Error('offline')]) {
    compare.deploy(value);
    await compare.poll();
    assert.equal(compare.nodes.update.hidden, true);
  }
  compare.deploy({version: '3.6.10', revision: 'new'});
  await compare.poll();
  assert.equal(compare.nodes.update.hidden, false, 'newer patch uses numeric, not string ordering');
  assert.match(compare.nodes['update-text'].textContent, /3\.6\.10/);
  compare.deploy({version: '3.6.9', revision: 'rollback'});
  await compare.poll();
  assert.equal(compare.nodes.update.hidden, true, 'a rollback clears a stale banner');
  compare.deploy({version: '3.7.0', revision: 'future'});
  await compare.poll();
  compare.click();
  compare.click();
  assert.deepEqual(compare.messages, ['campz-skip-waiting']);
  assert.equal(compare.reloads(), 0, 'await worker activation before reloading when possible');
  compare.worker.dispatchEvent(new Event('controllerchange'));
  compare.fallback();
  assert.equal(compare.reloads(), 1, 'controller change and timeout cannot reload twice');

  const direct = fixture('3.6.0', {sw: false});
  direct.deploy({version: '3.6.1', revision: 'upgrade'});
  await direct.page.watch();
  direct.click();
  assert.equal(direct.reloads(), 1, 'new releases can update without a service worker');

  const boot = fixture();
  boot.deploy({version: '3.6.1', revision: 'new'});
  assert.equal(await boot.page.refreshBeforeStart(), true);
  assert.equal(await boot.page.refreshBeforeStart(), false, 'a stale HTML response cannot loop on the same target');
  assert.equal(boot.reloads(), 1);
  console.log('PASS PWA update: same version/worker/rebuild, older/invalid/offline, newer patch, rollback, one reload, fallback');
})().catch(error => { console.error(error); process.exitCode = 1; });
