import test from 'node:test';
import assert from 'node:assert/strict';
import { Room, MOST } from '../src/calls.js';

test('eight-person signaling: cap, sender identity, departure and rejoin', () => {
  const room = new Room();
  const peers = Array.from({ length: 9 }, () => {
    const log = [];
    return { log, send: text => log.push(JSON.parse(text)), close: () => {} };
  });
  const ids = peers.slice(0, 8).map(peer => room.enter(peer, []));
  assert.equal(MOST, 8);
  assert.equal(room.size, 8);
  assert.equal(new Set(ids).size, 8);
  assert.equal(room.enter(peers[8], []), null);
  assert.deepEqual(peers[7].log[0].people, ids.slice(0, 7));
  room.pass(ids[0], JSON.stringify({ kind: 'sdp', type: 'offer', to: ids[7], from: ids[1], sdp: 'test offer' }));
  assert.deepEqual(peers[7].log.at(-1), { kind: 'sdp', type: 'offer', sdp: 'test offer', from: ids[0], to: ids[7] });
  room.leave(ids[1]);
  assert.equal(room.size, 7);
  assert.deepEqual(peers[0].log.at(-1), { kind: 'left', who: ids[1] });
  assert.ok(room.enter(peers[8], []));
  assert.equal(room.size, 8);
});
