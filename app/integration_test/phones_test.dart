import 'package:collabrater/speech.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

/// Runs on Google's real phones. Nobody stands beside them, so nothing here needs a helper from outside.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a new person signs up and uses the app on a real phone', (tester) async {
    await firstUse(tester);
    await press(tester, find.byKey(const Key('closeEditor')));
    await tester.pump(const Duration(seconds: 1));
    await say(tester, 'test crisis');
    await waitFor(tester, find.textContaining('988'));
  }, timeout: const Timeout(Duration(minutes: 8)));

  testWidgets('voices never break the app', (tester) async {
    final speech = Speech();
    await speech.begin().timeout(const Duration(seconds: 30));
    // ignore: avoid_print
    print('Voices on this device: ${speech.voiceNames.length}');
  });
}
