// Carl's turn-taking for talking with the AIs, Dec 29, 2026: who is speaking, and what happens when the user cuts in.
// Changed from his draft:
// - The turn number goes up before the voice is stopped, so nothing old slips out while it stops.
// - When the user cuts in, the AI's tile goes dark, and the voice's own "finished" that follows changes nothing any more.
// - What was heard belongs to one turn. It is handed over once, and the next turn starts empty.
// - A short sound counts as "mm-hm" by its length alone. Before, nothing did unless the caller said so.
// - Turning the other people down is left out: calls and the AIs' talk don't run together yet.
import 'dart:async';

enum VoiceTurnOwner { nobody, human, aiAgent, overlapping }

enum BargeInAction { ignoreBackchannel, interruptAi }

class DuplexVoiceState {
  const DuplexVoiceState({
    this.owner = VoiceTurnOwner.nobody,
    this.turnEpoch = 0,
    this.aiSpeaking = false,
    this.aiAgentPeerId,
    this.lastSpokenPrefix = '',
  });
  final VoiceTurnOwner owner;

  /// Goes up each time the user cuts in. Sound made for an earlier number is thrown away.
  final int turnEpoch;
  final bool aiSpeaking;
  final String? aiAgentPeerId;

  /// What the user has heard of this turn for certain.
  final String lastSpokenPrefix;

  DuplexVoiceState copyWith({VoiceTurnOwner? owner, int? turnEpoch, bool? aiSpeaking, String? aiAgentPeerId, String? lastSpokenPrefix}) => DuplexVoiceState(
        owner: owner ?? this.owner,
        turnEpoch: turnEpoch ?? this.turnEpoch,
        aiSpeaking: aiSpeaking ?? this.aiSpeaking,
        aiAgentPeerId: aiAgentPeerId ?? this.aiAgentPeerId,
        lastSpokenPrefix: lastSpokenPrefix ?? this.lastSpokenPrefix,
      );
}

/// Brings the user's voice and the AIs' voices together.
class DuplexVoiceCoordinator {
  DuplexVoiceCoordinator({required this.stopAiTts, required this.onSpeakerChanged});
  final Future<void> Function() stopAiTts;
  final void Function(String peerId, bool isSpeaking) onSpeakerChanged;

  /// Shorter than this is "mm-hm", and the AI goes on.
  static const backchannel = Duration(milliseconds: 250);

  final _states = StreamController<DuplexVoiceState>.broadcast();
  DuplexVoiceState _state = const DuplexVoiceState();
  Stream<DuplexVoiceState> get stateStream => _states.stream;
  DuplexVoiceState get state => _state;

  /// Call it again while the voice goes on: a short sound can become a sentence.
  Future<BargeInAction?> onHumanVoiceActivity({required String humanPeerId, required bool isActive, Duration speechDuration = Duration.zero}) async {
    if (!isActive) {
      onSpeakerChanged(humanPeerId, false);
      _emit(_state.copyWith(owner: _state.aiSpeaking ? VoiceTurnOwner.aiAgent : VoiceTurnOwner.nobody));
      return null;
    }
    if (_state.aiSpeaking && speechDuration < backchannel) {
      _emit(_state.copyWith(owner: VoiceTurnOwner.overlapping));
      return BargeInAction.ignoreBackchannel;
    }
    final cut = _state.aiSpeaking ? _state.aiAgentPeerId : null;
    _emit(_state.copyWith(owner: VoiceTurnOwner.human, turnEpoch: _state.turnEpoch + (_state.aiSpeaking ? 1 : 0), aiSpeaking: false));
    onSpeakerChanged(humanPeerId, true);
    if (cut == null) return null;
    onSpeakerChanged(cut, false);
    await stopAiTts();
    return BargeInAction.interruptAi;
  }

  void onAiSpeechStarted({required String aiAgentPeerId}) {
    final before = _state.aiSpeaking ? _state.aiAgentPeerId : null;
    if (before == aiAgentPeerId) return;
    if (before != null) onSpeakerChanged(before, false);
    onSpeakerChanged(aiAgentPeerId, true);
    _emit(_state.copyWith(
      owner: _state.owner == VoiceTurnOwner.human ? VoiceTurnOwner.overlapping : VoiceTurnOwner.aiAgent,
      aiSpeaking: true,
      aiAgentPeerId: aiAgentPeerId,
      lastSpokenPrefix: '',
    ));
  }

  /// Only words that were played to their end count.
  void recordPlayedAiText(String chunk) {
    if (_state.aiSpeaking) _emit(_state.copyWith(lastSpokenPrefix: '${_state.lastSpokenPrefix} $chunk'.trim()));
  }

  /// Comes after a cut as well, because the voice then ends too. The turn is the user's by then, and stays it.
  void onAiSpeechFinished() {
    if (!_state.aiSpeaking) return;
    onSpeakerChanged(_state.aiAgentPeerId!, false);
    _emit(_state.copyWith(owner: _state.owner == VoiceTurnOwner.overlapping ? VoiceTurnOwner.human : VoiceTurnOwner.nobody, aiSpeaking: false, lastSpokenPrefix: ''));
  }

  void _emit(DuplexVoiceState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  Future<void> dispose() => _states.close();
}
