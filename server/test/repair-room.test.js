import test from 'node:test';
import assert from 'node:assert/strict';
import { Room, MOST } from '../src/calls.js';

test('four-person signaling: cap, sender identity, departure and rejoin', () => {
  const room = new Room();
  const peers = Array.from({ length: 5 }, () => {
    const log = [];
    return { log, send: text => log.push(JSON.parse(text)), close: () => {} };
  });
  const ids = peers.slice(0, 4).map(peer => room.enter(peer, []));
  assert.equal(MOST, 4);
  assert.equal(room.size, 4);
  assert.equal(new Set(ids).size, 4);
  assert.equal(room.enter(peers[4], []), null);
  assert.deepEqual(peers[3].log[0].people, ids.slice(0, 3));
  room.pass(ids[0], JSON.stringify({ kind: 'sdp', type: 'offer', to: ids[3], from: ids[1], sdp: 'test offer' }));
  assert.deepEqual(peers[3].log.at(-1), { kind: 'sdp', type: 'offer', sdp: 'test offer', from: ids[0], to: ids[3] });
  room.leave(ids[1]);
  assert.equal(room.size, 3);
  assert.deepEqual(peers[0].log.at(-1), { kind: 'left', who: ids[1] });
  assert.ok(room.enter(peers[4], []));
  assert.equal(room.size, 4);
});
