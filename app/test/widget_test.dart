import 'dart:convert';

import 'package:collabrater/api.dart';
import 'package:collabrater/app.dart';
import 'package:collabrater/session.dart' as s;
import 'package:collabrater/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<s.Session> open(WidgetTester tester, {Size size = const Size(1200, 900)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = s.Session(PracticeApi(clock: () => DateTime(2026, 12, 25)), MemoryStore(), practice: true);
  await tester.pumpWidget(CollabRaterApp(session: session));
  await session.begin();
  await tester.pumpAndSettle();
  return session;
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> enterBirth(WidgetTester tester, String year) async {
  await tap(tester, find.byKey(const Key('month')));
  await tester.tap(find.text('May').last);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('year')), year);
  await tap(tester, find.text('Continue'));
}

void main() {
  testWidgets('an adult signs up, signs out, signs back in and deletes the account', (tester) async {
    final session = await open(tester);
    await tap(tester, find.text('Create account'));
    await enterBirth(tester, '1965');
    expect(find.textContaining('may not use CollabRater to threaten'), findsOneWidget);
    expect(find.textContaining('a service provider, not an AI company'), findsOneWidget);
    await tap(tester, find.text('I agree'));
    await tester.enterText(find.byKey(const Key('email')), 'carl@example.com');
    await tap(tester, find.text('Send my code'));
    await tester.enterText(find.byKey(const Key('code')), session.api.practiceCode!);
    await tap(tester, find.text('Sign in'));
    expect(find.text('Signed in as carl@example.com'), findsOneWidget);

    await tap(tester, find.text('Sign out'));
    await tap(tester, find.text('I already have an account'));
    await tester.enterText(find.byKey(const Key('email')), 'carl@example.com');
    await tap(tester, find.text('Send my code'));
    await tester.enterText(find.byKey(const Key('code')), session.api.practiceCode!);
    await tap(tester, find.text('Sign in'));
    expect(find.text('Your account'), findsOneWidget);

    await tap(tester, find.text('Delete my account'));
    await tap(tester, find.byKey(const Key('confirmDelete')));
    expect(find.text('Your account is deleted'), findsOneWidget);
  });

  testWidgets('someone under 18 is refused and cannot change the date', (tester) async {
    await open(tester);
    await tap(tester, find.text('Create account'));
    await enterBirth(tester, '2012');
    expect(find.textContaining('for adults 18 and over. You can’t'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('year')), '1980');
    await tap(tester, find.text('Continue'));
    expect(find.textContaining('for adults 18 and over. You can’t'), findsOneWidget);
  });

  testWidgets('a wrong code is refused in plain words', (tester) async {
    final session = await open(tester);
    await tap(tester, find.text('Create account'));
    await enterBirth(tester, '1980');
    await tap(tester, find.text('I agree'));
    await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
    await tap(tester, find.text('Send my code'));
    await tester.enterText(find.byKey(const Key('code')), session.api.practiceCode == '000000' ? '000001' : '000000');
    await tap(tester, find.text('Sign in'));
    expect(find.textContaining('That code is wrong or has expired'), findsOneWidget);
  });

  testWidgets('every screen fits a small phone in every language, light and dark', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final session = await open(tester, size: const Size(320, 640));
    session.account = const Account('a.rather.long.address@example-company.com', paid: true);
    session.devices = const [SignedInDevice('Windows', thisDevice: true)];
    session.error = ApiError('bad_code');
    for (final language in ['en', 'de', 'ar']) {
      session.setLanguage(language);
      session.setTheme(language == 'de' ? ThemeMode.dark : ThemeMode.light);
      for (final step in s.Step.values.where((x) => x != s.Step.loading)) {
        session.step = step;
        session.setLanguage(language);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$language $step');
      }
    }
    expect(Directionality.of(tester.element(find.byType(Card).first)), TextDirection.rtl);
  });

  test('talks to the server the way the server expects', () async {
    final seen = <String>[];
    final api = HttpApi(
      Uri.parse('https://example.com'),
      client: MockClient((request) async {
        seen.add('${request.method} ${request.url.path} ${request.body}');
        if (request.url.path == '/v1/verify') return http.Response(jsonEncode({'error': 'slow_down', 'retryAfter': 90}), 429);
        return http.Response(jsonEncode({'sent': true}), 200);
      }),
    );
    await api.sendCode('d' * 32, 'a@example.com', 'en', birth: const Birth(1980, 5), notice: 'draft-1');
    expect(jsonDecode(seen.single.split(' ').skip(2).join(' ')), {
      'deviceId': 'd' * 32,
      'email': 'a@example.com',
      'language': 'en',
      'signup': {'birthYear': 1980, 'birthMonth': 5, 'acceptedNotice': 'draft-1'},
    });
    await expectLater(
      api.verify('a@example.com', '1', 'Windows'),
      throwsA(isA<ApiError>().having((e) => e.name, 'name', 'slow_down').having((e) => e.retryAfter, 'wait', 90)),
    );
  });

  test('stays signed in after closing, and says so when offline', () async {
    final store = MemoryStore();
    await store.write('token', 't');
    final offline = s.Session(HttpApi(Uri.parse('https://x.test'), client: MockClient((_) async => throw Exception())), store);
    await offline.begin();
    expect(offline.step, s.Step.unreachable);
    expect(offline.error?.name, 'offline');
    expect(await store.read('token'), 't', reason: 'being offline must not sign anyone out');
  });
}
