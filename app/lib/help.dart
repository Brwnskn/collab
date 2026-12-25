import 'package:flutter/material.dart';

import 'help_words.dart';
import 'ui.dart';

/// Every topic that holds all of the searched words, the ones with a matching title first.
List<Topic> searchHelp(List<Section> sections, String words) {
  final wanted = words.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  bool has(String text) => wanted.every(text.toLowerCase().contains);
  final all = [for (final s in sections) ...s.topics];
  return [
    for (final t in all) if (has(t.title)) t,
    for (final t in all) if (!has(t.title) && has('${t.title} ${t.text}')) t,
  ];
}

Future<void> showHelp(BuildContext context) => showPanel(context, T.of(context).help, (_) => const HelpMenu());

/// The help menu. It is part of the app, so it works without internet.
class HelpMenu extends StatefulWidget {
  const HelpMenu({super.key});
  @override
  State<HelpMenu> createState() => _HelpMenuState();
}

class _HelpMenuState extends State<HelpMenu> {
  String _words = '';

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final own = helpWords[Localizations.localeOf(context).languageCode];
    final sections = own ?? helpWords['en']!;
    final searching = _words.trim().isNotEmpty;
    final found = searching ? searchHelp(sections, _words) : const <Topic>[];
    return Gap([
      if (own == null) Note(t.helpEnglish, icon: Icons.translate),
      TextField(
        key: const Key('searchHelp'),
        onChanged: (v) => setState(() => _words = v),
        decoration: InputDecoration(labelText: t.searchHelp, prefixIcon: const Icon(Icons.search)),
      ),
      // English help reads left to right, also in an Arabic app.
      Directionality(
        textDirection: own == null ? TextDirection.ltr : Directionality.of(context),
        child: Gap(space: 0, [
          if (searching && found.isEmpty) Text(t.helpNothing),
          if (searching)
            for (final topic in found) _Topic(topic, key: ValueKey('found ${topic.title}'), open: found.length == 1)
          else
            for (final s in sections)
              ExpansionTile(
                key: PageStorageKey(s.title),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsetsDirectional.only(start: 14),
                shape: const Border(),
                title: heading(context, s.title),
                children: [for (final topic in s.topics) _Topic(topic)],
              ),
        ]),
      ),
    ]);
  }
}

class _Topic extends StatelessWidget {
  const _Topic(this.topic, {super.key, this.open = false});
  final Topic topic;
  final bool open;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        initiallyExpanded: open,
        title: Text(topic.title),
        childrenPadding: const EdgeInsets.only(bottom: 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Gap(space: 8, [for (final line in topic.text.split('\n')) SelectableText(line, style: const TextStyle(height: 1.5))]),
        ],
      );
}
