import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'line.dart';
import 'path.dart';
import 'signaling.dart';

typedef MakeConnection = Future<RTCPeerConnection> Function(Map<String, dynamic> settings);

/// How large the picture is that goes to each of the others. A device sends its own picture once for every other person,
/// so with more people each one gets a smaller one. The sound stays as it is.
class PictureSize {
  const PictureSize(this.height, this.framesPerSecond, this.bitsPerSecond);
  final int height, framesPerSecond, bitsPerSecond;

  /// As large as the camera and the line allow.
  static const full = PictureSize(0, 30, 4000000);

  /// With eight people that is seven times 250,000 bits a second, less than 2 million, which a usual mobile line can send.
  static PictureSize forOthers(int others) => others <= 3
      ? full
      : others <= 5
      ? const PictureSize(360, 20, 450000)
      : const PictureSize(270, 15, 250000);

  /// By how much a camera of this height is made smaller. The engine can't make a picture larger.
  double scaleFrom(int camera) => height == 0 || camera <= height ? 1 : camera / height;
}

class _Link {
  _Link(this.id, this.pc, {required this.iCalled});
  final String id;
  final RTCPeerConnection pc;
  final bool iCalled;
  bool described = false, failed = false, gone = false;
  String? theirs;

  /// The size my picture has on this connection. Null as long as nothing was changed.
  PictureSize? size;
  final early = <RTCIceCandidate>[];
}

/// The second empty piece: one connection to each other person in the call.
///
/// The one who comes in calls everyone who is already there. Only the one who
/// called may call again when a connection breaks, so two devices never talk
/// across each other.
class Links implements SdpIceNegotiator {
  Links({required this.send, this.mine, this.make = createPeerConnection});

  /// Hands a message to the server line.
  final Future<void> Function(Map<String, dynamic>) send;

  /// My own camera and microphone. Without them I can still see and hear the others.
  final MediaStream? mine;
  final MakeConnection make;

  final _links = <String, _Link>{};
  final _streams = StreamController<(String, MediaStream)>.broadcast();
  final _left = StreamController<String>.broadcast();
  final _states = StreamController<(String, RTCPeerConnectionState)>.broadcast();
  List<Map<String, dynamic>> _iceServers = const [];
  bool _relayOnly = false, _closed = false;
  Future<void> _turn = Future.value();

  /// Someone's picture and sound arrived, with the number of who it is.
  Stream<(String, MediaStream)> get streams => _streams.stream;

  /// Someone is gone.
  Stream<String> get left => _left.stream;
  Stream<(String, RTCPeerConnectionState)> get states => _states.stream;
  Iterable<String> get people => _links.keys;
  bool get canRelay => _iceServers.any((s) => '${s['urls']}'.startsWith('turn'));

  /// Which path the connection really takes: 'relay', or something else for straight.
  Future<String?> pathTo(String id) async {
    final all = {for (final r in await _links[id]?.pc.getStats() ?? <StatsReport>[]) r.id: r};
    for (final r in all.values.where((r) => r.type == 'candidate-pair')) {
      if (r.values['nominated'] == true && r.values['state'] == 'succeeded') {
        return all[r.values['localCandidateId']]?.values['candidateType'] as String?;
      }
    }
    return null;
  }

  /// For the tests: the connection itself.
  RTCPeerConnection? connection(String id) => _links[id]?.pc;

  // One thing at a time, in the order it came in.
  Future<T> _inOrder<T>(Future<T> Function() work) {
    final done = _turn.then((_) => work());
    _turn = done.then((_) {}, onError: (_) {});
    return done;
  }

  Map<String, dynamic> get _settings => {
    'iceServers': _iceServers,
    'sdpSemantics': 'unified-plan',
    // Relay only makes sense if there is one. Without it that would cut every path.
    if (_relayOnly && canRelay) 'iceTransportPolicy': 'relay',
  };

