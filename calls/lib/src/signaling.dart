// Carl's design for a call: who tells whom what, and when to change the path.
// Added to it: people coming and going, trying again, and the two repairs
// (old failures are forgotten once a connection stands; only the server may
// change the path for everyone).
import 'dart:async';

/// Transport topology modes for WebRTC sessions.
enum TransportMode {
  p2pMesh,
  turnRelay,
  sfuRelay,
}

/// Lifecycle states of the signaling connection.
enum SignalingConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  failed,
}

/// SDP payload types.
enum SdpType {
  offer,
  answer,
  pranswer,
  rollback,
}

/// Immutable SDP message wrapper.
class SessionDescription {
  final SdpType type;
  final String sdp;
  final String? fromPeerId;
  final String? toPeerId;

  const SessionDescription({
    required this.type,
    required this.sdp,
    this.fromPeerId,
    this.toPeerId,
  });

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'sdp': sdp,
        if (fromPeerId != null) 'from': fromPeerId,
        if (toPeerId != null) 'to': toPeerId,
      };
}

/// Immutable ICE candidate wrapper.
class IceCandidatePayload {
  final String candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;
  final String? fromPeerId;
  final String? toPeerId;

  const IceCandidatePayload({
    required this.candidate,
    this.sdpMid,
    this.sdpMLineIndex,
    this.fromPeerId,
    this.toPeerId,
  });

  Map<String, dynamic> toJson() => {
        'candidate': candidate,
        if (sdpMid != null) 'sdpMid': sdpMid,
        if (sdpMLineIndex != null) 'sdpMLineIndex': sdpMLineIndex,
        if (fromPeerId != null) 'from': fromPeerId,
        if (toPeerId != null) 'to': toPeerId,
      };
}

/// Base class for all signaling events emitted to listeners.
sealed class SignalingEvent {
  final DateTime timestamp;
  SignalingEvent({DateTime? timestamp}) : timestamp = timestamp ?? DateTime.now();
}

class ConnectionStateChangedEvent extends SignalingEvent {
  final SignalingConnectionState previous;
  final SignalingConnectionState current;
  final String? reason;

  ConnectionStateChangedEvent({
    required this.previous,
    required this.current,
    this.reason,
  });
}

class SdpReceivedEvent extends SignalingEvent {
  final SessionDescription description;
  SdpReceivedEvent(this.description);
}

class IceCandidateReceivedEvent extends SignalingEvent {
  final IceCandidatePayload candidate;
  IceCandidateReceivedEvent(this.candidate);
}

class ModeTransitionEvent extends SignalingEvent {
  final TransportMode fromMode;
  final TransportMode toMode;
  final String reason;

  ModeTransitionEvent({
    required this.fromMode,
    required this.toMode,
    required this.reason,
  });
}

class SignalingErrorEvent extends SignalingEvent {
  final Object error;
  final StackTrace? stackTrace;
  SignalingErrorEvent(this.error, [this.stackTrace]);
}

/// Abstract signaling transport (e.g., WebSocket, gRPC, Firebase).
abstract interface class SignalingTransport {
  Stream<Map<String, dynamic>> get incomingMessages;
  Stream<SignalingConnectionState> get connectionStateStream;
  Future<void> connect(Uri endpoint, {Map<String, String>? headers});
  Future<void> send(Map<String, dynamic> payload);
  Future<void> disconnect();
}

/// Abstract handler for SDP and ICE negotiation on the peer connection.
abstract interface class SdpIceNegotiator {
  Future<void> handleOffer(SessionDescription offer);
  Future<void> handleAnswer(SessionDescription answer);
  Future<void> addIceCandidate(IceCandidatePayload candidate);
  Future<void> restartIce({bool forceRelay = false});

  /// We are in: call everyone who is already there. Also comes after the line
  /// to the server broke and was mended.
  Future<void> welcome(List<String> peerIds, List<Map<String, dynamic>> iceServers);

  /// Someone hung up or lost the line.
  Future<void> peerLeft(String peerId);

  /// Hangs up.
  Future<void> close();
}

/// Strategy contract for evaluating and executing P2P -> TURN/SFU transitions.
abstract interface class TopologyTransitionStrategy {
  /// Determines whether the session should escalate from [currentMode].
  TransportMode? evaluateNextMode({
    required TransportMode currentMode,
    required int peerCount,
    required int consecutiveIceFailures,
    required bool isSymmetricNatDetected,
  });

  /// Executes server/client signaling needed to switch to [targetMode].
  Future<void> transitionTo({
    required TransportMode fromMode,
    required TransportMode targetMode,
    required SignalingTransport transport,
    required SdpIceNegotiator negotiator,
  });
}

/// Every path was tried and the two devices can't reach each other.
class NoWayThrough implements Exception {
  const NoWayThrough();
  @override
  String toString() => 'No way through to the other device';
}

/// Concrete orchestrator combining transport, negotiation, event emitters,
/// and mesh-to-relay state transitions.
class WebRtcSignalingHandler {
  final SignalingTransport transport;
  final SdpIceNegotiator negotiator;
  final TopologyTransitionStrategy transitionStrategy;

  final _eventController = StreamController<SignalingEvent>.broadcast();
  final _connectionStateController =
      StreamController<SignalingConnectionState>.broadcast();
  final _modeController = StreamController<TransportMode>.broadcast();

  StreamSubscription<Map<String, dynamic>>? _messageSub;
  StreamSubscription<SignalingConnectionState>? _stateSub;

  SignalingConnectionState _connectionState =
      SignalingConnectionState.disconnected;
  TransportMode _currentMode = TransportMode.p2pMesh;
  int _consecutiveIceFailures = 0;

