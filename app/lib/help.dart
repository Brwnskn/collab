import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'help_words.dart';
import 'languages.dart';
import 'speech.dart';
import 'teach.dart';
import 'ui.dart';
import 'workspace.dart';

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

/// With [w] and [speech], the spoken lesson stands on top. Before the sign-in there is no table to teach yet.
Future<void> showHelp(BuildContext context, {Workspace? w, Speech? speech, VoidCallback? onAsk}) =>
    showPanel(context, T.of(context).help, (_) => HelpMenu(w: w, speech: speech, onAsk: onAsk));

/// The topics on the page about pass keys, by their English titles. The website's page has the same ones.
const passKeyTopics = ['What a key is', 'Where to get each key', 'Add a key', 'Keep your keys safe', 'Who is responsible for your keys'];

/// The website of CollabRater. Empty in a test copy, because there is no website yet.
const _site = String.fromEnvironment('SERVER_URL');

/// True when this page really answers. The browser would show only an error otherwise.
Future<bool> answers(String url, {http.Client Function() client = http.Client.new}) async {
  final asking = client();
  try {
    return (await asking.head(Uri.parse(url)).timeout(const Duration(seconds: 4))).statusCode == 200;
  } catch (_) {
    return false;
  } finally {
    asking.close();
  }
}

/// Everything about pass keys: on the website, and from the Help when there is no website or it can't be reached.
Future<void> showPassKeys(BuildContext context, {String site = _site, http.Client Function() client = http.Client.new}) async {
  if (site.startsWith('https://') && await answers('$site/keys.html', client: client)) return openLink('$site/keys.html');
  if (!context.mounted) return;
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
  const PassKeysNote({super.key, this.title = true});

  /// Without its heading on the page that is called Pass keys already.
  final bool title;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final blue = linkBlue(context);
    return Gap(space: 4, [
      if (title) heading(context, t.passKeys),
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
                    color: blue,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.underline,
                    decorationColor: blue,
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
  const HelpMenu({super.key, this.w, this.speech, this.onAsk, this.onlySection});
  final int? onlySection;
  final Workspace? w;
  final Speech? speech;
  final VoidCallback? onAsk;
  @override
  State<HelpMenu> createState() => _HelpMenuState();
}

class _HelpMenuState extends State<HelpMenu> {
  String _words = '';

  /// Nothing goes on reading when the Help is closed.
  @override
  void dispose() {
    final speech = widget.speech;
    if (speech?.speaking.value?.startsWith(topicVoice) ?? false) unawaited(speech!.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final own = helpWords[languageOf(context)];
    final all = own ?? helpWords['en']!;
    final sections = widget.onlySection == null ? all : [all[widget.onlySection!]];
    final searching = _words.trim().isNotEmpty;
    final found = searching ? searchHelp(sections, _words) : const <Topic>[];
    final w = widget.w, speech = widget.speech;
    Widget? listen(Topic topic) => w == null || speech == null ? null : ListenToTopic(w, speech, topic);
    return Gap([
      if (widget.onlySection == null && w != null && speech != null)
        FilledButton.icon(
          key: const Key('teachMe'),
          onPressed: () => showLesson(context, w, speech, onAsk: widget.onAsk),
          icon: const Icon(Icons.record_voice_over_outlined),
          label: Text(t.teachMe),
        ),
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
            for (final topic in found) _Topic(topic, key: ValueKey('found ${topic.title}'), open: found.length == 1, listen: listen(topic))
          else
            for (final s in sections)
              ExpansionTile(
                key: ValueKey(s.title),
                initiallyExpanded: widget.onlySection != null,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsetsDirectional.only(start: 14),
                shape: const Border(),
                title: heading(context, s.title),
                children: [for (final topic in s.topics) _Topic(topic, listen: listen(topic))],
              ),
        ]),
      ),
    ]);
  }
}

class _Topic extends StatelessWidget {
  const _Topic(this.topic, {super.key, this.open = false, this.listen});
  final Topic topic;

  /// Reads this topic aloud.
  final Widget? listen;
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
          Gap(space: 8, [if (listen != null) listen!, for (final line in topic.text.split('\n')) SelectableText(line, style: const TextStyle(height: 1.5))]),
        ],
      );
}
