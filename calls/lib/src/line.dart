import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'signaling.dart';

/// The first empty piece: the line to B²'s server. It only carries who is
/// there and how to reach them, never picture or sound.
///
/// Who you are goes in the headers, never in the address, because addresses
/// end up in logs.
class ServerLine implements SignalingTransport {
  ServerLine({this.open = _open, Duration Function(int tries)? pause}) : _pause = pause ?? _wait;

  final Future<WebSocket> Function(Uri, Map<String, String>?) open;
  final Duration Function(int) _pause;

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _states = StreamController<SignalingConnectionState>.broadcast();
  WebSocket? _socket;
  bool _hungUp = false, _wasIn = false;

  /// Why the server said no, as a number: 401 not signed in, 404 the call is
  /// over, 409 the call is full.
  int? refusal;

  static Future<WebSocket> _open(Uri to, Map<String, String>? headers) =>
      WebSocket.connect('$to', headers: headers).timeout(const Duration(seconds: 10));

  // 1, 2, 4, 8, then every 15 seconds, and never everyone at the same moment.
  static Duration _wait(int tries) =>
      Duration(milliseconds: min(15000, 1000 << min(tries, 4)) + Random().nextInt(500));

  @override
  Stream<Map<String, dynamic>> get incomingMessages => _messages.stream;
  @override
  Stream<SignalingConnectionState> get connectionStateStream => _states.stream;

  void _say(SignalingConnectionState s) {
    if (!_states.isClosed) _states.add(s);
  }

  @override
  Future<void> connect(Uri endpoint, {Map<String, String>? headers}) async {
    // Your sign-in goes over this line, so it has to be locked. Only a test on this same device may do without.
    if (endpoint.scheme != 'wss' && !const {'localhost', '127.0.0.1'}.contains(endpoint.host)) {
      throw ArgumentError('The line to the server must be locked (wss)');
    }
    _say(SignalingConnectionState.connecting);
    await _dial(endpoint, headers, 0);
  }

  Future<void> _dial(Uri endpoint, Map<String, String>? headers, int tries) async {
    while (!_hungUp) {
      try {
        final s = await open(endpoint, headers);
        if (_hungUp) return unawaited(s.close());
        // Notices within a minute that the network is gone.
        s.pingInterval = const Duration(seconds: 20);
        _socket = s;
        _wasIn = true;
        final up = Stopwatch()..start();
        s.listen(
          _read,
          onError: (_) {},
          onDone: () {
            _socket = null;
            if (_hungUp) return;
            _say(SignalingConnectionState.reconnecting);
            // A line that breaks right away counts as a failed try, so it can't go round in circles.
            final next = up.elapsed > const Duration(seconds: 30) ? 0 : tries + 1;
            unawaited(Future.delayed(_pause(next), () => _dial(endpoint, headers, next)));
          },
          cancelOnError: false,
        );
        return _say(SignalingConnectionState.connected);
      } on Object catch (e) {
        if (_hungUp) return;
        final no = e is WebSocketException ? e.httpStatusCode : null;
        if (no != null && no >= 400 && no < 500 && no != 429 && !(no == 409 && _wasIn)) {
          // The server said no. Asking again won't change that. Except "full" after a broken line:
          // that is my own old place, which is free again in a moment.
          refusal = no;
          return _say(SignalingConnectionState.failed);
        }
        _say(SignalingConnectionState.reconnecting);
        await Future.delayed(_pause(tries++));
      }
    }
  }

  void _read(dynamic data) {
    try {
      final m = jsonDecode(data as String);
      if (m is Map<String, dynamic>) _messages.add(m);
    } on Object {
      // Not one of ours.
    }
  }

  /// While the line is broken nothing can be sent. Once it is back everyone
  /// is called again from the start, so nothing old has to be kept.
  @override
  Future<void> send(Map<String, dynamic> payload) async => _socket?.add(jsonEncode(payload));

  @override
  Future<void> disconnect() async {
    if (_hungUp) return;
    _hungUp = true;
    await _socket?.close().timeout(const Duration(seconds: 2), onTimeout: () => null);
    _say(SignalingConnectionState.disconnected);
    await _states.close();
    await _messages.close();
  }
}
