import 'dart:async';
import 'dart:typed_data';

import 'package:collabrater/duplex.dart';
import 'package:collabrater/speech.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> did;
  late DuplexVoiceCoordinator turns;
  setUp(() {
    did = [];
    turns = DuplexVoiceCoordinator(stopAiTts: () async => did.add('stop at ${turns.state.turnEpoch}'), onSpeakerChanged: (who, on) => did.add('$who ${on ? 'on' : 'off'}'));
  });
  tearDown(() => turns.dispose());
  const long = Duration(milliseconds: 300), short = Duration(milliseconds: 100);

  test('cutting in stops the AI, darkens its tile, and gives the user the word', () async {
    turns.onAiSpeechStarted(aiAgentPeerId: 'claude');
    turns.recordPlayedAiText('It will rain.');
    expect(await turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: true, speechDuration: long), BargeInAction.interruptAi);
    expect(did, ['claude on', 'user on', 'claude off', 'stop at 1'], reason: 'the turn number is up before the voice stops');
    expect(turns.state.lastSpokenPrefix, 'It will rain.');
    // The voice that was stopped now says it is done, and one last piece comes late.
    turns.onAiSpeechFinished();
    turns.recordPlayedAiText('Late.');
    expect((turns.state.owner, turns.state.lastSpokenPrefix), (VoiceTurnOwner.human, 'It will rain.'));
    await turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: false);
    expect(turns.state.owner, VoiceTurnOwner.nobody);
    turns.onAiSpeechStarted(aiAgentPeerId: 'claude');
    expect(turns.state.lastSpokenPrefix, '', reason: 'what was heard belongs to one turn');
  });

  test('a short sound does not stop the AI, but a sentence that grows out of it does', () async {
    turns.onAiSpeechStarted(aiAgentPeerId: 'gemini');
    expect(await turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: true, speechDuration: short), BargeInAction.ignoreBackchannel);
    expect((turns.state.owner, turns.state.aiSpeaking, turns.state.turnEpoch), (VoiceTurnOwner.overlapping, true, 0));
    expect(await turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: true, speechDuration: long), BargeInAction.interruptAi);
    expect(turns.state.turnEpoch, 1);
  });

  test('speaking while no AI speaks is no cut', () async {
    expect(await turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: true, speechDuration: long), isNull);
    expect((turns.state.owner, turns.state.turnEpoch), (VoiceTurnOwner.human, 0));
  });

  test('the voice reports each piece that was heard to its end, and no other', () async {
    final playing = <Completer<bool>>[];
    final speech = Speech()
      ..own = (
        make: (text, who) async => Uint8List(1),
        play: (sound, speed) => (playing..add(Completer())).last.future,
        stop: () async {
          if (playing.isNotEmpty && !playing.last.isCompleted) playing.last.complete(false);
        },
      )
      ..onStart = ((ai) => did.add('start $ai'))
      ..onPlayed = ((words) => did.add(words))
      ..onQuiet = (() => did.add('quiet'));
    final reading = speech.read([(ai: 'claude', text: 'Tomorrow will be sunny. Take a hat with you.')], team: ['claude'], chosen: {}, speed: 1);
    await pumpEventQueue();
    playing.last.complete(true);
    await pumpEventQueue();
    expect(playing, hasLength(2));
    await speech.stop();
    await reading;
    expect(did, ['start claude', 'Tomorrow will be sunny.', 'quiet']);
  });

  test('a talk goes on when the user cuts in before any answer was there', () async {
    final heard = <String?>['First', 'Second', null], asked = <String>[];
    await converse<String>(
      going: () => true,
      listen: () async => heard.removeAt(0),
      ask: (words) async {
        asked.add(words);
        return words == 'First' ? [] : ['Answer'];
      },
      read: (_) async {},
      cutIn: () => asked.length == 1,
    );
    expect(asked, ['First', 'Second']);
  });
}
