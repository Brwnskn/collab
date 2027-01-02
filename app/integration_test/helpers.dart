import 'dart:io';
import 'dart:ui' as ui;

import 'package:collabrater/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _pictures = String.fromEnvironment('PICTURES');

/// Waits for something to show, up to 30 seconds, while the app runs for real.
Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  await picture(tester, '0-stuck');
  fail('This never showed: $finder');
}

Future<void> press(WidgetTester tester, Finder finder) async {
  await waitFor(tester, finder);
  // A phone's keyboard can slide up in between and cover it, so look again, as a person would.
  for (var i = 0; i < 10; i++) {
    await tester.ensureVisible(finder.first);
    await tester.pump(const Duration(milliseconds: 400));
    if (finder.first.hitTestable().evaluate().isNotEmpty) break;
  }
  // A grey button does nothing. A person waits until it can be pressed, so this does too, for 30 seconds at most.
  bool grey() => switch (finder.evaluate().firstOrNull?.widget) { final ButtonStyleButton b => !b.enabled, final IconButton b => b.onPressed == null, _ => false };
  for (var i = 0; i < 300 && grey(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (grey()) {
    await picture(tester, '0-grey');
    fail('This button stayed grey: $finder');
  }
  await tester.tap(finder.first);
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> closePanel(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Close').last);
  await tester.pump(const Duration(milliseconds: 600));
}

/// Writes a message and sends it, the way a person does: tap the box, let the keyboard open, look, send.
Future<void> say(WidgetTester tester, String words) async {
  final box = find.byKey(const Key('message'));
  final sent = find.byWidgetPredicate((w) => (w is SelectableText && (w.data ?? '').contains(words)) || (w is Text && (w.data ?? w.textSpan?.toPlainText() ?? '').contains(words)));
  final before = sent.evaluate().length;
  for (var i = 1; i <= 3; i++) {
    await press(tester, box);
    await tester.pump(const Duration(seconds: 2));
    await tester.enterText(box, words);
    await tester.pump(const Duration(seconds: 1));
    final written = tester.widget<EditableText>(find.descendant(of: box, matching: find.byType(EditableText))).controller.text;
    await press(tester, find.byKey(const Key('send')));
    for (var n = 0; n < 50 && sent.evaluate().length <= before; n++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // ignore: avoid_print
    print('Try $i: the box held "$written", sent: ${sent.evaluate().length > before}');
    if (sent.evaluate().length > before) return;
  }
  await picture(tester, '0-not-sent');
  fail('This was never sent: $words');
}

/// Saves what the window shows.
Future<void> picture(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 400));
  // Google's phones film the whole test themselves.
  if (_pictures == 'none') return;
  final view = tester.binding.renderViews.first;
  // ignore: invalid_use_of_protected_member
  final image = await (view.layer! as OffsetLayer).toImage(Offset.zero & view.size * view.flutterView.devicePixelRatio);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final png = bytes!.buffer.asUint8List();
  if (_pictures.isEmpty) {
    await File('C:/pictures/$name.png').writeAsBytes(png);
  } else {
    // A pretend phone has no folder to share, so it hands the picture to the computer it runs on.
    await http.post(Uri.parse('$_pictures/$name.png'), body: png);
  }
}

/// Opens the menu on the left, where a small screen hides it, and More inside it.
Future<void> menu(WidgetTester tester, {bool more = true}) async {
  if (find.byKey(const Key('more')).evaluate().isEmpty) await press(tester, find.byTooltip('Your chats'));
  await waitFor(tester, find.byKey(const Key('more')));
  if (more == find.byKey(const Key('settings')).evaluate().isEmpty) await press(tester, find.byKey(const Key('more')));
}

/// Signs up, chats, approves a change, and looks at every main window.
Future<void> firstUse(WidgetTester tester) async {
  await app.main();
  await tester.pump(const Duration(milliseconds: 1500));
  await picture(tester, '0-language');
  await press(tester, find.byKey(const Key('firstNext')));
  await waitFor(tester, find.byKey(const Key('email')));
  await picture(tester, '0-first');
  await tester.enterText(find.byKey(const Key('email')), 'test@example.com');
  await press(tester, find.byKey(const Key('month')));
  await press(tester, find.text('May').last);
  await tester.enterText(find.byKey(const Key('year')), '1965');
  await press(tester, find.byKey(const Key('adult')));
  await picture(tester, '0-email');
  await press(tester, find.byKey(const Key('create')));
  await press(tester, find.text('I agree'));
  await waitFor(tester, find.byKey(const Key('code')));
  final shown = (find.textContaining(RegExp(r'\d{6}')).evaluate().first.widget as EditableText).controller.text;
  await tester.enterText(find.byKey(const Key('code')), RegExp(r'\d{6}').firstMatch(shown)![0]!);
  await press(tester, find.text('Sign in'));
  await press(tester, find.byKey(const Key('agreeBox')));
  await picture(tester, '0-agree');
  await press(tester, find.byKey(const Key('agreeTerms')));
  await waitFor(tester, find.text('What should they work on?'));
  await picture(tester, '1-new');
  // A new table starts with one AI. This integration exercise needs three.
  await press(tester, find.byKey(const Key('openField')));
  await press(tester, find.byKey(const Key('ai-gemini-flash')));
  await press(tester, find.byKey(const Key('ai-mistral-small')));
  await closePanel(tester);

  await say(tester, 'Plan a sale for a bike shop');
  await waitFor(tester, find.textContaining('with no source'));
  await waitFor(tester, find.byKey(const Key('send')));
  await press(tester, find.text('Approve'));
  await picture(tester, '2-chat');
  // The user questions one AI, and only that one answers. Then the user accepts it.
  await press(tester, find.byKey(const Key('askBack-mistral-small')));
  await say(tester, 'Where do you have that from?');
  await waitFor(tester, find.byKey(const Key('send')));
  await press(tester, find.byKey(const Key('accept-mistral-small')).last);
  await waitFor(tester, find.text('You accepted this answer'));
  await picture(tester, '2-accepted');
  final window = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('window-'));
  // A small screen has a screen of its own for the AI windows.
  if (find.byKey(const Key('openTable')).evaluate().isNotEmpty) {
    await press(tester, find.byKey(const Key('openTable')));
    await waitFor(tester, find.byKey(const Key('tableScreen')));
    await picture(tester, '2-table');
  }
  await press(tester, window);
  await waitFor(tester, find.byKey(const Key('openWindow')));
  await picture(tester, '2-window');
  await press(tester, find.byKey(const Key('closeWindow')));

  await press(tester, find.byKey(const Key('plan')));
  await waitFor(tester, find.text('1. Decide what finished looks like'));
  await picture(tester, '3-plan');
  await closePanel(tester);
  await menu(tester);
  await press(tester, find.byKey(const Key('settings')));
  await picture(tester, '4-settings');
  await closePanel(tester);
  await menu(tester);
  await press(tester, find.byKey(const Key('plans')));
  await waitFor(tester, find.byKey(const Key('freeNow')));
  await picture(tester, '5-plans');
  await closePanel(tester);
  await menu(tester);
  await press(tester, find.byKey(const Key('help')));
  await press(tester, find.text('Getting started'));
  await picture(tester, '5-help');
  await closePanel(tester);
  await menu(tester);
  await press(tester, find.byKey(const Key('ais')));
  await picture(tester, '5-lists');
  await closePanel(tester);
  await menu(tester);
  await press(tester, find.byKey(const Key('colorPage')));
  await picture(tester, '5-colors');
  await closePanel(tester);
  await menu(tester);
  await press(tester, find.byKey(const Key('devTools')));
  await picture(tester, '5-developer');
  await closePanel(tester);
  // One AI's buttons, a bot, and the private screen.
  await menu(tester, more: false);
  await press(tester, find.byKey(const Key('seat-gpt-oss')));
  await picture(tester, '6-buttons');
  await press(tester, find.byKey(const Key('add-gpt-oss')));
  await press(tester, find.byKey(const Key('yes')));
  await tester.enterText(find.byKey(const Key('botName')), 'Writer');
  await tester.enterText(find.byKey(const Key('botJob')), 'Writes short pieces');
  await tester.pump(const Duration(seconds: 1));
  await picture(tester, '6-bot');
  await press(tester, find.byKey(const Key('saveBot')));
  await press(tester, find.byKey(const Key('private-gpt-oss')));
  await waitFor(tester, find.byKey(const Key('privateScreen')));
  await say(tester, 'Only for you');
  await waitFor(tester, find.byKey(const Key('send')));
  await tester.pump(const Duration(seconds: 1));
  await picture(tester, '6-private');
  await press(tester, find.byKey(const Key('private-gpt-oss')));

  // A team job, from the first question to the finished work.
  await menu(tester, more: false);
  await press(tester, find.byKey(const Key('teamJobMenu')));
  await waitFor(tester, find.textContaining('What do we create?'));
  await say(tester, 'A flyer');
  await waitFor(tester, find.textContaining('What do you want to do?'));
  await say(tester, 'Sell bikes on Saturday');
  await waitFor(tester, find.byKey(const Key('runTeam')));
  await picture(tester, '7-team');
  await press(tester, find.byKey(const Key('runTeam')));
  await waitFor(tester, find.byKey(const Key('editor')));
  await picture(tester, '7-work');
  await press(tester, find.byKey(const Key('closeEditor')));
  await picture(tester, '7-done');

  await menu(tester, more: false);
  await press(tester, find.byKey(const Key('attachments')));
  await press(tester, find.byKey(const Key('tool-mixer')));
  await picture(tester, '8-mixer');
  await press(tester, find.byKey(const Key('closeTool')));
  await menu(tester, more: false);
  if (find.byKey(const Key('tool-editor')).evaluate().isEmpty) await press(tester, find.byKey(const Key('attachments')));
  await press(tester, find.byKey(const Key('tool-editor')));
  await tester.pump(const Duration(seconds: 1));
  await picture(tester, '8-editor');
  // Time for the work to be written to this computer.
  await tester.pump(const Duration(seconds: 3));
}
