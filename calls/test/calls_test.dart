import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:calls/calls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Writes down what is asked of it. The real engine is tried in integration_test.
class FakePc implements RTCPeerConnection {
  FakePc(this.settings);
  Map<String, dynamic> settings;
  final log = <String>[];
  @override
  void Function(RTCIceCandidate)? onIceCandidate;
  @override
  void Function(RTCTrackEvent)? onTrack;
  @override
  void Function(RTCPeerConnectionState)? onConnectionState;
  @override
  Future<RTCSessionDescription> createOffer([Map<String, dynamic>? c]) async => RTCSessionDescription('o', 'offer');
  @override
  Future<RTCSessionDescription> createAnswer([Map<String, dynamic>? c]) async => RTCSessionDescription('a', 'answer');
  @override
  Future<void> setLocalDescription(RTCSessionDescription d) async => log.add('local ${d.type}');
  @override
  Future<void> setRemoteDescription(RTCSessionDescription d) async => log.add('remote ${d.type}');
  @override
  Future<void> addCandidate(RTCIceCandidate c) async => log.add('address ${c.candidate}');
  @override
  Future<void> restartIce() async => log.add('again');
  @override
  Future<void> setConfiguration(Map<String, dynamic> s) async => settings = s;
  @override
  Future<void> close() async => log.add('closed');
  @override
  Future<void> dispose() async {}
  @override
  Future<RTCRtpTransceiver> addTransceiver({MediaStreamTrack? track, RTCRtpMediaType? kind, RTCRtpTransceiverInit? init}) async {
    log.add('ready for ${kind == RTCRtpMediaType.RTCRtpMediaTypeAudio ? 'audio' : 'video'}');
    return _NoTransceiver();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoTransceiver implements RTCRtpTransceiver {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

const turn = [
  {'urls': ['turn:x'], 'username': 'u', 'credential': 'p'},
];
const failedState = RTCPeerConnectionState.RTCPeerConnectionStateFailed;
const connectedState = RTCPeerConnectionState.RTCPeerConnectionStateConnected;
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

/// A little server that remembers what came in.
class Desk {
  late final HttpServer http;
  final lines = <WebSocket>[];
  final got = <Map<String, dynamic>>[];
  final heads = <HttpHeaders>[];
  Uri? asked;
  int? refuse;
  static Future<Desk> open() async {
    final d = Desk()..http = await HttpServer.bind('127.0.0.1', 0);
    d.http.listen((r) async {
      d.asked = r.uri;
      d.heads.add(r.headers);
      if (d.refuse != null) {
        r.response.statusCode = d.refuse!;
        return unawaited(r.response.close());
      }
      final ws = await WebSocketTransformer.upgrade(r);
      d.lines.add(ws);
      ws.listen((m) => d.got.add(jsonDecode(m as String) as Map<String, dynamic>));
    });
    return d;
  }

  Uri get at => Uri.parse('http://127.0.0.1:${http.port}');
  void say(Map<String, dynamic> m) => lines.last.add(jsonEncode(m));
}

void main() {
  late Desk desk;
  late List<FakePc> pcs;
  late Call call;
  setUp(() async {
    desk = await Desk.open();
    pcs = [];
    call = Call.create(
      line: ServerLine(pause: (_) => const Duration(milliseconds: 10)),
      make: (s) async {
        pcs.add(FakePc(s));
        return pcs.last;
      },
    );
  });
  tearDown(() async {
    await call.hangUp();
    await desk.http.close(force: true);
  });
  Future<void> join() async {
    await call.join(desk.at, token: 'secret', call: 'ticket');
    await settle();
  }

  Future<void> welcome([List<String> people = const ['b'], List<Object> ice = turn]) async {
    desk.say({'kind': 'welcome', 'you': 'me', 'people': people, 'iceServers': ice});
    await settle();
  }

  test('who you are goes in the headers, never in the address', () async {
    await join();
    expect(desk.asked.toString(), '/v1/call');
    expect(desk.heads.single.value('authorization'), 'Bearer secret');
    expect(desk.heads.single.value('x-call'), 'ticket');
    expect(call.handler.connectionState, SignalingConnectionState.connected);
  });

  test('an unlocked line to a server elsewhere is refused', () {
    expect(ServerLine().connect(Uri.parse('ws://example.com/v1/call')), throwsArgumentError);
  });

  test('the one who comes in calls everyone, and addresses wait for the answer', () async {
    await join();
    await welcome(['b', 'c']);
    expect([for (final m in desk.got) '${m['kind']} ${m['type']} ${m['to']}'], ['sdp offer b', 'sdp offer c']);
    expect(pcs.first.log, ['ready for audio', 'ready for video', 'local offer']);
    desk.say({'kind': 'ice', 'candidate': 'one', 'sdpMid': '0', 'sdpMLineIndex': 0, 'from': 'b', 'to': 'me'});
    desk.say({'kind': 'sdp', 'type': 'answer', 'sdp': 'a', 'from': 'b', 'to': 'me'});
    desk.say({'kind': 'ice', 'candidate': 'two', 'from': 'b', 'to': 'me'});
    await settle();
    expect(pcs.first.log.skip(3), ['remote answer', 'address one', 'address two']);
    pcs.first.onIceCandidate!(RTCIceCandidate('mine', '0', 0));
    await settle();
    expect(desk.got.last, {'kind': 'ice', 'candidate': 'mine', 'sdpMid': '0', 'sdpMLineIndex': 0, 'to': 'b'});
  });

  test('someone who comes in later is answered, and closed when they leave', () async {
    await join();
    await welcome([]);
    expect(pcs, isEmpty);
    desk.say({'kind': 'sdp', 'type': 'offer', 'sdp': 'o', 'from': 'd', 'to': 'me'});
    await settle();
    expect(desk.got.single['type'], 'answer');
    expect(desk.got.single['to'], 'd');
    final gone = call.links.left.first;
    desk.say({'kind': 'left', 'who': 'd'});
    expect(await gone, 'd');
    expect(pcs.single.log.last, 'closed');
    expect(call.links.people, isEmpty);
  });

  test('a new connection from someone I know replaces the old one, a mended one does not', () async {
    await join();
    await welcome([]);
    Future<void> offer(String sdp) async {
      desk.say({'kind': 'sdp', 'type': 'offer', 'sdp': sdp, 'from': 'd', 'to': 'me'});
      await settle();
    }

    await offer('v=0\no=- 111 2 IN');
    await offer('v=0\no=- 111 3 IN');
    expect(pcs.length, 1);
    await offer('v=0\no=- 222 2 IN');
    expect(pcs.length, 2);
    expect(pcs.first.log.last, 'closed');
    expect(call.links.people, ['d']);
  });

  test('every address of the relay is used, one by one', () async {
    await join();
    await welcome(['b'], [
      {'urls': ['stun:a', 'stun:b']},
      {'urls': ['turn:c', 'turns:d'], 'username': 'u', 'credential': 'p'},
    ]);
    expect([for (final s in pcs.single.settings['iceServers'] as List) s['urls']], ['stun:a', 'stun:b', 'turn:c', 'turns:d']);
    expect((pcs.single.settings['iceServers'] as List).last['credential'], 'p');
  });

  test('two failures in a row go to the relay, but not when it worked in between', () async {
    await join();
    await welcome();
    final pc = pcs.single;
    pc.onConnectionState!(failedState);
    await settle();
    expect(pc.log.where((l) => l == 'again').length, 1);
    pc.onConnectionState!(connectedState);
    pc.onConnectionState!(failedState);
    await settle();
    expect(call.handler.currentMode, TransportMode.p2pMesh);
    expect(pc.settings.containsKey('iceTransportPolicy'), isFalse);
    expect(pc.log.where((l) => l == 'again').length, 2);
    var left = 0;
    call.links.left.listen((_) => left++);
    pc.onConnectionState!(failedState);
    await settle();
    expect(call.handler.currentMode, TransportMode.turnRelay);
    expect(pc.log.last, 'closed');
    expect(pcs.length, 2);
    expect(pcs.last.settings['iceTransportPolicy'], 'relay');
    expect(desk.got.last['type'], 'offer');
    expect(left, 0);
  });

  test('it stops trying in the end and says so', () async {
    await join();
    await welcome();
    final errors = <Object>[];
    call.handler.events.listen((e) {
      if (e is SignalingErrorEvent) errors.add(e.error);
    });
    for (var i = 0; i < 7; i++) {
      pcs.last.onConnectionState!(failedState);
      await settle();
    }
    expect(errors.single, isA<NoWayThrough>());
  });

  test('without a relay it never cuts off the straight path', () async {
    await join();
    await welcome(['b'], [
      {'urls': ['stun:x']},
    ]);
    await call.handler.transitionMode(TransportMode.turnRelay, reason: 'test');
    expect(pcs.last.settings.containsKey('iceTransportPolicy'), isFalse);
  });

  test('another person cannot change the path, and what is not built is refused', () async {
    await join();
    await welcome();
    final errors = <Object>[];
    call.handler.events.listen((e) {
      if (e is SignalingErrorEvent) errors.add(e.error);
    });
    desk.say({'kind': 'mode_switch', 'targetMode': 'turnRelay', 'from': 'b'});
    await settle();
    expect(call.handler.currentMode, TransportMode.p2pMesh);
    desk.say({'kind': 'mode_switch', 'targetMode': 'sfuRelay'});
    await settle();
    expect(call.handler.currentMode, TransportMode.p2pMesh);
    expect(errors.single, isA<UnsupportedError>());
  });

  test('a broken line mends itself and everyone is called again', () async {
    await join();
    await welcome();
    await desk.lines.last.close();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(desk.lines.length, 2);
    await welcome(['b2']);
    expect(pcs.first.log.last, 'closed');
    expect(call.links.people, ['b2']);
  });

  test('when the server says no it does not keep knocking', () async {
    desk.refuse = 409;
    await join();
    await settle();
    expect(desk.heads.length, 1);
    expect(call.line.refusal, 409);
    expect(call.handler.connectionState, SignalingConnectionState.failed);
  });
}
