import 'signaling.dart';

/// The third empty piece: which path picture and sound take.
///
/// From device to device is fastest and costs nothing, so a call starts that
/// way. When that fails twice, or can't work at all, the locked picture and
/// sound go through a relay, which can't look inside.
class PathChoice implements TopologyTransitionStrategy {
  const PathChoice({this.failuresBeforeRelay = 2});

  final int failuresBeforeRelay;

  /// Everyone sends to everyone. With more than four people each device sends smaller pictures, see [PictureSize].
  /// The server holds the same line.
  static const mostPeople = 8;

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
        // A company's server in the middle would cost money for each GB and could look inside, so calls go without one.
        throw UnsupportedError('Calls go from device to device, for up to $mostPeople people');
    }
  }
}
