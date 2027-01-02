import 'dart:math' show log;

import 'help_words.dart';

/// The English title of the section that CollabRater reads aloud. Its first topic says what the lesson is, and the others are the lesson.
const lessonSection = 'Learn the table';
final projectWorkspaceIndex = helpWords['en']!.indexWhere((s) => s.title == 'Shared project files');
final _dangerAt = () {
  for (final (i, s) in helpWords['en']!.indexed) {
    for (final (j, t) in s.topics.indexed) {
      if (t.title == 'If you or someone else is in danger') return (i, j);
    }
  }
  throw StateError('The Help has no topic about danger');
}();

/// The section of the Help about safety, and its topic about danger in this language.
int get safetySection => _dangerAt.$1;
Topic dangerTopic(String language) => (helpWords[language] ?? helpWords['en']!)[_dangerAt.$1].topics[_dangerAt.$2];
List<Topic> projectWorkspaceTopics(String language) =>
    (helpWords[language] ?? helpWords['en']!)[projectWorkspaceIndex].topics;

/// Puts the ZIP topic first for a question about the app. Whether it is about the app is decided below, so a question about a zipper or a ZIP code gets no Help.
bool _zipQuestion(String words) => words.length <= 300 && RegExp(r'zip', caseSensitive: false).hasMatch(words);

/// The steps of the spoken lesson in this language, or in English where the app has no Help in it.
List<Topic> lessonIn(String language) {
  final at = helpWords['en']!.indexWhere((s) => s.title == lessonSection);
  return [...(helpWords[language] ?? helpWords['en']!)[at].topics.skip(1)];
}

final _signs = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]+');
final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);

/// The beginnings of the words in a text, so "swapping" still finds "swap". Chinese and Japanese have no spaces, so there it is every two signs.
Set<String> beginnings(String text) {
  final low = text.toLowerCase(), out = <String>{};
  for (final m in _signs.allMatches(low)) {
    for (var i = 0; i + 2 <= m[0]!.length; i++) {
      out.add(m[0]!.substring(i, i + 2));
    }
  }
  for (final m in _word.allMatches(low.replaceAll(_signs, ' '))) {
    final w = m[0]!;
    if (w.length > 2) out.add(w.length > 5 ? w.substring(0, 5) : w);
  }
  return out;
}

typedef _Entry = ({Topic topic, Set<String> title, Set<String> text});

/// True when a title has this beginning of a word. Also in the middle, as "tausch" in the German "austauschen", when it is long enough to mean something.
bool _inTitle(_Entry e, String w) => e.title.contains(w) || (w.length > 4 && e.topic.title.toLowerCase().contains(w));
final _lists = <String, (List<_Entry>, Map<String, int>, Set<String>)>{};

/// Every topic except the tester guide, which is the first section, how often each word is in them, and the words that only ask, such as "how".
/// Those are found in the titles that are questions themselves. Made once for each language, when somebody asks.
(List<_Entry>, Map<String, int>, Set<String>) _listOf(String language) => _lists[language] ??= () {
      final all = [
        for (final s in helpWords[language]!.skip(1))
          for (final t in s.topics) (topic: t, title: beginnings(t.title), text: beginnings('${s.title} ${t.text}')),
      ];
      final often = <String, int>{};
      for (final e in all) {
        for (final w in {...e.title, ...e.text}) {
          often[w] = (often[w] ?? 0) + 1;
        }
      }
      final asking = <String>{}, inQuestions = <String, int>{};
      for (final e in all) {
        if (!RegExp(r'[?？؟;]\s*$').hasMatch(e.topic.title)) continue;
        final first = _word.firstMatch(e.topic.title)?[0] ?? '';
        if (!_signs.hasMatch(first)) asking.addAll(beginnings(first));
        for (final w in e.title) {
          if ((inQuestions[w] = (inQuestions[w] ?? 0) + 1) > 2) asking.add(w);
        }
      }
      return (all, often, asking);
    }();

/// The topics that fit a question best, the best one first. A rare word counts for more than one that is everywhere, and a word in the title for three.
List<Topic> topicsFor(String question, String language, {int most = 4}) {
  final found = <(double, Topic)>[];
  final asked = beginnings(question);
  for (final code in {if (helpWords.containsKey(language)) language, 'en'}) {
    final (all, often, asking) = _listOf(code);
    for (final e in all) {
      var score = 0.0;
      for (final w in asked.difference(asking)) {
        final weight = log(all.length / (often[w] ?? 1));
        if (_inTitle(e, w)) {
          score += 3 * weight;
        } else if (e.text.contains(w)) {
          score += weight;
        }
      }
      if (score > 0) found.add((score, e.topic));
    }
    // English is only looked at when the app's own language has nothing, because a question may be in another language than the app.
    if (found.isNotEmpty) break;
  }
  found.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final f in found.take(most)) f.$2];
}

/// True when a message seems to be about the app itself: it names CollabRater, or it names a part of the app and fits the title of a Help topic.
/// [signs] are words for parts of the app, such as "button", in the app's language. A wrong yes does no harm: the AI then gets some Help it does not use.
bool asksAboutApp(String words, String language, List<String> signs) {
  final low = words.toLowerCase();
  if (RegExp(r'col+ab+[oe]?\s?rat[eo]r').hasMatch(low)) return true;
  if (words.length > 300) return false;
  bool named(String sign) {
    final s = sign.trim().toLowerCase();
    if (s.isEmpty) return false;
    // A short word such as "AI" has to stand alone. Chinese and Japanese have no spaces to tell.
    if (s.length > 3 || _signs.hasMatch(s)) return low.contains(s);
    return _word.allMatches(low).any((m) => m[0] == s);
  }

  if (!signs.any(named)) return false;
  final asked = beginnings(words);
  final (all, often, asking) = _listOf(helpWords.containsKey(language) ? language : 'en');
  // Words that stand in many topics, such as "the", say nothing.
  final telling = {for (final w in asked.difference(asking)) if ((often[w] ?? 0) * 4 < all.length) w};
  return all.any((e) => telling.any((w) => _inTitle(e, w)));
}

/// What an AI gets so that it can explain the app. Only the topics that fit, because a free AI can't take all of the Help.
String helpFor(String question, String language, {int room = 6000}) {
  final out = StringBuffer();
  for (final t in {if (_zipQuestion(question)) projectWorkspaceTopics(language).first, ...topicsFor(question, language), ...lessonIn(language)}) {
    final part = '## ${t.title}\n${t.text}\n\n';
    if (out.length + part.length <= room) out.write(part);
  }
  return '$out'.trim();
}
