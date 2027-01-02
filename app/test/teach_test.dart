// The lesson that CollabRater reads aloud, and the Help that an AI gets when somebody asks about the app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collabrater/help.dart';
import 'package:collabrater/help_find.dart';
import 'package:collabrater/help_words.dart';
import 'package:collabrater/l10n/app_localizations.dart';
import 'package:collabrater/languages.dart';
import 'package:collabrater/speech.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/teach.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/voice.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

List<String> signsIn(String code) => lookupAppLocalizations(localeFor(code)).helpSigns.split(';');

void main() {
  test('Help never uses a provider voice or its prepared sound, but normal AI speech still does', () async {
    final speech = Speech();
    var providerCalls = 0, localCalls = 0, localPlays = 0;
    speech.own = (
      make: (text, who) async { providerCalls++; return Uint8List(1); },
      play: (sound, speed) async => true,
      stop: () async {},
    );
    final provider = speech.own;
    const words = 'Read these words.';
    // Simulate an earlier AI reply with the very same text and voice number.
    speech.prepare(words, 0);
    expect(providerCalls, 1);
    final SpeechVoice local = (
      make: (String text, int who) async { localCalls++; return Uint8List(1); },
      play: (Uint8List sound, double speed) async { localPlays++; return true; },
      stop: () async {},
    );
    expect(await speech.readHelp('lesson', words, const Locale('en'), speed: 1, localVoice: local), HelpSpeechResult.completed);
    expect(localCalls, 1);
    expect(localPlays, 1);
    expect(providerCalls, 1);
    expect(speech.own, provider);
    expect(await speech.readHelp('help: topic', words, const Locale('en'), speed: 1), HelpSpeechResult.unavailable);
    expect(providerCalls, 1);
    // A missing or broken local synthesizer still must not fall back to Mistral.
    expect(await speech.readHelp('lesson', words, const Locale('en'), speed: 1, localVoice: (
      make: (text, who) async => null,
      play: (sound, speed) async => throw StateError('no local sound'),
      stop: () async {},
    )), HelpSpeechResult.unavailable);
    expect(providerCalls, 1);
    await speech.read([(ai: 'chatgpt', text: words)], team: ['chatgpt'], chosen: {}, speed: 1);
    expect(providerCalls, 2);
  });

  test('Help does not try to fetch a voice pack that is not present', () async {
    final folder = await Directory.systemTemp.createTemp('collab-help-voice-');
    final voice = InsideVoice(folder: folder.path);
    addTearDown(() async {
      voice.close();
      await folder.delete(recursive: true);
    });
    expect(await voice.sayLocal('Help', 'bn', 0), isNull);
    expect(await voice.sayLocal('Help', 'ga', 0), isNull);
    expect(await voice.sayLocal('Help', 'mt', 0), isNull);
    expect(await voice.sayLocal('Help', 'zh', 0), isNull);
    expect(voice.getting.value, isNull);
  });

  test('Help only selects a device voice that explicitly works offline', () {
    final voices = <Map<String, String>>[
      {'name': 'online', 'locale': 'en-US', 'network_required': '1'},
      {'name': 'online bool', 'locale': 'en-US', 'network_required': 'true'},
      {'name': 'unknown', 'locale': 'en-US'},
      {'name': 'missing', 'locale': 'en-US', 'network_required': '0', 'features': 'notInstalled'},
      {'name': 'german', 'locale': 'de-DE', 'network_required': 'false'},
      {'name': 'offline', 'locale': 'en-US', 'network_required': 'false'},
    ];
    expect(offlineHelpVoice(voices, const Locale('en', 'US'))?['name'], 'offline');
    expect(offlineHelpVoice(voices, const Locale('fr')), isNull);
    expect(offlineHelpVoice(voices.take(4).toList(), const Locale('en')), isNull);
  });

  test('stopping Help during local synthesis cancels it without playing sound', () async {
    final speech = Speech();
    final pending = Completer<Uint8List?>(), started = Completer<void>();
    var plays = 0, stops = 0;
    final reading = speech.readHelp('lesson', 'A sentence.', const Locale('en'), speed: 1, localVoice: (
      make: (text, who) { started.complete(); return pending.future; },
      play: (sound, speed) async { plays++; return true; },
      stop: () async { stops++; },
    ));
    await started.future;
    await speech.stop();
    pending.complete(Uint8List(1));
    expect(await reading, HelpSpeechResult.cancelled);
    expect(plays, 0);
    expect(stops, 1);
    expect(speech.speaking.value, isNull);
  });

  test('the lesson has six steps in every language, each with words of its own', () {
    for (final code in appLanguages.keys) {
      final steps = lessonIn(code);
      expect(steps.length, 6, reason: code);
      expect(steps.every((s) => s.title.trim().isNotEmpty && s.text.trim().isNotEmpty), isTrue, reason: code);
      if (code != 'en') expect(steps.first.text, isNot(lessonIn('en').first.text), reason: code);
      // A name that was not filled in would be read aloud as it stands.
      for (final s in helpWords[code]!) {
        for (final t in s.topics) {
          expect('${t.title}${t.text}', isNot(contains('{')), reason: '$code ${t.title}');
        }
      }
    }
  });

  test('a question about the app is known as one, and others are left alone', () {
    bool about(String code, String words) => asksAboutApp(words, code, signsIn(code));
    for (final (code, words) in [
      ('en', 'How do I swap an AI?'),
      ('en', 'what does the microphone button do'),
      ('en', 'Where is the button to make a backup?'),
      ('en', 'How does CollabRater work?'),
      ('en', 'how do i use collaberator'),
      ('de', 'Wie tausche ich eine KI aus?'),
      ('es', '¿Cómo cambio una IA de la mesa?'),
      ('ru', 'Как заменить ИИ за столом?'),
      ('zh', '怎么替换圆桌上的 AI？'),
      ('ja', '円卓のAIを入れ替えるには？'),
    ]) {
      expect(about(code, words), isTrue, reason: words);
    }
    for (final (code, words) in [
      ('en', 'What is the weather in Nashville?'),
      ('en', 'Write a poem about my dog'),
      ('en', 'what is the key to a good marriage'),
      ('en', 'Help me plan a Saturday sale for a bike shop.'),
      ('de', 'Wie wird das Wetter morgen?'),
      ('zh', '明天北京天气怎么样？'),
    ]) {
      expect(about(code, words), isFalse, reason: words);
    }
  });

  test('the best Help comes first, and it is never too long for a free AI', () {
    expect(topicsFor('How do I swap an AI?', 'en').first.title, 'Swap an AI, or talk with one alone');
    expect(topicsFor('how do I hang up in a video call', 'en').first.title, 'The buttons in a video call');
    for (final code in appLanguages.keys) {
      final help = helpFor('CollabRater', code);
      expect(help.length, lessThanOrEqualTo(6000), reason: code);
      expect(help, contains(lessonIn(code).first.title), reason: code);
    }
  });

  test('Shared project files: nine topics in every language, and an AI that is asked about ZIP files gets the right one', () {
    final at = helpWords['en']!.indexWhere((s) => s.title == 'Shared project files');
    expect([for (final t in helpWords['en']![at].topics) t.title], [
      'Bring in a ZIP file', 'Share files with your AIs', 'Save code that an AI wrote', 'Compare two versions',
      'What shared files cost', 'Keep secret files safe', 'You approve every change', 'Ask an AI how this works', 'Workspace voice commands',
    ]);
    for (final code in appLanguages.keys) {
      expect(helpWords[code]![at].topics.length, 9, reason: code);
    }
    for (final (code, words) in [
      ('en', 'How do I bring in a ZIP file?'),
      ('de', 'Wie hole ich eine ZIP-Datei herein?'),
      ('ru', 'Как добавить файл ZIP?'),
      ('ja', 'ZIPファイルはどうやって取り込むの？'),
      ('zh', '怎么导入ZIP文件？'),
      ('ar', 'كيف أُدخل ملف ZIP؟'),
    ]) {
      expect(asksAboutApp(words, code, signsIn(code)), isTrue, reason: words);
      expect(helpFor(words, code), contains('## ${helpWords[code]![at].topics.first.title}'), reason: words);
    }
  });

  test('an AI gets the Help with a question about the app, and not with another one', () async {
    final sent = <String>[];
    final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, practicePause: Duration.zero, makeClient: () => MockClient((r) async {
          if (r.method == 'GET') return http.Response('{"data":[{"id":"gpt-6-mini"}]}', 200);
          sent.add(r.body);
          // Every question is checked for safety first. Only after a green answer does the AI get it, and with it the Help.
          final text = r.body.contains('You check a chat for safety') ? '{"level":"green","category":"none"}' : 'Tap the name.';
          return http.Response('data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': text})}\n\n', 200);
        }));
    addTearDown(w.dispose);
    await w.open();
    await w.addKey('chatgpt', 'a-key');
    expect(w.seat('chatgpt'), isTrue);
    w
      ..seatKeyed()
      ..finishSetup()
      ..helpSigns = signsIn('en');
    const rule = 'Teach from this Help and from nothing else';
    sent.clear();
    await w.send('How do I swap an AI?');
    expect(sent.join(), contains(rule));
    sent.clear();
    w.newChat();
    expect(w.seat('chatgpt'), isTrue);
    await w.send('Write a poem about my dog');
    expect(sent.where((s) => !s.contains('You check a chat for safety')), isNotEmpty, reason: 'the AI was really asked');
    expect(sent.join(), isNot(contains(rule)));
  });

  testWidgets('the lesson goes from step to step, also without a voice, and ends with a question for the AIs', (tester) async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: Duration.zero);
    addTearDown(w.dispose);
    await w.open();
    var asked = 0;
    await tester.pumpWidget(MaterialApp(
      supportedLocales: appLocales,
      localizationsDelegates: languageDelegates,
      locale: const Locale('en'),
      home: Scaffold(body: SingleChildScrollView(child: LessonView(w, Speech(), onAsk: () => asked++))),
    ));
    await tester.pumpAndSettle();
    final steps = lessonIn('en');
    for (final (i, step) in steps.indexed) {
      expect(find.text(step.title), findsOneWidget);
      if (i + 1 < steps.length) {
        await tester.tap(find.byKey(const Key('lessonNext')));
        await tester.pumpAndSettle();
      }
    }
    expect(find.byKey(const Key('lessonNext')), findsNothing);
    await tester.tap(find.byKey(const Key('lessonAsk')));
    expect(asked, 1);
    await tester.tap(find.byKey(const Key('lessonBack')));
    await tester.pumpAndSettle();
    expect(find.text(steps[steps.length - 2].title), findsOneWidget);
  });

  testWidgets('every topic of the Help can be listened to, and a question mark before the sign-in shows the Help without it', (tester) async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: Duration.zero), speech = Speech();
    addTearDown(w.dispose);
    await w.open();
    for (final inside in [true, false]) {
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(inside),
        supportedLocales: appLocales,
        localizationsDelegates: languageDelegates,
        locale: const Locale('en'),
        home: Scaffold(body: SingleChildScrollView(child: HelpMenu(w: inside ? w : null, speech: inside ? speech : null))),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('searchHelp')), 'camera:');
      await tester.pumpAndSettle();
      expect(find.text('The buttons in a video call'), findsOneWidget);
      expect(find.byKey(const Key('teachMe')), inside ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('topicListen')), inside ? findsWidgets : findsNothing);
    }
    expect(tester.takeException(), isNull);
  });
}
