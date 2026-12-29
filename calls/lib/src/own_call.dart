import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'line.dart';
import 'links.dart';
import 'signaling.dart';

enum CallStage { out, starting, inside }

/// What went wrong, for the screen to put into words.
enum CallTrouble { full, over, signedOut, noWay, server }

/// One video call as the app sees it: start or join, who is there, microphone, camera, hang up.
class OwnCall extends ChangeNotifier {
  OwnCall({
    required this.server,
    required this.token,
    required this.invite,
    this.keepAwake,
    this.openDevices = cameraAndMicrophone,
    this.create = Call.create,
  });

  /// B²'s server, or null as long as there is none.
  final Uri? Function() server;
  final String? Function() token;

  /// Asks the server for a new invitation.
  final Future<String> Function() invite;

  /// Keeps the screen on, because a phone that falls asleep drops the call.
  final Future<void> Function(bool on)? keepAwake;
  final Future<MediaStream?> Function() openDevices;
  final Call Function({MediaStream? mine}) create;

  CallStage stage = CallStage.out;
  CallTrouble? trouble;
  String invitation = '';

  /// My own picture and sound. Null when the camera and the microphone can't be used.
  MediaStream? mine;
  bool devicesRefused = false;

  /// The line to the server is up. While it is mended, the call shows "connecting".
  bool connected = false;
  bool microphone = true, camera = true;

  Call? _call;
  final _streams = <String, MediaStream>{};
  final _watch = <StreamSubscription<Object?>>[];
  int _turn = 0;
  bool _gone = false;

  bool get possible => server() != null;
  bool get hasCamera => mine?.getVideoTracks().isNotEmpty ?? false;
  bool get hasMicrophone => mine?.getAudioTracks().isNotEmpty ?? false;

  /// Everyone else, with their picture as soon as it is there.
  Map<String, MediaStream?> get others => {for (final id in _call?.links.people ?? const <String>[]) id: _streams[id]};

  /// The call underneath, for the test with the real engine.
  Call? get call => _call;

  /// An invitation can be pasted with the words around it.
  static String? invitationIn(String words) => RegExp(r'[0-9a-f]{32}\.\d{13}\.[0-9a-f]{32}').firstMatch(words)?[0];

  Future<void> start() => _enter(null);
  Future<void> join(String words) => _enter(words);

  Future<void> _enter(String? words) async {
    if (stage != CallStage.out) return;
    final to = server(), me = token();
    if (to == null) return _say(CallTrouble.server);
    if (me == null) return _say(CallTrouble.signedOut);
    if (words != null && invitationIn(words) == null) return _say(CallTrouble.over);
    final turn = ++_turn;
    stage = CallStage.starting;
    trouble = null;
    _tell();
    try {
      final ticket = words == null ? await invite() : invitationIn(words)!;
      if (turn != _turn) return;
      final own = await openDevices();
      if (turn != _turn) return _shut(own);
      mine = own;
      devicesRefused = own == null || own.getAudioTracks().isEmpty || own.getVideoTracks().isEmpty;
      invitation = ticket;
      final call = _call = create(mine: own);
      _watch.addAll([
        call.links.streams.listen((s) {
          _streams[s.$1] = s.$2;
          _tell();
        }),
        call.links.left.listen((id) {
          _streams.remove(id);
          _tell();
        }),
        call.links.states.listen((s) {
          if (s.$2 == RTCPeerConnectionState.RTCPeerConnectionStateConnected) trouble = null;
          _tell();
        }),
        call.handler.events.listen(_heard),
      ]);
      stage = CallStage.inside;
      _tell();
      unawaited(_quietly(() async => keepAwake?.call(true)));
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) unawaited(_quietly(() => Helper.setSpeakerphoneOn(true)));
      await call.join(to, token: me, call: ticket);
    } on Object {
      if (turn == _turn) await _end(CallTrouble.server);
    }
  }

  void _heard(SignalingEvent e) {
    switch (e) {
      case ConnectionStateChangedEvent(:final current):
        connected = current == SignalingConnectionState.connected;
        if (current == SignalingConnectionState.failed) {
          unawaited(_end(switch (_call?.line.refusal) {
            409 => CallTrouble.full,
            404 => CallTrouble.over,
            401 => CallTrouble.signedOut,
            _ => CallTrouble.server,
          }));
        }
        _tell();
      case SignalingErrorEvent(error: NoWayThrough()):
        _say(CallTrouble.noWay);
      default:
        // Someone came: they show up before their picture does.
        _tell();
    }
  }

  void setMicrophone(bool on) {
    microphone = on;
    for (final t in mine?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = on;
    }
    _tell();
  }

  void setCamera(bool on) {
    camera = on;
    for (final t in mine?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = on;
    }
    _tell();
  }

  /// From the front camera of a phone to the one on the back.
  Future<void> otherCamera() async {
    final t = mine?.getVideoTracks().firstOrNull;
    if (t != null) await _quietly(() => Helper.switchCamera(t));
  }

  Future<void> hangUp() => _end(null);

  Future<void> _end(CallTrouble? why) async {
    if (stage == CallStage.out) return;
    _turn++;
    final call = _call, own = mine;
    _call = null;
    mine = null;
    stage = CallStage.out;
    trouble = why;
    invitation = '';
    connected = devicesRefused = false;
    microphone = camera = true;
    _streams.clear();
    for (final w in _watch) {
      unawaited(w.cancel());
    }
    _watch.clear();
    _tell();
    // The camera's light goes out first, whatever happens with the rest.
    await _shut(own);
    await _quietly(() async => keepAwake?.call(false));
    if (call != null) await _quietly(call.hangUp);
  }

  static Future<void> _shut(MediaStream? s) async {
    if (s == null) return;
    for (final t in s.getTracks()) {
      await _quietly(t.stop);
    }
    await _quietly(s.dispose);
  }

  static Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } on Object {
      // Nothing the user could do about it.
    }
  }

  void _say(CallTrouble t) {
    trouble = t;
    _tell();
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    unawaited(hangUp());
    _gone = true;
    super.dispose();
  }
}

/// Asks for both. Without the camera there is still the microphone, and without both the user can still watch and listen.
Future<MediaStream?> cameraAndMicrophone() async {
  for (final wish in <Map<String, dynamic>>[
    {
      'audio': true,
      // Up to 1080p. The engine makes it smaller by itself when the line or the device can't keep up.
      'video': {'facingMode': 'user', 'width': {'ideal': 1920}, 'height': {'ideal': 1080}, 'frameRate': {'ideal': 30}},
    },
    {'audio': true, 'video': false},
    {'audio': false, 'video': {'facingMode': 'user'}},
  ]) {
    try {
      return await navigator.mediaDevices.getUserMedia(wish);
    } on Object {
      // The next wish asks for less.
    }
  }
  return null;
}
