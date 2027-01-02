import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../public/download.js', import.meta.url), 'utf8');
const tick = () => new Promise(resolve => setImmediate(resolve));
function element() {
  return {
    checked: false, disabled: false, children: [], dataset: {}, listeners: {}, textContent: '',
    addEventListener(name, cb) { this.listeners[name] = cb; },
    replaceChildren(...children) { this.children = children; }, append(...children) { this.children.push(...children); },
    fire(name, event = {}) { return this.listeners[name]?.(event); },
  };
}
async function harness({ fail = false, targets = [{platform: 'Android', url: 'https://example.test/release.apk'}] } = {}) {
  const nodes = Object.fromEntries(['downloadAgree', 'downloadChoices', 'downloadStatus', 'language', 'downloadAcknowledgement', 'legalUpdated', 'post'].map(x => [x, element()]));
  const terms = element(), privacy = element(); terms.dataset.legal = 'terms'; privacy.dataset.legal = 'privacy';
  const document = Object.assign(element(), {querySelectorAll: () => [terms, privacy], createElement: element});
  const navigation = [];
  const legal = {version: 'draft-2027-01-02b', updated: '2027-01-02', updatedLabel: 'Last updated', acknowledgement: 'I have read and agree', unavailable: 'Not available', terms: [['Terms', 'words']], privacy: [['Privacy', 'words']], address: ['Operator']};
  const context = vm.createContext({$: x => nodes[x], document, URL, language: 'en', ready: Promise.resolve(), T: k => k, location: {origin: 'https://example.test', assign: url => navigation.push(url)}, addEventListener() {}, read: async () => {if (fail) throw Error('offline'); return legal;}, fetch: async () => ({ok: true, json: async () => targets})});
  vm.runInContext(source, context); await tick();
  return {nodes, document, context, navigation};
}
test('unchecked blocks navigation, explicit acknowledgement enables it, unchecking blocks again', async () => {
  const {nodes, navigation} = await harness();
  const b = nodes.downloadChoices.children[0];
  assert.equal(b.disabled, true); b.fire('click'); assert.deepEqual(navigation, []);
  nodes.downloadAgree.checked = true; nodes.downloadAgree.fire('change'); assert.equal(b.disabled, false);
  b.fire('click'); assert.deepEqual(navigation, ['https://example.test/release.apk']);
  nodes.downloadAgree.checked = false; nodes.downloadAgree.fire('change'); assert.equal(b.disabled, true); b.fire('click'); assert.equal(navigation.length, 1);
});
test('language changes invalidate the previous acceptance and even old button handlers', async () => {
  const {nodes, navigation, context, document} = await harness();
  const b = nodes.downloadChoices.children[0]; nodes.downloadAgree.checked = true; nodes.downloadAgree.fire('change');
  nodes.language.fire('change'); context.language = 'de'; document.fire('language'); await tick();
  assert.equal(nodes.downloadAgree.checked, false); assert.equal(nodes.downloadChoices.children[0].disabled, true);
  b.fire('click'); assert.deepEqual(navigation, []);
});
test('missing legal text and empty or unsafe download targets fail closed', async () => {
  const failed = await harness({fail: true}); assert.equal(failed.nodes.downloadAgree.disabled, true); assert.equal(failed.nodes.downloadChoices.children.length, 0);
  const empty = await harness({targets: []}); assert.equal(empty.nodes.downloadChoices.children.length, 0);
  const bad = await harness({targets: [{platform: 'Bad', url: 'javascript:alert(1)'}]}); assert.equal(bad.nodes.downloadChoices.children.length, 0);
});
