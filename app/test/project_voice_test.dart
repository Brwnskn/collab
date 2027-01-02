import 'dart:async';
import 'package:collabrater/languages.dart';
import 'package:collabrater/project_voice.dart';
import 'package:collabrater/help_find.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all 33 languages have every command and a spoken Help topic', () {
    expect(projectVoiceLanguages.keys.toSet(), appLanguages.keys.toSet());
    for (final code in appLanguages.keys) {
      final words = projectVoiceWords(code);
      expect(words.phrases.length, ProjectVoiceAction.values.length, reason: code);
      for (final action in ProjectVoiceAction.values) {
        final phrase = words.phrases[action.index];
        expect(parseProjectVoice(' $phrase! ', code), action, reason: code);
        expect(parseProjectVoice('not $phrase', code), isNull, reason: code);
        expect(projectWorkspaceTopics(code).last.text, contains(phrase), reason: code);
      }
      expect(projectWorkspaceTopics(code).last.title, words.title);
    }
  });

  test('negations, compound commands and ordinary conversation do not execute', () {
    for (final words in ['Do not send project files', 'Send project files and remove project version',
      'Yes', 'Please remove project version', 'What are project files?', '']) {
      expect(parseProjectVoice(words, 'en'), isNull);
    }
    expect(parseProjectVoice('SEND PROJECT FILES.', 'en'), ProjectVoiceAction.send);
    // The name on a button counts as well, but only when it is given.
    expect(parseProjectVoice('Bring in a ZIP file', 'en'), isNull);
    expect(parseProjectVoice('Bring in a ZIP file', 'en', buttons: {'Bring in a ZIP file': ProjectVoiceAction.importZip}), ProjectVoiceAction.importZip);
  });

  test('Bengali similarity offers suggestions only, not executable commands', () {
    for (final (heard, action) in [
      ('প্রজ্ঞাপের ফাইল পাঠাও', ProjectVoiceAction.send),
      ('শেষ উত্তর সংরক্ষণ কর', ProjectVoiceAction.saveAnswer),
      ('প্রকল্পগুলো খুলো', ProjectVoiceAction.projects),
    ]) {
      expect(parseProjectVoice(heard, 'bn'), isNull);
      expect(suggestProjectVoiceCommand(heard, 'bn'), projectVoiceWords('bn').phrases[action.index]);
    }
    for (final words in [
      'প্রকল্পের ফাইল পাঠাও না', 'প্রকল্পের ফাইল পাঠিও না', 'প্রকল্পের ফাইল পাঠিওনা',
      'প্রকল্পের সংস্করণ সরিও না', 'প্রকল্পের ফাইল না পাঠাও',
      'শেষ উত্তর কী ছিল', 'প্রকল্পের ফাইল কী', 'আজ খুব গরম', '',
      'প্রকল্পের ফাইল পাঠাব?', 'প্রকল্পের সংস্করণ সরাব?',
      'প্রকল্পের ফাইল পাঠাও?', 'প্রকল্পের সংস্করণ সরাও?',
    ]) {
      expect(parseProjectVoice(words, 'bn'), isNull, reason: words);
      expect(suggestProjectVoiceCommand(words, 'bn'), isNull, reason: words);
    }
    for (final phrase in projectVoiceWords('bn').phrases) {
      expect(parseProjectVoice(phrase, 'bn'), isNotNull);
      expect(suggestProjectVoiceCommand(phrase, 'bn'), isNull);
    }
    expect(suggestProjectVoiceCommand('Send project file', 'en'), isNull);
    expect(parseProjectVoice('Send project files?', 'en'), isNull);
  });

  testWidgets('Bengali suggestion preserves raw speech and requires explicit selection', (tester) async {
    ProjectVoiceAction? result;
    const heard = 'প্রজ্ঞাপের ফাইল পাঠাও';
    await tester.pumpWidget(MaterialApp(
      supportedLocales: appLocales, localizationsDelegates: languageDelegates,
      locale: const Locale('bn'),
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          result = await showProjectVoiceDialog(context,
            listen: () async => heard, stop: () async {});
        }, child: const Text('open command')))),
    ));
    await tester.tap(find.text('open command'));
    await tester.pumpAndSettle();
    final mic = find.byKey(const Key('project-command-mic'));
    await tester.ensureVisible(mic);
    await tester.tap(mic);
    await tester.pumpAndSettle();
    final input = find.byKey(const Key('project-command-text'));
    final suggestion = find.byKey(const Key('project-command-suggestion'));
    final run = find.byKey(const Key('project-command-run'));
    expect(tester.widget<TextField>(input).controller!.text, heard);
    expect(tester.widget<FilledButton>(run).onPressed, isNull);
    expect(result, isNull);

    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    // The raw transcript remains visible even after the user selects a guess.
    expect(tester.widget<TextField>(input).controller!.text, heard);
    expect(tester.widget<FilledButton>(run).onPressed, isNotNull);
    expect(result, isNull);
    // Editing invalidates the selection rather than retaining an old guess.
    await tester.ensureVisible(input);
    await tester.enterText(input, 'আজ খুব গরম');
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
    expect(tester.widget<FilledButton>(run).onPressed, isNull);

    await tester.ensureVisible(mic);
    await tester.tap(mic);
    await tester.pumpAndSettle();
    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    await tester.tap(run);
    await tester.pumpAndSettle();
    expect(result, ProjectVoiceAction.send);
    // Choosing a command still is not consent to send the files.
  });

  testWidgets('recognition only fills text; a separate tap chooses the action', (tester) async {
    ProjectVoiceAction? result;
    await tester.pumpWidget(MaterialApp(
      supportedLocales: appLocales, localizationsDelegates: languageDelegates,
      locale: const Locale('en'),
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          result = await showProjectVoiceDialog(context,
            listen: () async => 'Send project files', stop: () async {});
        }, child: const Text('open command')))),
    ));
    await tester.tap(find.text('open command'));
    await tester.pumpAndSettle();
    final mic = find.byKey(const Key('project-command-mic'));
    await tester.ensureVisible(mic);
    await tester.tap(mic);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.byKey(const Key('project-command-run')), findsOneWidget);
    await tester.tap(find.byKey(const Key('project-command-run')));
    await tester.pumpAndSettle();
    expect(result, ProjectVoiceAction.send);
    // The returned enum is not consent to send: the composer must still ask.
  });

  testWidgets('cancel while listening returns no action and stops the mic', (tester) async {
    ProjectVoiceAction? result;
    final recognition = Completer<String?>();
    var stopped = 0;
    await tester.pumpWidget(MaterialApp(
      supportedLocales: appLocales, localizationsDelegates: languageDelegates,
      locale: const Locale('en'),
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          result = await showProjectVoiceDialog(context,
            listen: () => recognition.future, stop: () async { stopped++; });
        }, child: const Text('open command')))),
    ));
    await tester.tap(find.text('open command'));
    await tester.pumpAndSettle();
    final mic = find.byKey(const Key('project-command-mic'));
    await tester.ensureVisible(mic);
    await tester.tap(mic);
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    recognition.complete('Remove project version');
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(stopped, 1);
  });
}
