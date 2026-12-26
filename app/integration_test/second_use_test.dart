import 'package:collabrater/device.dart';
import 'package:collabrater/main.dart' as app;
import 'package:collabrater/tester.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('after closing, the app remembers the person and their work', (tester) async {
    await app.main();
    await press(tester, find.text('Plan a sale for a bike shop'));
    await waitFor(tester, find.textContaining('with no source'));
    await press(tester, find.byKey(const Key('plan')));
    await waitFor(tester, find.text('1. Decide what finished looks like'));
    await closePanel(tester);
    await tester.enterText(find.byKey(const Key('message')), 'test crisis');
    await press(tester, find.byKey(const Key('send')));
    await waitFor(tester, find.textContaining('988'));
    await waitFor(tester, find.byKey(const Key('send')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Combine into one answer').hitTestable(), findsOneWidget, reason: 'the end of the chat is in view');
    await picture(tester, '7-crisis');
  });

  testWidgets('the tester lock knows this computer', (tester) async {
    final id = await phoneId();
    expect(id, matches(RegExp(r'^[0-9a-fA-F-]{36}$')));
    expect(await phoneId(), id);
    expect(await TesterLock.numberFor(id), matches(RegExp(r'^[2-9A-Z]{4}-[2-9A-Z]{4}$')));
  });
}
