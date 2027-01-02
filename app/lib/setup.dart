import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import 'ai.dart';
import 'help.dart';
import 'languages.dart';
import 'local_tutor.dart';
import 'local_tutor_ui.dart';
import 'models.dart';
import 'panels.dart';
import 'session.dart';
import 'speech.dart';
import 'teach.dart';
import 'ui.dart';
import 'workspace.dart';

/// The first thing a new user does: a key for one AI, then a real question. Nobody reaches the chat before an AI has really answered.
/// The look of the app is in Settings, and the job of an AI is under its Instructions. The app takes over what it knows already.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.session, required this.w, required this.speech, required this.logo});
  final Session session;
  final Workspace w;
  final Speech speech;
  final Widget logo;
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  static const _steps = 2;
  int _at = 0;
  final _question = TextEditingController();
  final _scroll = ScrollController();
  bool _tried = false;
  Workspace get w => widget.w;

  /// Nobody with a key is here, so there is no key to try out.
  bool get _onlyTutor => w.current!.seats.isNotEmpty && w.talkers(w.current!).isEmpty;

  @override
  void initState() {
    super.initState();
    // The trial needs an empty chat, so old answers never count as a working key.
    if (w.current!.messages.isNotEmpty) w.newChat(notify: false);
    // The server knows the region from the sign-in, and the user can change it. A practice copy has no server, so there the device
    // is only believed when it says the United States. Otherwise the user chooses.
    final known = !w.practice ? w.region : PlatformDispatcher.instance.locale.countryCode == 'US' ? 'us' : '';
    if (w.settings.place.isEmpty && const {'us', 'eu', 'sea', 'other'}.contains(known)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && w.settings.place.isEmpty) w.setPlace(known);
      });
    }
  }

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _go(int to) {
    if (w.busy) return;
    if (to == 1) w.seatKeyed();
    setState(() => _at = to);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  List<Message> get _answers => [for (final m in w.current!.messages) if (m.isAi && m.who != 'watchdog') m];
  // Only an AI with a key that works ends the setup. The tutor never counts as one.
  bool get _works => _answers.any((m) => m.who != localTutorId && (!w.needsKeys || w.hasKey(m.who)) && m.text.isNotEmpty && m.problem == null);

  Future<void> _try() async {
    final words = _question.text.trim();
    if (words.isEmpty || w.busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    // One round of talk, so every AI shows that it works and not only the lead AI.
    final before = w.settings.rounds;
    w.settings.rounds = w.current!.seats.length > 1 ? 1 : 0;
    w.helpLanguage = languageOf(context);
    w.helpSigns = T.of(context).helpSigns.split(';');
    await w.send(words, to: _onlyTutor ? localTutorId : null, way: _onlyTutor ? 'help' : '', teach: _onlyTutor);
    w.settings.rounds = before;
    w.changed();
    if (mounted) setState(() => _tried = true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          final colors = Theme.of(context).colorScheme;
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(1) * w.settings.textSize),
            ),
            child: Scaffold(
              appBar: AppBar(
                backgroundColor: colors.surface,
                title: Row(mainAxisSize: MainAxisSize.min, children: [
                  widget.logo,
                  const SizedBox(width: 12),
                  const Flexible(child: Text('CollabRater', overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold))),
                ]),
                actions: [
                  IconButton(tooltip: t.help, icon: const Icon(Icons.help_outline), onPressed: () => showHelp(context, w: w, speech: widget.speech)),
                  const SizedBox(width: 8),
                ],
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Gap(space: 14, [
                        Text(t.setupStep('${_at + 1}', '$_steps'), style: soft(context)),
                        LinearProgressIndicator(value: (_at + 1) / _steps),
                        Semantics(
                          header: true,
                          child: Text(
                            [t.setupLesson, t.setupTry][_at],
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                        ...switch (_at) { 0 => _keys(t), _ => _tryIt(t) },
                        if (_at < 1)
                          FilledButton(
                            key: const Key('setupNext'),
                            onPressed: w.settings.place.isEmpty || !w.canLearnInSetup ? null : () => _go(_at + 1),
                            child: Text(t.next),
                          ),
                        if (_at > 0) OutlinedButton(onPressed: w.busy ? null : () => _go(_at - 1), child: Text(t.back)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

  Widget _pick<V>(String label, V? value, Map<V, String> options, ValueChanged<V> on, {Key? key, String? note}) =>
      DropdownButtonFormField<V>(
        key: key,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, helperText: note, helperMaxLines: 3),
        initialValue: options.containsKey(value) ? value : null,
        items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => on(v as V),
      );

  List<Widget> _keys(T t) => [
        // The very first thing a new user can do: let CollabRater explain the table aloud. It needs no key.
        FilledButton.tonalIcon(
          key: const Key('teachMe'),
          onPressed: () => showLesson(context, w, widget.speech),
          icon: const Icon(Icons.record_voice_over_outlined),
          label: Text(t.teachMe),
        ),
        LocalTutorTile(w),
        const PassKeysNote(),
        Note(t.setupOne, icon: Icons.key),
        _pick(t.setupPlace, w.settings.place.isEmpty ? null : w.settings.place,
            {'us': t.placeUs, 'eu': t.placeEu, 'sea': t.placeSea, 'other': t.placeOther}, w.setPlace,
            key: ValueKey('place-${w.settings.place}'), note: t.setupPlaceNote),
        Text(t.aisDiffer, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('${t.aisDifferBody} ${t.aisCare}'),
        // The same two lists as under Choose your AIs, by region. The paid ones open with a tap, because nobody needs them to begin.
        heading(context, t.freeKeys),
        ..._list(t, free: true),
        ExpansionTile(
          key: const Key('paidList'),
          tilePadding: EdgeInsets.zero,
          title: Text(t.paidKeys, style: const TextStyle(fontWeight: FontWeight.bold)),
          children: _list(t, free: false),
        ),
        Text(t.keyDuty, style: soft(context)),
        if (!w.setupReady) Text(t.needKeyFirst, style: soft(context)),
      ];

  List<Widget> _list(T t, {required bool free}) => [
        for (final MapEntry(key: area, value: ais) in w.byRegion(free: free, all: true).entries) ...[
          AreaBand(area, ais.length),
          for (final a in ais) _key(t, a, free: free),
        ],
      ];

  Widget _key(T t, AiInfo a, {required bool free}) {
    final has = w.hasKey(a.id);
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Gap(space: 6, [
          // There is no table yet, so with a key the link leads on to the first question.
          AiLink(w, a, key: Key('link-${a.id}'), onTable: () {
            if (w.settings.place.isNotEmpty) _go(1);
          }),
          Text(strengths(t, a)),
          Text(keyNote(t, a, free: free), style: soft(context)),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: has
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.check_circle, size: 20, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Flexible(child: Text(t.keyReady, style: const TextStyle(fontWeight: FontWeight.bold))),
                  ])
                : FilledButton.tonal(key: Key('get-${a.id}'), onPressed: () => showKeys(context, w, only: a.id), child: Text(t.getKey)),
          ),
        ]),
      ),
    );
  }

  List<Widget> _tryIt(T t) {
    if (_question.text.isEmpty && !_tried) _question.text = _onlyTutor ? t.teachMe : t.tryQuestion;
    final live = w.live;
    return [
      Text(_onlyTutor ? t.tutorNotice : t.setupTryBody),
      if (!w.setupReady) Text(t.needKeyFirst),
      if (w.current!.seats.isEmpty || _onlyTutor)
        OutlinedButton(onPressed: () => showPicker(context, w, showPaid: true), child: Text(t.chooseAis)),
      TextField(key: const Key('tryQuestion'), controller: _question, minLines: 1, maxLines: 4),
      FilledButton.tonal(
        key: const Key('tryIt'),
        onPressed: w.busy || w.current!.seats.isEmpty ? null : _try,
        child: Text(w.busy ? (w.thinking == null ? t.checking : t.isThinking(aiById(w.thinking!).name)) : t.send),
      ),
      for (final m in [..._answers, if (live != null && live.text.isNotEmpty && !_answers.contains(live)) live])
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Gap(space: 6, [
              Text(m.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              if (m.problem case final p?) Text(problemWords(t, p, m.name)),
              if (m.text.isNotEmpty) RichWords(m.text),
              if (m.who == localTutorId && m.text.isNotEmpty)
                TextButton.icon(icon: const Icon(Icons.volume_up), label: Text(t.listen),
                  onPressed: () async {
                    final locale = Localizations.localeOf(context);
                    await widget.speech.readHelp(localTutorId, m.text, locale,
                      speed: w.settings.speechSpeed, localVoice: helpVoice(w, locale.languageCode, inside: true));
                  }),
            ]),
          ),
        ),
      if (_tried && !w.busy)
        Note(
          _works
              ? t.setupWorks
              : switch (w.blockedBy) {
                  'limit' => t.keyLimit,
                  'offline' => t.errOffline,
                  'key_failed' => t.keyFailed,
                  'gone' => t.problemGone(aiById(w.goneAi).name),
                  'safety_failed' => t.safetyFailed,
                  'safety_harm' || 'safety_hate' => t.stoppedHarm,
                  _ => t.setupNoAnswer,
                },
          icon: _works ? Icons.check_circle_outline : Icons.info_outline,
        ),
      if (_works && !w.busy && (!w.needsKeys || w.hasActiveTableKey))
        FilledButton(key: const Key('setupDone'), onPressed: w.finishSetup, child: Text(t.startUsing)),
    ];
  }
}