  Future<_Link> _link(String id, {required bool iCalled}) async {
    final link = _Link(id, await make(_settings), iCalled: iCalled);
    final pc = link.pc;
    _links[id] = link;
    pc.onIceCandidate = (c) {
      if (link.gone || (c.candidate ?? '').isEmpty) return;
      unawaited(send({'kind': 'ice', ...IceCandidatePayload(candidate: c.candidate!, sdpMid: c.sdpMid, sdpMLineIndex: c.sdpMLineIndex, toPeerId: id).toJson()}));
    };
    pc.onTrack = (e) {
      if (!link.gone && e.streams.isNotEmpty) _streams.add((id, e.streams.first));
    };
    pc.onConnectionState = (s) {
      if (link.gone) return;
      link.failed = s == RTCPeerConnectionState.RTCPeerConnectionStateFailed;
      // Some engines only know their settings once the connection stands.
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) unawaited(_inOrder(_fit));
      _states.add((id, s));
    };
    final own = mine?.getTracks() ?? const <MediaStreamTrack>[];
    for (final t in own) {
      await pc.addTrack(t, mine!);
    }
    if (iCalled) {
      for (final (name, kind) in [('audio', RTCRtpMediaType.RTCRtpMediaTypeAudio), ('video', RTCRtpMediaType.RTCRtpMediaTypeVideo)]) {
        if (!own.any((t) => t.kind == name)) {
          await pc.addTransceiver(kind: kind, init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
        }
      }
    }
    return link;
  }

  /// The shorter side of what my camera gives, as far as the engine says it.
  int get _camera {
    try {
      final s = mine!.getVideoTracks().first.getSettings();
      final sides = [for (final n in [s['width'], s['height']]) if (n is num && n > 0) n.toInt()]..sort();
      if (sides.isNotEmpty) return sides.first;
    } on Object {
      // Not every engine tells.
    }
    return 720;
  }

  /// Gives my picture the size that suits the number of people, on every connection. Called whenever somebody comes or goes.
  Future<void> _fit() async {
    if (_closed || (mine?.getVideoTracks().isEmpty ?? true)) return;
    final size = PictureSize.forOthers(_links.length);
    for (final link in _links.values.toList()) {
      if (link.gone || link.size == size || (link.size == null && size == PictureSize.full)) continue;
      try {
        for (final sender in await link.pc.getSenders()) {
          if (sender.track?.kind != 'video') continue;
          final p = sender.parameters, parts = p.encodings;
          if (parts == null || parts.isEmpty) continue;
          for (final e in parts) {
            e
              ..maxBitrate = size.bitsPerSecond
              ..maxFramerate = size.framesPerSecond
              ..scaleResolutionDownBy = size.scaleFrom(_camera);
          }
          if (await sender.setParameters(p)) link.size = size;
        }
      } on Object {
        // The engine makes the picture smaller by itself when the line can't keep up. The call goes on.
      }
    }
  }

  /// With [comesBack] the person stays in the call and only the connection is made new.
  Future<void> _drop(String id, {bool comesBack = false}) async {
    final link = _links.remove(id);
    if (link == null) return;
    link.gone = true;
    await link.pc.close();
    await link.pc.dispose();
    if (!comesBack && !_left.isClosed) _left.add(id);
  }

  /// Every connection carries its own number in its description.
  static String? _numberOf(String sdp) => RegExp(r'^o=\S+ (\S+)', multiLine: true).firstMatch(sdp)?[1];

  Future<void> _describe(_Link link, RTCSessionDescription d) async {
    // Sent first, because the finder starts sending addresses the moment it is set here.
    await send({'kind': 'sdp', ...SessionDescription(type: SdpType.values.byName(d.type!), sdp: d.sdp!, toPeerId: link.id).toJson()});
    await link.pc.setLocalDescription(d);
  }

  Future<void> _heard(_Link link, SessionDescription d) async {
    await link.pc.setRemoteDescription(RTCSessionDescription(d.sdp, d.type.name));
    link.described = true;
    link.theirs = _numberOf(d.sdp);
    for (final c in link.early) {
      await link.pc.addCandidate(c);
    }
    link.early.clear();
  }

