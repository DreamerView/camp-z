const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { runInNewContext } = require('node:vm');

const html = readFileSync(join(__dirname, '../tools/web_shell.html'), 'utf8');
const source = html.match(/<script id="campz-pointer-lock">([\s\S]*?)<\/script>/)[1];

const event = (target, type, properties = {}) => {
  const value = new Event(type, {cancelable: true});
  for (const [name, setting] of Object.entries(properties)) Object.defineProperty(value, name, {value: setting});
  return target.dispatchEvent(value);
};
const click = target => event(target, 'click', {isTrusted: true});
const tab = (target, overrides = {}) => event(target, 'keydown', {isTrusted: true, code: 'Tab', ...overrides});
function fixture(touch = 0) {
  const window = {};
  const document = new EventTarget();
  const coarse = new EventTarget();
  coarse.matches = false;
  let focus = 0;
  let requests = 0;
  let releases = 0;
  let reject = false;
  const canvas = {
    requestPointerLock() { requests++; return reject ? Promise.reject(new Error('gesture required')) : Promise.resolve(); },
    focus() { focus++; },
  };
  const prompt = { hidden: true };
  const error = { hidden: true };
  const button = new EventTarget();
  const ids = { canvas, 'pointer-recovery': prompt, 'pointer-recovery-status': error, 'pointer-resume': button };
  document.pointerLockElement = null;
  document.exitPointerLock = () => { releases++; document.pointerLockElement = null; event(document, 'pointerlockchange'); };
  document.getElementById = id => ids[id];
  runInNewContext(source, { window, document, navigator: {maxTouchPoints: touch}, matchMedia: () => coarse });
  const state = value => { document.pointerLockElement = value; event(document, 'pointerlockchange'); };
  return { api: window.campZPointerLock, document, coarse, canvas, button, prompt, error, state,
    attempts: () => requests, releases: () => releases, focus: () => focus, fail: () => { reject = true; } };
}
(async () => {
  const t = fixture();
  const changes = [];
  t.api.observe((locked, available) => changes.push([locked, available]));
  assert.deepEqual(changes, [[false,true]]);
  t.api.setGameplay(true);
  assert.equal(t.prompt.hidden, false);
  click(t.button);
  await Promise.resolve();
  assert.equal(t.attempts(), 1);
  click(t.button);
  assert.equal(t.attempts(), 1, 'a pending request is not started twice');
  assert.equal(t.prompt.hidden, false, 'resolved request is not a grant');
  t.state({});
  assert.equal(t.prompt.hidden, false, 'lock must be the game canvas');
  t.state(t.canvas);
  assert.equal(t.prompt.hidden, true);
  assert.equal(t.focus(), 2, "focus the game canvas in the gesture, then after the actual grant");
  t.state(null);
  assert.equal(t.prompt.hidden, false);
  assert.equal(t.attempts(), 1, 'loss never re-requests lock');
  t.api.setGameplay(false);
  assert.equal(t.prompt.hidden, true, 'menus suppress recovery');
  click(t.button);
  assert.equal(t.attempts(), 1, 'a stale click behind a menu cannot capture');
  t.api.setGameplay(true);
  t.fail();
  event(t.button, 'click');
  assert.equal(t.attempts(), 1, 'untrusted clicks cannot start a request');
  assert.equal(tab(t.document, {shiftKey: true}), true, 'leave reverse navigation alone');
  assert.equal(tab(t.document), false, 'capture Tab from the HTML prompt before game input');
  assert.equal(t.attempts(), 2);
  await Promise.resolve();
  await Promise.resolve();
  assert.equal(t.prompt.hidden, false);
  assert.equal(t.error.hidden, false, 'a rejected capture stays recoverable');
  t.coarse.matches = true;
  event(t.coarse, 'change');
  assert.deepEqual(changes.at(-1), [false, false]);
  assert.equal(t.prompt.hidden, true);
  const touch = fixture(1);
  touch.api.setGameplay(true);
  click(touch.button);
  assert.equal(touch.prompt.hidden, true);
  assert.equal(touch.attempts(), 0);
  console.log('PASS pointerlockchange, canvas identity, menus, denial, and touch bypass');
})().catch(error => { console.error(error); process.exitCode = 1; });
