import 'package:flutter/material.dart';

import 'ai.dart';
import 'help.dart';
import 'languages.dart';
import 'models.dart';
import 'panels.dart';
import 'session.dart';
import 'ui.dart';
import 'workspace.dart';

/// The first thing a new user does: a short lesson on keys, then the settings, the keys, the team and a real
/// question. Nobody reaches the chat before an AI has really answered.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.session, required this.w, required this.logo});
  final Session session;
  final Workspace w;
  final Widget logo;
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  static const _steps = 5;
  int _at = 0;
  final _question = TextEditingController();
  final _scroll = ScrollController();
  bool _tried = false;
  Workspace get w => widget.w;

  @override
  void initState() {
    super.initState();
    // The trial needs an empty chat, so old answers never count as a working key.
    if (w.current!.messages.isNotEmpty) w.newChat(notify: false);
  }

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _go(int to) {
    if (w.busy) return;
    if (to == 3) w.seatKeyed();
    setState(() => _at = to);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  List<Message> get _answers => [for (final m in w.current!.messages) if (m.isAi && m.who != 'watchdog') m];
  bool get _works => _answers.any((m) => m.text.isNotEmpty && m.problem == null);

  Future<void> _try() async {
    final words = _question.text.trim();
    if (words.isEmpty || w.busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    // One round of talk, so every AI shows that it works and not only the lead AI.
    final before = w.settings.rounds;
    w.settings.rounds = w.current!.seats.length > 1 ? 1 : 0;
    await w.send(words);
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
                  IconButton(tooltip: t.help, icon: const Icon(Icons.help_outline), onPressed: () => showHelp(context)),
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
                            [t.setupLesson, t.setupLook, t.setupKeys, t.setupTeam, t.setupTry][_at],
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                        ...switch (_at) { 0 => _lesson(t), 1 => _look(t), 2 => _keys(t), 3 => _team(t), _ => _tryIt(t) },
                        if (_at < 4)
                          FilledButton(
                            key: const Key('setupNext'),
                            onPressed: (_at == 1 && w.settings.place.isEmpty) || (_at == 2 && !w.hasAnyKey) ? null : () => _go(_at + 1),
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

  List<Widget> _lesson(T t) => [
        Text(t.keyNeeded),
        Text(t.keyWhat),
        Note(t.keyDuty, icon: Icons.key),
      ];

  List<Widget> _look(T t) => [
        _pick(t.setupPlace, w.settings.place.isEmpty ? null : w.settings.place,
            {'us': t.placeUs, 'eu': t.placeEu, 'sea': t.placeSea, 'other': t.placeOther}, w.setPlace,
            key: const Key('place'), note: t.setupPlaceNote),
        _pick(t.language, widget.session.locale == null ? '' : codeOf(widget.session.locale!), {'': t.sameAsDevice, ...appLanguages},
            (v) => widget.session.setLanguage(v.isEmpty ? null : v)),
        _pick(t.lightDark, widget.session.theme,
            {ThemeMode.system: t.sameAsDevice, ThemeMode.light: t.light, ThemeMode.dark: t.dark}, widget.session.setTheme),
        _pick(t.textSize, w.settings.textSize, {1.0: t.normal, 1.2: t.large, 1.45: t.veryLarge}, (v) {
          w.settings.textSize = v;
          w.changed();
        }),
      ];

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
        Text(t.setupKeysBody),
        Text(t.aisDiffer, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(t.aisDifferBody),
        Text(t.aisCare, style: soft(context)),
        // The same two lists as under Choose your AIs, by region.
        for (final free in [true, false]) ...[
          heading(context, free ? t.freeKeys : t.paidKeys),
          for (final MapEntry(key: area, value: ais) in w.byRegion(free: free, all: true).entries) ...[
            AreaBand(area, ais.length),
            for (final a in ais) _key(t, a, free: free),
          ],
        ],
        if (!w.hasAnyKey) Text(t.needKeyFirst, style: soft(context)),
      ];

  Widget _key(T t, AiInfo a, {required bool free}) {
    final has = w.hasKey(a.id);
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Gap(space: 6, [
          Text(a.name, style: const TextStyle(fontWeight: FontWeight.bold)),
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

  List<Widget> _team(T t) {
    final c = w.current!;
    return [
      Text(t.setupTeamBody),
      AiPicker(w),
      for (final s in c.seats)
        TextFormField(
          key: ValueKey('setup-job-${s.ai}'),
          initialValue: s.job,
          decoration: InputDecoration(labelText: '${aiById(s.ai).name}: ${t.worksOn}'),
          onChanged: (v) {
            s.job = v;
            w.changed();
          },
        ),
    ];
  }

  List<Widget> _tryIt(T t) {
    if (_question.text.isEmpty && !_tried) _question.text = t.tryQuestion;
    final live = w.live;
    return [
      Text(t.setupTryBody),
      TextField(key: const Key('tryQuestion'), controller: _question, minLines: 1, maxLines: 4),
      FilledButton.tonal(
        key: const Key('tryIt'),
        onPressed: w.busy ? null : _try,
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
      if (_works && !w.busy)
        FilledButton(key: const Key('setupDone'), onPressed: w.finishSetup, child: Text(t.startUsing)),
    ];
  }
}
