import 'package:flutter/material.dart';

import 'help_words.dart';
import 'languages.dart';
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

/// The topics on the page about pass keys, by their English titles. The website's page has the same ones.
const passKeyTopics = ['What a key is', 'Where to get each key', 'Add a key', 'Keep your keys safe', 'Who is responsible for your keys'];

/// The website of CollabRater. Empty in a test copy, because there is no website yet.
const _site = String.fromEnvironment('SERVER_URL');

/// Everything about pass keys: on the website, and from the Help as long as there is no website.
Future<void> showPassKeys(BuildContext context) async {
  if (_site.startsWith('https://')) return openLink('$_site/keys.html');
  final english = [for (final s in helpWords['en']!) ...s.topics];
  final own = [for (final s in helpWords[languageOf(context)] ?? helpWords['en']!) ...s.topics];
  await showPanel(
    context,
    T.of(context).passKeys,
    (context) => Gap(space: 8, [
      for (final title in passKeyTopics)
        if (own[english.indexWhere((t) => t.title == title)] case final topic) ...[
          heading(context, topic.title),
          for (final line in topic.text.split('\n')) SelectableText(line, style: const TextStyle(height: 1.5)),
        ],
    ]),
  );
}

/// What a pass key is, in one short paragraph, and a blue More for the rest. It stands at the start and in Settings.
class PassKeysNote extends StatelessWidget {
  const PassKeysNote({super.key});
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Gap(space: 4, [
      heading(context, t.passKeys),
      // As in a search result: the paragraph breaks off, and a blue More stands right behind it.
      Text.rich(TextSpan(children: [
        TextSpan(text: '${t.keyWhat} … '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Semantics(
            link: true,
            child: InkWell(
              key: const Key('passKeys'),
              onTap: () => showPassKeys(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                child: Text(
                  t.more,
                  style: TextStyle(
                    color: dark ? const Color(0xff8ab4f8) : const Color(0xff1a56db),
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.underline,
                    decorationColor: dark ? const Color(0xff8ab4f8) : const Color(0xff1a56db),
                  ),
                ),
              ),
            ),
          ),
        ),
      ])),
    ]);
  }
}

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
    final own = helpWords[languageOf(context)];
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
                key: ValueKey(s.title),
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
