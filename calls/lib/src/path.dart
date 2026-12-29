import 'signaling.dart';

/// The third empty piece: which path picture and sound take.
///
/// From device to device is fastest and costs nothing, so a call starts that
/// way. When that fails twice, or can't work at all, the locked picture and
/// sound go through a relay, which can't look inside.
class PathChoice implements TopologyTransitionStrategy {
  const PathChoice({this.failuresBeforeRelay = 2});

  final int failuresBeforeRelay;

  /// Everyone sends to everyone, so more than four is too much for a phone.
  /// The server holds the same line.
  static const mostPeople = 4;

  @override
  TransportMode? evaluateNextMode({
    required TransportMode currentMode,
    required int peerCount,
    required int consecutiveIceFailures,
    required bool isSymmetricNatDetected,
  }) {
    if (currentMode != TransportMode.p2pMesh) return null;
    return isSymmetricNatDetected || consecutiveIceFailures >= failuresBeforeRelay
        ? TransportMode.turnRelay
        : null;
  }

  @override
  Future<void> transitionTo({
    required TransportMode fromMode,
    required TransportMode targetMode,
    required SignalingTransport transport,
    required SdpIceNegotiator negotiator,
  }) async {
    switch (targetMode) {
      case TransportMode.turnRelay:
        await negotiator.restartIce(forceRelay: true);
      case TransportMode.p2pMesh:
        await negotiator.restartIce();
      case TransportMode.sfuRelay:
        // Calls with more than four people need a server in the middle, and that isn't built.
        throw UnsupportedError('Calls with more than $mostPeople people are not built yet');
    }
  }
}
