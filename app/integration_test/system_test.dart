import 'dart:async';
import 'dart:convert';

import 'package:collabrater/ai.dart';
import 'package:collabrater/api.dart';
import 'package:collabrater/app.dart';
import 'package:collabrater/device.dart';
import 'package:collabrater/export.dart';
import 'package:collabrater/session.dart' as s;
import 'package:collabrater/speech.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/storage_policy.dart';
import 'package:collabrater/tester.dart';
import 'package:collabrater/ui.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

/// The real app on a real Mac, a real Linux computer and a pretend iPhone. tools/system_pictures.py keeps the pictures.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a new person signs up and uses the app', (tester) async {
    await firstUse(tester);

    // What was written is really on the device, locked, and opens again.
    final storage = await AppStorage.open(persistent: true, practice: true,
        fixtureId: const String.fromEnvironment('CI_TEST_RUN'));
    final file = storage.file!;
    expect(utf8.decode(await file.readAsBytes(), allowMalformed: true), isNot(contains('bike shop')));
    final again = Workspace(storage.vault, practice: true);
    await again.open();
    expect(again.damaged, isFalse);
    expect(again.chats.first.messages.first.text, 'Plan a sale for a bike shop');
    again.dispose();

    if (find.byKey(const Key('closeEditor')).evaluate().isNotEmpty) await tester.tap(find.byKey(const Key('closeEditor')));
    await tester.pump(const Duration(seconds: 1));
    await say(tester, 'test crisis');
    await waitFor(tester, find.textContaining('988'));
    await waitFor(tester, find.byKey(const Key('send')));
    await picture(tester, '7-crisis');
  });

  testWidgets('the tester lock knows this device', (tester) async {
    final id = await phoneId();
    expect(id, matches(RegExp(r'^[0-9A-Fa-f-]{32,36}$')));
    expect(await phoneId(), id);
    expect(await TesterLock.numberFor(id), matches(RegExp(r'^[2-9A-Z]{4}-[2-9A-Z]{4}$')));
    // The lock keeps its code here. Without this, a tester would need a new code every time.
    final isolated = NamespacedStore(SecureStore(), kTestNamespace);
    await isolated.write('systemTest', 'kept');
    expect(await isolated.read('systemTest'), 'kept');
    await isolated.write('systemTest', null);
  });

  testWidgets('voices never break the app', (tester) async {
    final speech = Speech();
    await speech.begin().timeout(const Duration(seconds: 30));
    // ignore: avoid_print
    print('Voices on this device: ${speech.voiceNames.length}');
    await finishedSound();
    expect(await rootBundle.loadString('platform/android/fonts/LICENSES.txt'), contains('OPEN FONT LICENSE'));
  });

  testWidgets('the setup shows every step, and simulated providers reject invalid keys', (tester) async {
    final store = MemoryStore();
    await store.write('practiceAccounts', 'test@example.com');
    await store.write('practiceSignedIn', 'test@example.com');
    await store.write('token', 'practice');
    final session = s.Session(PracticeApi(store), store, practice: true);
    final w = Workspace(Vault(null, store), practice: true, needsKeys: true,
      makeClient: () => MockClient((_) async => http.Response('invalid API key', 401)));
    await tester.pumpWidget(CollabRaterApp(session: session, workspace: w, speech: Speech()));
    await w.open();
    await session.begin();
    await press(tester, find.byKey(const Key('agreeBox')));
    await press(tester, find.byKey(const Key('agreeTerms')));
    await waitFor(tester, find.byKey(const Key('setupNext')));
    await picture(tester, '8-setup-1');
    await press(tester, find.byKey(const Key('setupNext')));
    await picture(tester, '8-setup-2');
    w.setPlace('us');
    await tester.pump(const Duration(milliseconds: 300));
    await press(tester, find.byKey(const Key('setupNext')));
    await picture(tester, '8-setup-3');
    await press(tester, find.byKey(const Key('get-gemini')));
    await picture(tester, '8-setup-4');
    await press(tester, find.byKey(const Key('yes')));
    await picture(tester, '8-setup-5');
    // No real provider traffic in this controlled test.
    for (final ai in ['gemini', 'groq']) {
      final said = await tester.runAsync(() async {
        try {
          await w.addKey(ai, 'not-a-real-key', trial: true);
          return 'accepted';
        } on AiProblem catch (e) {
          return e.name;
        }
      });
      expect(said, 'bad_key', reason: ai);
      expect(w.hasKey(ai), isFalse);
    }
    await tester.pumpWidget(const SizedBox());
    w.dispose();
  });

  // Last, because the system's window stays open and nobody here can press its button.
  testWidgets('the system’s own save window opens for a finished document', (tester) async {
    final pdf = await toPdf(const [
      Block([Run('Verkauf für Παύλος, Жана and مرحبا')], heading: 1),
      Block([Run('Bold', bold: true), Run(' and '), Run('italic', italic: true)]),
    ]);
    expect(utf8.decode(pdf, allowMalformed: true), startsWith('%PDF'));
    var answered = false;
    unawaited(saveFile('Test plan.pdf', pdf, ask: true).whenComplete(() => answered = true));
    await tester.pump(const Duration(seconds: 6));
    await http.post(Uri.parse('${const String.fromEnvironment('PICTURES')}/screen-save.png'));
    expect(answered, isFalse, reason: 'the window is open and waits for the user');
  });
}
