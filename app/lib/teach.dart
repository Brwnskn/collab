import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'device.dart' show onPhone, speakSound, stopPlaying;
import 'help_find.dart';
import 'help_words.dart' show Topic;
import 'languages.dart';
import 'speech.dart';
import 'ui.dart';
import 'voice.dart';
import 'workspace.dart';

/// Gives [speech] CollabRater's own voice for this language, where this copy of the app has it. Without it the device's voice reads.
/// On Android, answers are spoken with the user's Mistral key where it knows the language, so Google's voice stays out of it.
void useOwnVoice(Speech speech, Workspace w, String language, {required bool inside}) {
  final voice = Platform.isAndroid ? w.voiceFor(language) : null;
  speech.own = inside && insideVoice.speaks(language)
      ? (
          // A computer's player can only turn the sound itself faster, which makes the voice higher. So the voice does it there.
          make: (text, who) => insideVoice.say(text, language, who, speed: onPhone ? 1 : w.settings.speechSpeed),
          play: (sound, speed) => speakSound(sound, onPhone ? speed : 1),
          stop: stopPlaying,
        )
      : voice == null
          ? null
          : (make: (text, who) => voice.say(text, language, who), play: speakSound, stop: stopPlaying);
}

/// Unlike normal AI replies, Help never consults Workspace.voiceFor or a user's key.
SpeechVoice? helpVoice(Workspace w, String language, {required bool inside}) =>
    inside && insideVoice.speaks(language) && insideVoice.canSpeak(language)
        ? (
            make: (text, who) => insideVoice.sayLocal(text, language, who, speed: onPhone ? 1 : w.settings.speechSpeed),
            play: (sound, speed) => speakSound(sound, onPhone ? speed : 1),
            stop: stopPlaying,
          )
        : null;

/// Reads one topic of the Help aloud, so every function of the app can explain itself. It needs no AI, no key and no internet.
class ListenToTopic extends StatelessWidget {
  const ListenToTopic(this.w, this.speech, this.topic, {super.key});
  final Workspace w;
  final Speech speech;
  final Topic topic;

  /// Who is speaking, for the button. Each topic has its own, so only the one that is read shows Stop.
  String get _who => '$topicVoice${topic.title}';

  Future<void> _read(BuildContext context) async {
    final locale = Localizations.localeOf(context);
    final inside = await insideVoice.here;
    if (!context.mounted) return;
    final result = await speech.readHelp(_who, '${topic.title}\n${topic.text}', locale,
        speed: w.settings.speechSpeed, localVoice: helpVoice(w, locale.languageCode, inside: inside));
    if (context.mounted && result == HelpSpeechResult.unavailable) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(T.of(context).noVoicesPhone)));
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: speech.speaking,
        builder: (context, now, _) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: now == _who
              ? TextButton.icon(key: const Key('topicQuiet'), onPressed: () => unawaited(speech.stop()), icon: const Icon(Icons.volume_off), label: Text(T.of(context).stopVoices))
              : TextButton.icon(key: const Key('topicListen'), onPressed: () => unawaited(_read(context)), icon: const Icon(Icons.volume_up), label: Text(T.of(context).listen)),
        ),
      );
}

/// The beginning of the name under which a topic of the Help is read.
const topicVoice = 'help: ';

/// The lesson: CollabRater itself explains the table, step by step, aloud and on the screen. It reads from the Help, so it needs no AI, no key and
/// no internet, and it can't make anything up. With [onAsk] the last step leads on to a question for the AIs.
Future<void> showLesson(BuildContext context, Workspace w, Speech speech, {VoidCallback? onAsk}) =>
    showPanel(context, T.of(context).teachMe, (_) => LessonView(w, speech, onAsk: onAsk));

class LessonView extends StatefulWidget {
  const LessonView(this.w, this.speech, {super.key, this.onAsk});
  final Workspace w;
  final Speech speech;
  final VoidCallback? onAsk;
  @override
  State<LessonView> createState() => _LessonViewState();
}

