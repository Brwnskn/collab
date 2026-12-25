import 'package:collabrater/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('a new person signs up and uses the app on Windows', (tester) async {
    await app.main();
    await tester.pump(const Duration(milliseconds: 1500));
    await picture(tester, '0-first');
    await press(tester, find.text('Create account'));
    await press(tester, find.byKey(const Key('month')));
    await press(tester, find.text('May').last);
    await tester.enterText(find.byKey(const Key('year')), '1965');
    await press(tester, find.text('Continue'));
    await press(tester, find.text('I agree'));
    await tester.enterText(find.byKey(const Key('email')), 'test@example.com');
    await press(tester, find.text('Send my code'));
    await waitFor(tester, find.byKey(const Key('code')));
    final shown = (find.textContaining(RegExp(r'\d{6}')).evaluate().first.widget as EditableText).controller.text;
    await tester.enterText(find.byKey(const Key('code')), RegExp(r'\d{6}').firstMatch(shown)![0]!);
    await press(tester, find.text('Sign in'));
    await waitFor(tester, find.text('What should they work on?'));
    await picture(tester, '1-new');

    await tester.enterText(find.byKey(const Key('message')), 'Plan a sale for a bike shop');
    await press(tester, find.byKey(const Key('send')));
    await waitFor(tester, find.textContaining('with no source'));
    await waitFor(tester, find.byKey(const Key('send')));
    await press(tester, find.text('Approve'));
    await picture(tester, '2-chat');

    await press(tester, find.byKey(const Key('plan')));
    await waitFor(tester, find.text('1. Decide what finished looks like'));
    await picture(tester, '3-plan');
    await closePanel(tester);
    if (find.byKey(const Key('settings')).evaluate().isEmpty) await press(tester, find.byType(PopupMenuButton<int>));
    await press(tester, find.text('Settings'));
    await picture(tester, '4-settings');
    await closePanel(tester);
    await press(tester, find.text('Remove ads'));
    await picture(tester, '5-plans');
    await closePanel(tester);
    if (find.text('Writing editor').evaluate().isEmpty) await press(tester, find.byType(PopupMenuButton<int>));
    await press(tester, find.text('Writing editor'));
    await tester.pump(const Duration(seconds: 1));
    await picture(tester, '6-editor');
    // Time for the work to be written to this computer.
    await tester.pump(const Duration(seconds: 3));
  });
}