  /// After this many failures in a row on the same path it stops trying.
  static const mostTries = 4;

  WebRtcSignalingHandler({
    required this.transport,
    required this.negotiator,
    required this.transitionStrategy,
  });

  /// Broadcast stream of all signaling events.
  Stream<SignalingEvent> get events => _eventController.stream;

  /// Stream of signaling connection state changes.
  Stream<SignalingConnectionState> get connectionStateStream =>
      _connectionStateController.stream;

  /// Stream of transport topology changes (p2pMesh -> turnRelay -> sfuRelay).
  Stream<TransportMode> get modeStream => _modeController.stream;

  SignalingConnectionState get connectionState => _connectionState;
  TransportMode get currentMode => _currentMode;

  Future<void> initialize(Uri endpoint, {Map<String, String>? headers}) async {
    _stateSub = transport.connectionStateStream.listen(_onConnectionState);
    _messageSub = transport.incomingMessages.listen(
      _onMessage,
      onError: (Object err, StackTrace st) =>
          _eventController.add(SignalingErrorEvent(err, st)),
    );
    await transport.connect(endpoint, headers: headers);
  }

  void _onConnectionState(SignalingConnectionState next) {
    if (next == _connectionState) return;
    final prev = _connectionState;
    _connectionState = next;
    _connectionStateController.add(next);
    _eventController.add(
      ConnectionStateChangedEvent(previous: prev, current: next),
    );
  }

  Future<void> _onMessage(Map<String, dynamic> message) async {
    try {
      final kind = message['kind'] as String?;
      switch (kind) {
        case 'sdp':
          final desc = SessionDescription(
            type: SdpType.values.byName(message['type'] as String),
            sdp: message['sdp'] as String,
            fromPeerId: message['from'] as String?,
            toPeerId: message['to'] as String?,
          );
          _eventController.add(SdpReceivedEvent(desc));
          if (desc.type == SdpType.offer) {
            await negotiator.handleOffer(desc);
          } else if (desc.type == SdpType.answer) {
            await negotiator.handleAnswer(desc);
          }
          break;
        case 'ice':
          final ice = IceCandidatePayload(
            candidate: message['candidate'] as String,
            sdpMid: message['sdpMid'] as String?,
            sdpMLineIndex: message['sdpMLineIndex'] as int?,
            fromPeerId: message['from'] as String?,
            toPeerId: message['to'] as String?,
          );
          _eventController.add(IceCandidateReceivedEvent(ice));
          await negotiator.addIceCandidate(ice);
          break;
        case 'welcome':
          _consecutiveIceFailures = 0;
          await negotiator.welcome(
            (message['people'] as List).cast<String>(),
            [
              for (final s in message['iceServers'] as List)
                Map<String, dynamic>.from(s as Map),
            ],
          );
          break;
        case 'left':
          await negotiator.peerLeft(message['who'] as String);
          break;
        case 'mode_switch':
          // Only the server may ask for this. Whatever another person sends
          // carries their number in 'from'.
          if (message['from'] != null) break;
          final target =
              TransportMode.values.byName(message['targetMode'] as String);
          await transitionMode(
            target,
            reason: message['reason'] as String? ?? 'Server requested switch',
          );
          break;
      }
    } catch (err, st) {
      _eventController.add(SignalingErrorEvent(err, st));
    }
  }

  Future<void> sendSdp(SessionDescription description) async {
    await transport.send({'kind': 'sdp', ...description.toJson()});
  }

  Future<void> sendIceCandidate(IceCandidatePayload candidate) async {
    await transport.send({'kind': 'ice', ...candidate.toJson()});
  }

  /// Reports that a connection stands. Old failures no longer count, so one
  /// bad moment an hour later doesn't push the call onto the relay.
  void reportIceSuccess() => _consecutiveIceFailures = 0;

  /// Reports an ICE failure and triggers fallback escalation if warranted.
  Future<void> reportIceFailure({
    required int peerCount,
    bool isSymmetricNatDetected = false,
  }) async {
    _consecutiveIceFailures++;
    final nextMode = transitionStrategy.evaluateNextMode(
      currentMode: _currentMode,
      peerCount: peerCount,
      consecutiveIceFailures: _consecutiveIceFailures,
      isSymmetricNatDetected: isSymmetricNatDetected,
    );
    if (nextMode != null && nextMode != _currentMode) {
      await transitionMode(
        nextMode,
        reason: 'ICE fallback after $_consecutiveIceFailures failures',
      );
    } else if (_consecutiveIceFailures <= mostTries) {
      await negotiator.restartIce(
        forceRelay: _currentMode == TransportMode.turnRelay,
      );
    } else {
      _eventController.add(SignalingErrorEvent(const NoWayThrough()));
    }
  }

  /// Explicitly transitions topology (e.g., p2pMesh -> turnRelay -> sfuRelay).
  Future<void> transitionMode(
    TransportMode targetMode, {
    required String reason,
  }) async {
    final fromMode = _currentMode;
    if (fromMode == targetMode) return;

    await transitionStrategy.transitionTo(
      fromMode: fromMode,
      targetMode: targetMode,
      transport: transport,
      negotiator: negotiator,
    );

    _currentMode = targetMode;
    _consecutiveIceFailures = 0;
    _modeController.add(targetMode);
    _eventController.add(
      ModeTransitionEvent(
        fromMode: fromMode,
        toMode: targetMode,
        reason: reason,
      ),
    );
  }

  Future<void> dispose() async {
    await _messageSub?.cancel();
    await _stateSub?.cancel();
    await transport.disconnect();
    await negotiator.close();
    await _eventController.close();
    await _connectionStateController.close();
    await _modeController.close();
  }
}