class _LessonViewState extends State<LessonView> {
  int _at = 0, _turn = 0;
  bool _begun = false, _unavailable = false;
  Future<int>? _size;
  Speech get _speech => widget.speech;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    _size = _missing(Localizations.localeOf(context).languageCode);
    unawaited(_say());
  }

  /// How many MB the voice for this language is, when it still has to come. Only four languages have one of their own.
  Future<int> _missing(String language) async => await insideVoice.here && !insideVoice.canSpeak(language) ? await insideVoice.toFetch(language) : 0;

  @override
  void dispose() {
    _turn++;
    unawaited(_speech.stop());
    super.dispose();
  }

  void _go(int to) {
    setState(() => _at = to);
    unawaited(_say());
  }

  void _quiet() {
    _turn++;
    unawaited(_speech.stop());
  }

  /// Reads this step and goes on to the next one. Every tap ends what was being read.
  Future<void> _say() async {
    final mine = ++_turn;
    final locale = Localizations.localeOf(context), steps = lessonIn(languageOf(context));
    final inside = await insideVoice.here;
    if (!mounted || mine != _turn) return;
    if (_unavailable) setState(() => _unavailable = false);
    final result = await _speech.readHelp(
      'lesson', '${steps[_at].title}\n${steps[_at].text}', locale,
      speed: widget.w.settings.speechSpeed,
      localVoice: helpVoice(widget.w, locale.languageCode, inside: inside),
    );
    if (!mounted || mine != _turn) return;
    if (result == HelpSpeechResult.unavailable) setState(() => _unavailable = true);
    // Only actual completion advances the lesson; silence, cancellation and
    // failed synthesis leave the text available on the same step.
    if (result != HelpSpeechResult.completed || _at + 1 >= steps.length) return;
    _go(_at + 1);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final code = languageOf(context), language = Localizations.localeOf(context).languageCode;
    final steps = lessonIn(code), step = steps[_at], last = _at + 1 == steps.length;
    return Gap([
      Text(t.setupStep('${_at + 1}', '${steps.length}'), key: const Key('lessonStep'), style: soft(context)),
      LinearProgressIndicator(value: (_at + 1) / steps.length),
      heading(context, step.title),
      for (final line in step.text.split('\n')) SelectableText(line, style: const TextStyle(height: 1.5, fontSize: 17)),
      if (_unavailable) Note(t.noVoicesPhone, icon: Icons.volume_off),
      // Nothing is downloaded without a yes. Until then the device's own voice reads, and the words are on the screen in any case.
      FutureBuilder(
        future: _size,
        builder: (context, size) => (size.data ?? 0) <= 0
            ? const SizedBox()
            : Note(
                t.askVoice(appLanguages[code] ?? '', '${size.data}'),
                icon: Icons.download,
                action: TextButton(
                  key: const Key('lessonVoice'),
                  onPressed: () {
                    unawaited(insideVoice.get(language));
                    setState(() { _size = Future.value(0); });
                  },
                  child: Text(t.download),
                ),
              ),
      ),
      ValueListenableBuilder(
        valueListenable: _speech.speaking,
        builder: (context, now, _) => Wrap(spacing: 8, runSpacing: 8, children: [
          if (_at > 0) OutlinedButton(key: const Key('lessonBack'), onPressed: () => _go(_at - 1), child: Text(t.back)),
          if (!last) FilledButton(key: const Key('lessonNext'), onPressed: () => _go(_at + 1), child: Text(t.next)),
          if (last && widget.onAsk != null) FilledButton.icon(key: const Key('lessonAsk'), onPressed: widget.onAsk, icon: const Icon(Icons.school_outlined), label: Text(t.teachAsk)),
          if (now == 'lesson')
            TextButton.icon(key: const Key('lessonQuiet'), onPressed: _quiet, icon: const Icon(Icons.volume_off), label: Text(t.stopVoices))
          else
            TextButton.icon(key: const Key('lessonAgain'), onPressed: () => unawaited(_say()), icon: const Icon(Icons.volume_up), label: Text(t.teachAgain)),
        ]),
      ),
    ]);
  }
}
