// Lets calls work on your own computer, the way worker.js does it on Cloudflare. For testing only.
import { MOST, Room } from './calls.js';

export async function callsOn(server, app) {
  const { WebSocketServer } = await import('ws');
  const rooms = new Map();
  const doors = new WebSocketServer({ noServer: true, maxPayload: 300_000 });
  server.on('upgrade', async (req, socket, head) => {
    const no = (status, text) => socket.end(`HTTP/1.1 ${status} No\r\ncontent-type: application/json\r\ncontent-length: ${Buffer.byteLength(text)}\r\nconnection: close\r\n\r\n${text}`);
    if (req.url !== '/v1/call') return no(404, '{}');
    const { room: name, iceServers, problem } = await app.joinCall(new Request('http://x/v1/call', { headers: { authorization: req.headers.authorization ?? '', 'x-call': req.headers['x-call'] ?? '' } }));
    if (problem) return no(problem.status, await problem.text());
    const room = rooms.get(name) ?? new Room();
    rooms.set(name, room);
    if (room.size >= MOST) return no(409, '{"error":"call_full"}');
    doors.handleUpgrade(req, socket, head, (ws) => {
      const id = room.enter({ send: (t) => ws.send(t), close: (c) => ws.close(c) }, iceServers);
      if (!id) return ws.close(1013);
      ws.on('message', (data, binary) => (binary ? ws.close(1003) : room.pass(id, data.toString())));
      ws.on('error', () => {});
      ws.on('close', () => { room.leave(id); if (!room.size) rooms.delete(name); });
    });
  });
  return rooms;
}