  @override
  Future<void> welcome(List<String> peerIds, List<Map<String, dynamic>> iceServers) => _inOrder(() async {
    if (_closed) return;
    // One address each, because on Windows and Linux the engine keeps only the last of a list.
    _iceServers = [
      for (final s in iceServers)
        for (final u in [s['urls'] ?? s['url']].expand((u) => u is List ? u : [u]))
          {...s, 'urls': u}..remove('url'),
    ];
    // After a broken line everyone has a new number, so the old connections end here.
    for (final id in _links.keys.toList()) {
      await _drop(id);
    }
    for (final id in peerIds) {
      final link = await _link(id, iCalled: true);
      await _describe(link, await link.pc.createOffer());
    }
    await _fit();
  });

  @override
  Future<void> handleOffer(SessionDescription offer) => _inOrder(() async {
    final id = offer.fromPeerId;
    if (_closed || id == null) return;
    final known = _links[id];
    // I called this person, so an offer from them would be talking across each other.
    if (known != null && known.iCalled) return;
    // The caller made a new connection, for example over the relay, so the old one ends here.
    final again = known != null && known.theirs != _numberOf(offer.sdp);
    if (again) await _drop(id, comesBack: true);
    final link = known != null && !again ? known : await _link(id, iCalled: false);
    await _heard(link, offer);
    await _describe(link, await link.pc.createAnswer());
    await _fit();
  });

  @override
  Future<void> handleAnswer(SessionDescription answer) => _inOrder(() async {
    final link = _links[answer.fromPeerId];
    if (link == null || !link.iCalled) return;
    await _heard(link, answer);
    await _fit();
  });

  @override
  Future<void> addIceCandidate(IceCandidatePayload candidate) => _inOrder(() async {
    final link = _links[candidate.fromPeerId];
    if (link == null) return;
    final c = RTCIceCandidate(candidate.candidate, candidate.sdpMid, candidate.sdpMLineIndex);
    link.described ? await link.pc.addCandidate(c) : link.early.add(c);
  });

  @override
  Future<void> restartIce({bool forceRelay = false}) => _inOrder(() async {
    if (_closed) return;
    final change = forceRelay != _relayOnly;
    _relayOnly = forceRelay;
    for (final link in _links.values.toList()) {
      if (!link.iCalled) continue;
      if (change) {
        // A new connection, because on Windows and Linux the engine can't change the path of one that stands.
        await _drop(link.id, comesBack: true);
        final next = await _link(link.id, iCalled: true);
        await _describe(next, await next.pc.createOffer());
      } else if (link.failed) {
        await link.pc.restartIce();
        await _describe(link, await link.pc.createOffer());
      }
    }
  });

  @override
  Future<void> peerLeft(String peerId) => _inOrder(() async {
    await _drop(peerId);
    await _fit();
  });

  @override
  Future<void> close() => _inOrder(() async {
    if (_closed) return;
    _closed = true;
    for (final id in _links.keys.toList()) {
      await _drop(id);
    }
    await _streams.close();
    await _left.close();
    await _states.close();
  });
}

/// Puts the three pieces together with Carl's handler: one call, from joining to hanging up.
class Call {
  Call._(this.handler, this.links, this.line);

  final WebRtcSignalingHandler handler;
  final Links links;
  final ServerLine line;
  late final StreamSubscription<Object?> _watch;

  static Call create({MediaStream? mine, ServerLine? line, MakeConnection make = createPeerConnection}) {
    final l = line ?? ServerLine();
    final links = Links(send: l.send, mine: mine, make: make);
    final call = Call._(
      WebRtcSignalingHandler(transport: l, negotiator: links, transitionStrategy: const PathChoice()),
      links,
      l,
    );
    call._watch = links.states.listen((s) {
      switch (s.$2) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          call.handler.reportIceSuccess();
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          unawaited(call.handler.reportIceFailure(peerCount: links.people.length + 1));
        default:
      }
    });
    return call;
  }

  /// [server] is the address of B²'s server, [token] who you are, [call] the invitation.
  Future<void> join(Uri server, {required String token, required String call}) => handler.initialize(
    server.replace(scheme: server.scheme == 'http' ? 'ws' : 'wss', path: '/v1/call'),
    headers: {'authorization': 'Bearer $token', 'x-call': call},
  );

  Future<void> hangUp() async {
    await _watch.cancel();
    await handler.dispose();
  }
}
