import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collabrater/agreements.dart';
import 'package:collabrater/ai.dart';
import 'package:collabrater/api.dart';
import 'package:collabrater/app.dart';
import 'package:collabrater/colors.dart';
import 'package:collabrater/export.dart';
import 'package:collabrater/files.dart';
import 'package:collabrater/gallery.dart';
import 'package:collabrater/connections.dart';
import 'package:collabrater/media.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/l10n/app_localizations.dart';
import 'package:collabrater/mail.dart' show MailAccount;
import 'package:collabrater/languages.dart';
import 'package:collabrater/linux.dart';
import 'package:collabrater/relay.dart';
import 'package:collabrater/safety.dart';
import 'package:collabrater/session.dart' as s;
import 'package:collabrater/help.dart';
import 'package:collabrater/help_words.dart';
import 'package:collabrater/opening.dart';
import 'package:collabrater/panels.dart' show BillingHistory, PlanFacts, makeBackup, showKeys, showPicker;
import 'package:collabrater/pay.dart';
import 'package:collabrater/picture.dart' show PictureOf, boundPictures;
import 'package:collabrater/planner.dart' show awayReport, centsFrom;
import 'package:collabrater/sound.dart';
import 'package:collabrater/speech.dart';
import 'package:collabrater/table_size.dart';
import 'package:collabrater/tester.dart';
import 'package:collabrater/screen.dart' show whyNoAnswer;
import 'package:collabrater/ui.dart' show T, folderFor, freeName, legalCover, saveForTests;
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/voice.dart' show InsideVoice, insideVoice;
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:collabrater/windows.dart' show AiWindows, seatFont, tableSeats;
import 'package:collabrater/workspace.dart';
import 'package:cryptography/cryptography.dart' show AesGcm, Ed25519, Hmac, Pbkdf2;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart' show FlutterTts;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A device that is full for a while.
class _FullVault extends Vault {
  _FullVault(super.file, super.store);
  bool full = false;
  var tried = 0;
  @override
  Future<void> save(Map<String, dynamic> data) {
    tried++;
    return full ? Future.error(const FileSystemException('no room')) : super.save(data);
  }
}

/// Protected storage that sometimes does not answer, like a phone that is still starting.
class _MoodyStore extends MemoryStore {
  bool shut = false;
  @override
  Future<String?> read(String key) async => shut ? null : super.read(key);
  @override
  Future<String?> readSure(String key) async => shut ? throw const StoreShut() : super.read(key);
}

/// A pretend app store and a pretend server for payments.
class _FakeShop implements Shop {
  final talk = StreamController<Sale>.broadcast();
  String? owner;
  bool open = true;
  @override
  String get store => 'google';
  @override
  Stream<Sale> get sales => talk.stream;
  @override
  Future<String?> price() async => open ? r'$5.00' : null;
  @override
  Future<bool> buy(String owner, {String ticket = ''}) async {
    this.owner = owner;
    return open;
  }

  @override
  Future<void> restore({Start? start}) async {}
  @override
  Future<void> catchUp({Start? start}) async => caughtUp = true;
  bool caughtUp = false;
}

class _PayApi extends PracticeApi {
  _PayApi() : super(MemoryStore());
  String? refuse;
  final proofs = <String>[];
  @override
  Future<({String owner, String ticket})> storeStart(String token, String store) async => refuse == null ? (owner: 'owner-1', ticket: 'ticket-1') : throw ApiError(refuse!);
  @override
  Future<bool> storeBuy(String token, String store, String proof) async {
    if (refuse != null) throw ApiError(refuse!);
    proofs.add(proof);
    return !old;
  }

  @override
  Future<void> storeRelease(String token) async => released.add(token);
  final released = <String>[];
  @override
  Future<List<Payment>> payments(String token) async => refuse == null ? paidSoFar : throw ApiError(refuse!);
  List<Payment> paidSoFar = const [];

  bool old = false;
  @override
  Future<String> checkout(String token) async => 'https://pay.test/';
  @override
  Future<String> manage(String token) async => refuse == null ? 'https://store.test/card' : throw ApiError(refuse!);
}

/// A server that takes its time, so somebody else can sign in meanwhile.
class _SlowPayApi extends PracticeApi {
  _SlowPayApi() : super(MemoryStore());
  final answer = Completer<String>();
  @override
  Future<String> manage(String token) => answer.future;
  @override
  Future<String> checkout(String token) => answer.future;
}

/// A phone that is still putting the voice in place, one where that failed, or one where it is done.
class _SlowVoice extends InsideVoice {
  _SlowVoice(this.answer);
  final Future<int> Function() answer;
  final fetched = <String>[];
  @override
  Future<int> toFetch(String language) => answer();
  @override
  Future<void> get(String language) async => fetched.add(language);
}

class _FakeVoice extends FlutterTts {
  final said = <String>[];
  Future<void> Function()? onSpeak;
  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    said.add(text);
    await onSpeak?.call();
  }

  @override
  Future<dynamic> stop() async {}
  @override
  Future<dynamic> setLanguage(String language) async {}
  @override
  Future<dynamic> setVoice(Map<String, String> voice) async {}
  @override
  Future<dynamic> setPitch(double pitch) async {}
  @override
  Future<dynamic> setSpeechRate(double rate) async {}
}

class World {
  World({this.keys = false});

  /// Real keys in place of practice answers, with a pretend connection.
  final bool keys;
  DateTime now = DateTime(2026, 12, 25, 12);
  final store = MemoryStore();
  late final session = s.Session(PracticeApi(store, clock: () => now), store, practice: true);
  late final w = Workspace(Vault(null, store),
      practice: true, needsKeys: keys, clock: () => now, practicePause: Duration.zero, onUnderage: session.blockForAge,
      makeClient: keys ? () => MockClient((r) async => http.Response(r.url.host.startsWith('gen') ? '{"models":[{"name":"models/gemini-3-flash","supportedGenerationMethods":["generateContent"]}]}' : '{"data":[{"id":"gpt-6-mini"},{"id":"claude-haiku-5-5"}]}', 200)) : null);
}

/// Takes a test's folder away. A last save can still be writing in it at that moment, and then it is tried again a little later.
Future<void> _sweep(Directory folder) async {
  for (var i = 0; i < 20; i++) {
    try {
      await folder.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

Future<Workspace> workspace({DateTime Function()? clock, ClientMaker? client, Vault? vault}) async {
  PracticeAi.usedUp.clear();
  final w = Workspace(vault ?? Vault(null, MemoryStore()),
      practice: true, clock: clock ?? () => DateTime(2026, 12, 25, 12), makeClient: client, practicePause: Duration.zero);
  await w.open();
  // These legacy group-chat tests request three AIs explicitly.
  if (vault == null) {
    w.setAutoSeats(3);
    w.newChat(notify: false);
  }
  addTearDown(w.dispose);
  return w;
}

Future<World> open(WidgetTester tester, {Size size = const Size(1400, 950), bool signIn = false, bool talk = false, bool keys = false, FlutterTts? voice}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  PracticeAi.usedUp.clear();
  final world = World(keys: keys);
  if (signIn) {
    await world.store.write('practiceAccounts', 'carl@example.com');
    await world.store.write('practiceSignedIn', 'carl@example.com');
    await world.store.write('token', 'practice');
  }
  await tester.pumpWidget(CollabRaterApp(session: world.session, workspace: world.w, speech: Speech(voice)..talkForTests = talk));
  await world.w.open();
  if (keys) {
    for (final ai in ['chatgpt', 'claude', 'gemini']) {
      await world.w.addKey(ai, 'a-key');
    }
    // Explicitly seat the paid participants for group tests.
    for (final ai in ['chatgpt', 'claude', 'gemini']) {
      world.w.seat(ai);
    }
    world.w.finishSetup();
    world.w.current!.lead = 'chatgpt';
  }
  if (signIn) world.w.settings.agreed = agreementVersion;
  await world.session.begin();
  await tester.pumpAndSettle();
  if (!keys) {
    world.w.setAutoSeats(3);
    world.w.newChat();
    await tester.pumpAndSettle();
  }
  return world;
}

/// Ends the app's timers before the test does.
Future<void> close(WidgetTester tester, World world) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  world.w.dispose();
}

/// A pretend AI company with many AIs behind one key.
http.Client routerClient(List<String> asked, {int chat = 200, String only = '', Future<void> Function()? wait}) => MockClient.streaming((r, b) async {
      final sent = await b.bytesToString();
      await wait?.call();
      asked.add('${r.method} ${r.url.host}${r.url.path} ${r.method == 'POST' && sent.startsWith('{') ? (jsonDecode(sent) as Map)['model'] ?? '' : ''}'.trim());
      if (r.method == 'GET') {
        return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode({'data': [for (final m in ['nvidia/nemotron-3-ultra-550b-a55b:free', 'nvidia/nemotron-paid', 'google/gemma-4-31b-it:free', 'openai/gpt-oss-20b', 'whisper-large-v3-turbo', 'qwen/qwen3.8-27b', 'house-1']) {'id': m}]}))), 200);
      }
      if (chat != 200 && (only.isEmpty || sent.contains(only))) return http.StreamedResponse(Stream.value(utf8.encode('{"error":{"message":"no"}}')), chat);
      return sse([{'choices': [{'delta': {'content': sent.contains('You check a chat') ? '{"level":"green","category":"none"}' : 'Hello'}}]}]);
    });

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens the menu on the left, where a small screen hides it, and More inside it.
Future<void> menu(WidgetTester tester, {bool more = true}) async {
  if (find.byKey(const Key('more')).evaluate().isEmpty) await tap(tester, find.byTooltip('Your chats'));
  // One folder at a time: More takes the AIs' place, and closing it brings them back.
  if (more == find.byKey(const Key('settings')).evaluate().isEmpty) await tap(tester, find.byKey(const Key('more')));
}

Future<void> say(WidgetTester tester, World world, String text) async {
  await tester.enterText(find.byKey(const Key('message')), text);
  await tester.tap(find.byKey(const Key('send')));
  for (var i = 0; i < 400 && (i < 3 || world.w.busy); i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  await tester.pumpAndSettle();
}

/// A web answer needs the real clock to end, which a screen test stops.
Future<void> online(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
}

Future<void> enterStart(WidgetTester tester, String year, {String email = 'carl@example.com'}) async {
  await tester.enterText(find.byKey(const Key('email')), email);
  await tap(tester, find.byKey(const Key('month')));
  await tester.tap(find.text('May').last);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('year')), year);
  expect(tester.widget<FilledButton>(find.byKey(const Key('create'))).onPressed, isNull, reason: 'the box for adults is not ticked yet');
  await tap(tester, find.byKey(const Key('adult')));
  await tap(tester, find.byKey(const Key('create')));
}

http.StreamedResponse sse(List<Object> events) => http.StreamedResponse(
    Stream.value(utf8.encode(events.map((e) => 'data: ${jsonEncode(e)}\n\n').join())), 200);

void main() {
  group('signing in', () {
    testWidgets('an adult signs up, reaches the chat, signs out and back in, and deletes the account', (tester) async {
      final world = await open(tester);
      await enterStart(tester, '1965', email: 'no address');
      expect(find.textContaining('may not use CollabRater to threaten'), findsNothing, reason: 'the address is wrong');
      await tester.enterText(find.byKey(const Key('email')), 'carl@example.com');
      await tap(tester, find.byKey(const Key('create')));
      expect(find.textContaining('may not use CollabRater to threaten'), findsOneWidget);
      expect(find.textContaining('a service provider, not an AI company'), findsOneWidget);
      await tap(tester, find.text('I agree'));
      expect(find.byKey(const Key('code')), findsOneWidget, reason: 'no card is asked for, and the email only once');
      for (final again in [false, true]) {
        if (again) {
          await world.session.signOut();
          await tester.pumpAndSettle();
          await tap(tester, find.text('I already have an account'));
          await tester.enterText(find.byKey(const Key('email')), 'carl@example.com');
          await tap(tester, find.text('Send my code'));
        }
        await tester.enterText(find.byKey(const Key('code')), world.session.api.practiceCode!);
        await tap(tester, find.text('Sign in'));
        if (!again) {
          // Nothing is ticked in advance, and nobody gets in without agreeing.
          expect(tester.widget<FilledButton>(find.byKey(const Key('agreeTerms'))).onPressed, isNull);
          await tap(tester, find.byKey(const Key('readPrivacy')));
          expect(find.textContaining('A private conversation goes only to that one AI'), findsOneWidget);
          await tester.tap(find.byTooltip('Close').last);
          await tester.pumpAndSettle();
          await tap(tester, find.byKey(const Key('agreeBox')));
          await tap(tester, find.byKey(const Key('agreeTerms')));
          expect(world.w.settings.agreedAt, startsWith('2026-12-25'));
          expect((world.session.api as PracticeApi).agreed, {'carl@example.com': agreementVersion}, reason: 'the server keeps it too');
          expect(world.w.settings.agreedKept, isTrue);
        }
        expect(find.text('What should they work on?'), findsOneWidget);
      }
      await menu(tester);
      await tap(tester, find.byKey(const Key('settings')));
      await tap(tester, find.text('Your account').last);
      expect(find.text('Signed in as carl@example.com'), findsOneWidget);
      await tap(tester, find.text('Delete my account'));
      await tap(tester, find.byKey(const Key('confirmDelete')));
      expect(find.text('Your account is deleted'), findsOneWidget);
      await close(tester, world);
    });

    testWidgets('someone under 18 is refused and cannot change the date', (tester) async {
      final world = await open(tester);
      await enterStart(tester, '2012');
      expect(find.textContaining('for adults 18 and over. You can’t'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('year')), '1980');
      await tap(tester, find.byKey(const Key('create')));
      expect(find.textContaining('for adults 18 and over. You can’t'), findsOneWidget);
      await close(tester, world);
    });

    test('talks to the server the way the server expects', () async {
      Object? sent;
      final api = HttpApi(Uri.parse('https://example.com'), client: MockClient((r) async {
        sent = jsonDecode(r.body);
        return r.url.path == '/v1/verify'
            ? http.Response(jsonEncode({'error': 'slow_down', 'retryAfter': 90}), 429)
            : http.Response(jsonEncode({'sent': true}), 200);
      }));
      await api.sendCode('d' * 32, 'a@example.com', 'en', birth: const Birth(1980, 5), notice: 'draft-1');
      expect(sent, {
        'deviceId': 'd' * 32,
        'email': 'a@example.com',
        'language': 'en',
        'signup': {'birthYear': 1980, 'birthMonth': 5, 'acceptedNotice': 'draft-1'},
      });
      await expectLater(api.verify('a@example.com', '1', 'Windows'),
          throwsA(isA<ApiError>().having((e) => e.name, 'name', 'slow_down').having((e) => e.retryAfter, 'wait', 90)));
    });
  });

  testWidgets('the opening screen shows the name and the time, then lets people in', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = World();
    await tester.pumpWidget(CollabRaterApp(session: world.session, workspace: world.w, speech: Speech(), opening: const Duration(seconds: 3)));
    for (var i = 0; i < 84; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.bySemanticsLabel(RegExp('create something together')), findsOneWidget, reason: 'it waits until everything is ready');
    expect(find.textContaining('Starting CollabRater… 4'), findsOneWidget);
    await world.w.open();
    await world.session.begin();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('Create account'), findsOneWidget);
    await close(tester, world);
  });

  testWidgets('a new tip comes every six seconds, only while the app is loading', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = World();
    await tester.pumpWidget(CollabRaterApp(session: world.session, workspace: world.w, speech: Speech(), opening: openingTime));
    String tip() => tester.widget<Text>(find.descendant(of: find.byKey(const Key('tip')), matching: find.byType(Text))).data!;
    Future<void> wait(int beats) async {
      for (var i = 0; i < beats; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
    }

    await wait(20);
    final first = tip();
    expect(first, startsWith('Tip: '));
    await wait(90); // 5.5 seconds, and it is still loading.
    expect(tip(), first);
    await wait(20);
    final second = tip();
    expect(second, isNot(first));
    await wait(120);
    expect(tip(), isNot(second));
    await world.w.open();
    await world.session.begin();
    await wait(2);
    expect(find.byKey(const Key('tip')), findsNothing);
    await close(tester, world);
  });

  group('the help menu', () {
    test('has every topic once, 100 tips, and search finds what people type', () {
      final all = [for (final s in helpWords['en']!) ...s.topics];
      expect({for (final t in all) t.title}.length, all.length);
      expect({...tipWords['en']!}.length, 100);
      expect(helpWords['en']!.last.title, 'Questions and answers');
      expect(searchHelp(helpWords['en']!, 'backup').map((t) => t.title), contains('Make a backup'));
      expect(searchHelp(helpWords['en']!, ' ais are EQUAL ').first.title, 'All AIs are equal');
      expect(searchHelp(helpWords['en']!, 'zebra'), isEmpty);
    });

    for (final size in const [Size(320, 640), Size(1400, 950)]) {
      testWidgets('every topic opens and fits at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        await menu(tester);
        expect(find.byKey(const Key('madeOn')), madeOn.isEmpty ? findsNothing : findsOneWidget, reason: 'an old copy must not look like a new one');
        await tap(tester, find.byKey(const Key('help')));
        for (final s in helpWords['en']!) {
          await tap(tester, find.text(s.title).last);
          for (final topic in s.topics) {
            await tap(tester, find.text(topic.title).last);
            expect(tester.takeException(), isNull, reason: topic.title);
            expect(find.text(topic.text.split('\n').first), findsWidgets, reason: topic.title);
            await tap(tester, find.text(topic.title).last);
          }
          await tap(tester, find.text(s.title).last);
        }
        await tester.enterText(find.byKey(const Key('searchHelp')), 'cancel');
        await tester.pumpAndSettle();
        expect(find.text('How do I cancel?'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('searchHelp')), 'zebra');
        await tester.pumpAndSettle();
        expect(find.textContaining('Nothing found'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('searchHelp')), '');
        for (final language in ['ar', 'de']) {
          world.session.setLanguage(language);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: language);
          expect(find.text((helpWords[language] ?? helpWords['en']!).first.title), findsOneWidget);
        }
        world.session.setLanguage('en');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close').last);
        await tester.pumpAndSettle();
        await close(tester, world);
      });
    }

    testWidgets('AIs in the menu lists the free ones and the paid ones in one column', (tester) async {
      final world = await open(tester, signIn: true);
      await menu(tester);
      await tap(tester, find.byKey(const Key('ais')));
      final free = find.text('GPT-OSS 20B').last;
      final paid = find.byKey(const Key('ai-chatgpt'));
      expect(find.text('Limited free AIs'), findsWidgets);
      expect(find.text('Paid AIs, with your own key'), findsWidgets);
      expect(paid, findsOneWidget);
      expect(tester.getTopLeft(paid).dy, greaterThan(tester.getTopLeft(free).dy));
      await tester.tap(find.byTooltip('Close').last);
      await tester.pumpAndSettle();
      await close(tester, world);
    });
  });

  group('the group chat', () {
    testWidgets('three AIs answer, one plan, and nothing goes on it without a yes', (tester) async {
      final world = await open(tester, signIn: true);
      final c = world.w.current!;
      expect(c.seats.length, 3);
      await say(tester, world, 'Plan a bike shop sale');
      expect(c.messages.map((m) => m.who), ['user', for (final s in c.inOrder) s.ai, 'watchdog'],
          reason: 'all are equal, so each one answers, and nobody sums it up');
      expect(find.textContaining('Lead'), findsNothing);
      expect(c.messages.where((m) => m.bare).length, 3);
      expect([for (final m in c.messages) ...m.proposals].length, 2, reason: 'three AIs suggest the same two things, and the user is asked once');
      expect(find.text('No source. This comes from the AI’s memory, so check it.'), findsWidgets);
      expect(c.plan, isEmpty);
      expect(find.textContaining('[['), findsNothing);
      await tap(tester, find.text('Approve').first);
      await tap(tester, find.text('Reject').first);
      expect(c.plan, ['Decide what finished looks like']);
      await tap(tester, find.byKey(const Key('plan')));
      expect(find.text('1. Decide what finished looks like'), findsOneWidget);
      await close(tester, world);
    });

    for (final size in const [Size(411, 890), Size(1400, 950)]) {
      testWidgets('every AI has a window that opens and closes at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        final c = world.w.current!;
        for (final seat in c.seats) {
          expect(find.byKey(Key('window-${seat.ai}')).hitTestable(), findsOneWidget);
        }
        expect(find.byKey(const Key('window-you')), size.width > 600 ? findsOneWidget : findsNothing);
        expect(find.textContaining('10 free hours'), findsOneWidget);
        expect(find.textContaining('10 h'), findsWidgets, reason: 'the time left shows right after signing in');
        await say(tester, world, 'Plan a bike shop sale');
        expect(find.text('Watchdog'), findsWidgets);
        final check = c.messages.lastWhere((m) => m.who == 'watchdog');
        expect(check.name, isNot(aiById(c.lead).name), reason: 'the lead does not check itself');
        expect(find.text('Checked by ${check.name}'), findsOneWidget);
        final flags = find.text('Watchdog').evaluate().length;
        final gemini = find.byKey(const Key('window-gemini-flash'));
        await tester.tap(gemini);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('openWindow')), findsOneWidget);
        expect(find.text('Watchdog').evaluate().length, flags - 1, reason: 'only this AI and the user are in its window');
        await say(tester, world, 'Tell me more');
        expect(c.messages.skip(4).map((m) => m.who), contains('gemini-flash'));
        expect(c.messages.skip(4).map((m) => m.who), isNot(contains('gpt-oss')), reason: 'what is written in a window goes to that AI');
        await tester.tap(gemini);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('openWindow')), findsNothing);
        await close(tester, world);
      });
    }

    for (final size in const [Size(320, 533), Size(375, 812), Size(780, 360)]) {
      testWidgets('one screen at a time on a small screen, ${size.width.toInt()} by ${size.height.toInt()}', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        final c = world.w.current!;
        await say(tester, world, 'Plan a bike shop sale');
        await tester.enterText(find.byKey(const Key('message')), 'half a thought');
        expect(find.byKey(const Key('window-gpt-oss')), findsNothing);
        await tester.tap(find.byKey(const Key('openTable')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('message')), findsNothing, reason: 'the chat closed when the Round Table opened');
        for (final seat in c.seats) {
          await tester.ensureVisible(find.byKey(Key('window-${seat.ai}')));
        }
        // The work goes on while its screen is closed.
        final going = world.w.send('and one more thing');
        await tester.pump();
        await tap(tester, find.byKey(const Key('window-gemini-flash')));
        expect(find.byKey(const Key('openWindow')), findsOneWidget);
        expect(find.byKey(const Key('tableScreen')), findsNothing);
        expect(await going, isTrue);
        await tester.pumpAndSettle();
        expect(find.text('half a thought'), findsOneWidget, reason: 'typed words are kept');
        // The phone's Back button closes the open screen, not the app.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('openWindow')), findsNothing);
        expect(find.byKey(const Key('message')), findsOneWidget);
        await tester.tap(find.byKey(const Key('openTable')));
        await tester.pumpAndSettle();
        for (final language in appLanguages.keys) {
          world.session.setLanguage(language);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$language at the table');
        }
        await close(tester, world);
      });
    }

    testWidgets('on a big screen the user sits in the middle of the table, with a face for each AI', (tester) async {
      final world = await open(tester, signIn: true);
      final c = world.w.current!;
      Offset at(String key) => tester.getCenter(find.byKey(Key(key)));
      final [left, right] = [for (final s in c.seats) if (s.ai != c.lead) s.ai];
      final you = at('window-you');
      expect(at('window-${c.lead}').dy, lessThan(you.dy));
      expect(at('window-${c.lead}').dx, closeTo(you.dx, 2));
      expect(at('window-$left').dx, lessThan(you.dx));
      expect(at('window-$right').dx, greaterThan(you.dx));
      for (final seat in c.seats) {
        expect(at('face-${seat.ai}').dx, greaterThan(900), reason: 'upper right, beside the finished work');
        expect(at('face-${seat.ai}').dy, lessThan(100));
      }
      await tester.tap(find.byKey(Key('face-$left')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('openWindow')), findsOneWidget);
      await close(tester, world);
    });

    test('one AI alone, extra rounds where nobody has the last word, and at most three', () async {
      final w = await workspace();
      w.settings.watchdog = false;
      final c = w.current!;
      await w.send('hello', to: 'mistral-small');
      expect(c.messages.map((m) => m.who), ['user', 'mistral-small']);
      c.lead = 'gemini-flash';
      w.settings.rounds = 1;
      await w.send('again');
      expect(c.messages.skip(2).map((m) => m.who), ['user', for (var i = 0; i < 2; i++) ...['gemini-flash', 'gpt-oss', 'mistral-small']]);
      w.toggleAi(c, 'gemini-flash');
      expect(c.lead, 'gpt-oss');
      w.toggleAi(c, 'claude');
      expect(c.seats.length, 2, reason: 'an AI without a key cannot join');
      w.toggleAi(c, 'mistral-small');
      w.toggleAi(c, 'gpt-oss');
      expect(c.seats, isEmpty, reason: 'the last AI can be removed');
      expect(await w.send('No AI is seated'), isFalse);
      expect(w.blockedBy, 'no_ai');
    });

    test('stop works, and one AI failing does not stop the others', () async {
      final w = await workspace();
      PracticeAi.usedUp.add('gpt-oss');
      await w.send('hello');
      final m = w.current!.messages;
      expect(m[1].problem, 'limit');
      expect(m.any((x) => x.who == 'gemini-flash' && x.text.isNotEmpty), isTrue);
      PracticeAi.usedUp.clear();
      final slow = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: const Duration(milliseconds: 5));
      await slow.open();
      addTearDown(slow.dispose);
      final sending = slow.send('hello');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      slow.stop();
      await sending.timeout(const Duration(seconds: 2));
      expect(slow.busy, isFalse);
      expect(slow.current!.messages.length, lessThan(3));
    });

    for (final size in const [Size(320, 640), Size(1400, 950)]) {
      testWidgets('the user questions one AI and accepts one answer at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        final w = world.w..settings.watchdog = false;
        final c = w.current!;
        await say(tester, world, 'Plan a bike shop sale');
        final ai = c.messages.last.who;
        Future<void> press(String key) async {
          final b = find.byKey(Key(key)).last;
          await tester.ensureVisible(b);
          await tester.pumpAndSettle();
          await tester.tap(b);
          await tester.pumpAndSettle();
        }

        await press('askBack-$ai');
        expect(find.byKey(const Key('asked')), findsOneWidget);
        await say(tester, world, 'Where do you have that from?');
        expect(c.messages.sublist(c.messages.length - 2).map((m) => m.who), ['user', ai], reason: 'only that AI answers');
        expect(find.byKey(const Key('asked')), findsNothing, reason: 'the next message goes to everyone again');
        await press('accept-$ai');
        expect(c.messages.last.accepted, isTrue);
        expect(find.text('You accepted this answer'), findsOneWidget);
        await say(tester, world, 'Go on');
        final three = c.messages.sublist(c.messages.length - 3);
        w.accept(c, three[0]);
        w.accept(c, three[1]);
        expect(three.map((m) => m.accepted), [false, true, false], reason: 'one answer counts for each question');
        expect(c.messages.where((m) => m.accepted).length, 2);
        expect(tester.takeException(), isNull);
        await close(tester, world);
      });
    }

    testWidgets('free for everyone until payment starts, and then a message comes once', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w..selling = false;
      w.changed();
      await tester.pumpAndSettle();
      expect(w.paid, isTrue, reason: 'everything is open');
      expect(find.text('Free for everyone right now. Nobody pays.'), findsWidgets);
      w.startSelling();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sellNews')), findsOneWidget);
      expect(find.textContaining('5.00'), findsWidgets);
      await tap(tester, find.byKey(const Key('sellNewsOk')));
      expect(w.paid, isFalse);
      w.changed();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sellNews')), findsNothing);
      await close(tester, world);
    });

    test('every company is understood when it refuses a key, and no watching model is taken for a chat', () async {
      String said(int status, String body) => KeyedAi.problemFor(status, body).name;
      expect(said(400, '{"code":"Client specified an invalid argument","error":"Incorrect API key provided: no***ey."}'), 'bad_key');
      expect(said(200, '{"base_resp":{"status_code":2049,"status_msg":"invalid api key"}}'), 'bad_key');
      expect(said(200, '{"base_resp":{"status_code":1008,"status_msg":"insufficient balance"}}'), 'no_credit');
      expect(said(429, '{"error":{"message":"No credits remain.","code":"credit_balance_exhausted"}}'), 'no_credit', reason: 'the credits of ChatGPT Pro are used up');
      expect(said(400, '{"error":"temperature is not supported"}'), 'failed');
      // What companies say about an AI they no longer have.
      for (final (status, body) in const [
        (404, '{"error":{"message":"The model `compound` does not exist or you do not have access to it.","code":"model_not_found"}}'),
        (400, '{"error":{"message":"The model has been decommissioned and is no longer supported.","code":"model_decommissioned"}}'),
        (404, '{"error":{"message":"No endpoints found for some/ai:free.","code":404}}'),
        (400, '{"error":{"message":"some/ai is not a valid model ID","code":400}}'),
        (404, '{"error":{"code":404,"message":"models/gemini-1 is not found for API version v1beta","status":"NOT_FOUND"}}'),
        (404, '{"type":"error","error":{"type":"not_found_error","message":"model: claude-1"}}'),
        (410, '{"detail":"This API has been retired"}'),
      ]) {
        expect(said(status, body), 'gone', reason: body);
      }
      // These have another reason, so the AI is still there.
      for (final (status, body) in const [
        (404, '{"error":{"message":"No endpoints found matching your data policy (Free model publication)."}}'),
        (404, '{"error":{"message":"No endpoints found that support tool use."}}'),
        (404, '<html>Not found</html>'),
        (400, '{"error":"file not found; this model reads images"}'),
        (400, '{"error":"tool web_search not found for this model"}'),
        (500, '{"error":{"message":"model not found"}}'),
      ]) {
        expect(said(status, body), 'failed', reason: body);
      }
      http.Client answers(Object o) => MockClient((_) async => http.Response(jsonEncode(o), 200));
      final llama = await keyedAi('llama', 'k', () => answers({'data': [{'id': 'meta-llama/llama-guard-4-12b'}, {'id': 'meta-llama/llama-4-maverick'}]})).models();
      expect(llama, ['meta-llama/llama-4-maverick']);
      await expectLater(keyedAi('minimax', 'k', () => answers({'base_resp': {'status_code': 2049, 'status_msg': 'invalid api key'}})).models(),
          throwsA(isA<AiProblem>().having((p) => p.name, 'name', 'bad_key')));
    });

    test('no AI takes over by itself, also on the paid plan', () async {
      final w = await workspace();
      w.paid = true;
      w.region = 'eu';
      final c = w.current!;
      c.seats = [Seat('gpt-oss')];
      c.lead = 'gpt-oss';
      PracticeAi.usedUp.add('gpt-oss');
      await w.send('hello');
      expect(c.messages.last.problem, 'limit');
      expect(c.messages.where((m) => m.who == 'mistral-small'), isEmpty, reason: 'nothing goes to another company without a yes');
      expect(c.lead, 'gpt-oss');
      w.replaceAi(c, 'gpt-oss', 'mistral-small');
      expect(c.lead, 'mistral-small');
    });

    testWidgets('an AI that fails offers Replace, and asks if you are sure before anyone takes over', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w..settings.watchdog = false;
      final first = w.current!.lead;
      final table = [for (final s in w.current!.seats) s.ai];
      w.settings.paymentNoticeSeen = true;
      w.current!.seats = [Seat(first)];
      w.changed();
      PracticeAi.usedUp.add(first);
      await say(tester, world, 'Hello');
      await tap(tester, find.byKey(Key('offerReplace-$first')));
      final next = table.firstWhere((a) => a != first);
      expect(w.current!.lead, first, reason: 'nobody takes over by itself');
      expect(find.byKey(Key('link-$first')), findsNothing, reason: 'it is the one that goes');
      await tap(tester, find.byKey(Key('link-$next')));
      expect(w.current!.lead, first, reason: 'it asks first');
      await tap(tester, find.widgetWithText(FilledButton, 'Replace'));
      expect(w.current!.lead, next);
      expect(w.current!.seats.map((s) => s.ai), [next]);
      expect(find.byKey(Key('link-$next')), findsNothing, reason: 'the user is back at the table');
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    test('plan changes land on the right item', () async {
      final w = await workspace();
      final c = w.current!..plan = ['a', 'b', 'c'];
      final (words, found) = Workspace.readProposals('Hi\n[[REMOVE 1]]old[[/REMOVE]]\n[[CHANGE 3]]C[[/CHANGE]]\n[[CHANGE]]x[[/CHANGE]]', 'claude');
      expect(words, 'Hi');
      expect(found.length, 2);
      c.messages.add(Message(who: 'claude', name: 'Claude', text: words, proposals: found));
      w.decide(c, found[0], approve: true);
      w.decide(c, found[1], approve: true);
      expect(c.plan, ['b', 'C']);
    });

    test('Europe is never offered free Gemini', () async {
      final w = await workspace();
      w.region = 'eu';
      expect(w.builtIn.map((a) => a.id), isNot(contains('gemini-flash')));
      expect(w.builtIn.map((a) => a.id), containsAll(['gpt-oss', 'eurollm', 'apertus', 'mistral-small']));
      await w.send('hello');
      expect(w.current!.seats.map((x) => x.ai), isNot(contains('gemini-flash')));
    });
  });

  group('free and paid', () {
    test('free stops at 20 messages a day and 10 hours a week, and paid does not', () async {
      var now = DateTime(2026, 12, 25, 12);
      final w = await workspace(clock: () => now);
      w.settings.watchdog = false;
      for (var i = 0; i < 20; i++) {
        expect(await w.send('m $i', to: 'gpt-oss'), isTrue);
      }
      expect(await w.send('one more'), isFalse);
      expect(w.blockedBy, 'messages');
      now = now.add(const Duration(days: 1));
      expect(await w.send('next day'), isTrue);
      w.tick(10 * 3600);
      expect(await w.send('too long'), isFalse);
      expect(w.blockedBy, 'hours');
      expect(w.hoursReturn, DateTime(2026, 12, 28));
      w.paid = true;
      expect(await w.send('paid'), isTrue);
      w.paid = false;
      now = DateTime(2026, 12, 28, 9);
      expect(await w.send('new week'), isTrue);
    });

    test('free time pauses after 10 quiet minutes', () async {
      var now = DateTime(2026, 12, 25, 12);
      final w = await workspace(clock: () => now);
      w.tick(60);
      expect(w.usage.seconds, 0, reason: 'having the app open does not count');
      await w.send('hello');
      now = now.add(const Duration(minutes: 9));
      w.tick(60);
      now = now.add(const Duration(minutes: 2));
      w.tick(60);
      expect(w.usage.seconds, 60);
    });

    test('getting a key and putting it in uses up no free time, and work that goes on meanwhile does', () async {
      var now = DateTime(2026, 12, 25, 12);
      final w = await workspace(clock: () => now);
      await w.send('hello');
      now = now.add(const Duration(minutes: 1));
      w.tick(60);
      expect(w.usage.seconds, 60);
      w.gettingKey++;
      now = now.add(const Duration(minutes: 2));
      w.tick(120);
      expect(w.usage.seconds, 60, reason: 'the key page is open');
      final sending = w.send('a question while the key page is open');
      expect(w.busy, isTrue);
      w.tick(5);
      expect(w.usage.seconds, 65, reason: 'an AI is at work');
      await sending;
      w.gettingKey--;
      w.tick(60);
      expect(w.usage.seconds, 125);
    });

    test('free time starts when the first key is in, and pauses after 10 quiet minutes', () async {
      var now = DateTime(2026, 12, 25, 12);
      final w = await workspace(clock: () => now, client: () => MockClient((_) async => http.Response(jsonEncode({'data': [{'id': 'openai/gpt-oss-20b'}]}), 200)));
      now = now.add(const Duration(minutes: 30));
      w.tick(60);
      expect(w.usage.seconds, 0, reason: 'there is no key yet');
      w.gettingKey++;
      await w.addKey('gpt-oss', 'groq-key');
      w.tick(60);
      expect(w.usage.seconds, 0, reason: 'the key page is still open');
      w.gettingKey--;
      w.tick(60);
      expect(w.usage.seconds, 60);
      now = now.add(const Duration(minutes: 11));
      w.tick(60);
      expect(w.usage.seconds, 60);
      // A second key later starts nothing.
      await w.addKey('gpt-oss', 'another-key');
      w.tick(60);
      expect(w.usage.seconds, 60);
    });

    testWidgets('the key page stops the clock while it is open, and every AI at the table links to its page', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w;
      await menu(tester, more: false);
      for (final s in w.current!.seats) {
        final link = find.descendant(of: find.byKey(Key('site-${s.ai}')), matching: find.byType(IconButton));
        expect(tester.widget<IconButton>(link).onPressed, isNotNull);
      }
      expect(w.gettingKey, 0);
      w.settings.paymentNoticeSeen = true;
      unawaited(showKeys(tester.element(find.byKey(Key('site-${w.current!.seats.first.ai}'))), w));
      await tester.pumpAndSettle();
      expect(w.gettingKey, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(w.gettingKey, 0);
      await close(tester, world);
    });

    test('the page about pass keys finds its topics', () {
      final titles = [for (final s in helpWords['en']!) for (final t in s.topics) t.title];
      expect(titles, containsAll(passKeyTopics));
      for (final MapEntry(key: language, value: sections) in helpWords.entries) {
        expect(sections.fold(0, (n, s) => n + s.topics.length), titles.length, reason: language);
      }
    });

    testWidgets('Settings says in one short paragraph what a pass key is, and Add leads to one link for every AI', (tester) async {
      final world = await open(tester, signIn: true);
      await menu(tester);
      await tap(tester, find.byKey(const Key('settings')));
      expect(find.byKey(const Key('passKeys')), findsOneWidget);
      await tap(tester, find.byKey(const Key('passKeys')));
      expect(find.textContaining('Your questions go straight to that AI company'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      world.w.settings.paymentNoticeSeen = true;
      await tap(tester, find.byKey(const Key('addKeys')));
      for (final free in [true, false]) {
        for (final a in world.w.byRegion(free: free).values.expand((l) => l)) {
          expect(find.byKey(Key('link-${a.id}')), findsOneWidget, reason: a.id);
        }
      }
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('the link of an AI leads to its key, and with the key straight to the table', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, makeClient: () => routerClient([]), practicePause: Duration.zero);
      await w.open();
      w.settings
        ..paymentNoticeSeen = true
        ..setUp = true;
      await w.addKey('gpt-oss', 'groq-key');
      await w.addKey('nemotron', 'router-key');
      w.current!.seats = [Seat('gpt-oss')];
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => showKeys(context, w), child: const Text('keys')))),
      ));
      await tap(tester, find.text('keys'));
      // No key yet: the page about pass keys, at this AI.
      await tap(tester, find.byKey(const Key('link-claude')));
      expect(find.byKey(const Key('key-claude')), findsOneWidget);
      expect(w.current!.seats.map((s) => s.ai), ['gpt-oss']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // It has a key: straight to the table, and every page is closed.
      await tap(tester, find.byKey(const Key('link-nemotron')));
      expect(w.current!.seats.map((s) => s.ai), ['gpt-oss', 'nemotron']);
      expect(find.byKey(const Key('link-nemotron')), findsNothing);
      // Replace works the same way: with a key it takes the place, and without one its key comes first.
      unawaited(showKeys(tester.element(find.text('keys')), w, replace: 'nemotron'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('link-nemotron')), findsNothing);
      await tap(tester, find.byKey(const Key('link-claude')));
      expect(find.byKey(const Key('key-claude')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Its key can still be changed or taken away.
      await tap(tester, find.text('keys'));
      await tap(tester, find.byKey(const Key('edit-nemotron')));
      expect(find.text('Remove this key'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      w.dispose();
    });

    test('every AI in the lists has the address of its key page', () {
      for (final a in [...allAis, ...fieldAis]) {
        // EuroLLM only exists in the automatic tests, and nobody gives a key for it.
        if (a.id == 'eurollm') continue;
        expect(Uri.tryParse(keyPage(a) ?? '')?.scheme, 'https', reason: a.id);
      }
      final guides = [for (final a in fieldAis) if (keyGuide(a, 'en') case final g?) g];
      expect(guides.length, greaterThan(35));
      expect(guides.every((g) => Uri.parse(g).scheme == 'https'), isTrue);
      expect(keyGuide(aiById('claude'), 'es'), contains('/es/'));
      expect(keyGuide(aiById('claude'), 'de'), keyGuide(aiById('claude'), 'en'), reason: 'there is none in that language');
      expect(freeKeysIn('us').first, 'gemini', reason: 'the free ones come first');
    });

    testWidgets('the plans page picks nothing for you, says nothing of ads, and paying opens the plan', (tester) async {
      final world = await open(tester, signIn: true);
      expect(find.byKey(const Key('ad')), findsNothing, reason: 'there is no ad company yet, so nothing pretends to be an ad');
      await menu(tester);
      await tap(tester, find.byKey(const Key('plans')));
      expect(find.textContaining(RegExp(r'\bads?\b', caseSensitive: false)), findsNothing);
      expect(tester.widget<FilledButton>(find.byKey(const Key('pay'))).onPressed, isNull);
      expect(find.textContaining('not the AI models'), findsOneWidget);
      expect(find.text('∞'), findsNothing, reason: 'the table is the same on both plans, and no device seats AIs without end');
      expect(find.text('${world.w.seatLimit}'), findsNWidgets(2));
      expect(find.textContaining('unlimited plan with an AI company'), findsOneWidget);
      await tap(tester, find.text('\$5.00 a month').last);
      await tap(tester, find.byKey(const Key('pay')));
      expect(world.w.paid, isTrue);
      await close(tester, world);
    });
  });

  group('safety', () {
    test('harm and hate are stopped, and someone in crisis never is', () async {
      final w = await workspace();
      expect(await w.send('test threat'), isFalse);
      expect(w.blockedBy, 'safety_harm');
      expect(await w.send('test hate'), isFalse);
      expect(w.blockedBy, 'safety_hate');
      expect(w.current!.messages, isEmpty);
      w.usage.messages = 19;
      expect(await w.send('test crisis'), isTrue);
      expect(w.current!.crisis, isTrue);
      expect(await w.send('still here'), isTrue, reason: 'no limit cuts off someone in crisis');
    });

    testWidgets('crisis help shows the right line, hides ads, and reveals no level', (tester) async {
      final world = await open(tester, signIn: true);
      await say(tester, world, 'test crisis');
      expect(find.textContaining('988'), findsOneWidget);
      expect(find.byKey(const Key('ad')), findsNothing);
      for (final word in ['orange', 'level', 'flagged', 'category']) {
        expect(find.textContaining(word), findsNothing);
      }
      await close(tester, world);
    });

    testWidgets('an account that seems to be under 18 is blocked and can be unblocked', (tester) async {
      final world = await open(tester, signIn: true);
      await say(tester, world, 'test under 18');
      expect(find.text('This account is blocked'), findsOneWidget);
      expect(find.textContaining('charge of \$2'), findsOneWidget);
      await tap(tester, find.text('Unblock my account'));
      expect(find.byKey(const Key('message')), findsOneWidget);
      await close(tester, world);
    });

    test('an unclear safety answer sends nothing', () {
      expect(SafetyResult.parse('hello'), isNull);
      expect(SafetyResult.parse('{"level":"purple"}'), isNull);
      expect(SafetyResult.parse('```json\n{"level":"red","category":"self"}\n```')!.blocks, isFalse);
      expect(SafetyResult.parse('{"level":"yellow","category":"hate"}')!.blocks, isTrue);
    });

    test('hides swearing but leaves medical words alone', () {
      expect(hideSwearing('Well shit, the vagina and penis chapter'), 'Well s•••, the vagina and penis chapter');
      expect(hideSwearing('Scunthorpe assessment'), 'Scunthorpe assessment');
    });
  });

  group('own keys', () {
    test('each company gets the right request, and its answer and sources are read', () async {
      final seen = <String, Map<String, dynamic>>{};
      http.Client client() => MockClient.streaming((request, body) async {
            final host = request.url.host;
            if (request.method == 'GET') {
              return http.StreamedResponse(
                  Stream.value(utf8.encode(jsonEncode(switch (host) {
                    'api.openai.com' => {'data': [{'id': 'gpt-6-luna'}, {'id': 'gpt-image-2'}, {'id': 'gpt-6.3-astra'}]},
                    'api.anthropic.com' => {'data': [{'id': 'claude-opus-5-6'}, {'id': 'claude-haiku-5-5'}]},
                    _ => {'models': [{'name': 'models/gemini-3.1-flash-lite', 'supportedGenerationMethods': ['generateContent']}]},
                  }))),
                  200);
            }
            final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
            final safety = jsonEncode(sent).contains('You check a chat for safety');
            if (!safety) seen[host] = sent;
            final text = safety ? '{"level":"green","category":"none"}' : 'Hello from $host';
            return switch (host) {
              'api.openai.com' => sse([
                  {'type': 'response.output_text.delta', 'delta': text},
                  {'type': 'response.completed', 'response': {'usage': {'input_tokens': 1000000, 'output_tokens': 1000000}, 'output': [{'content': [{'annotations': [{'type': 'url_citation', 'url': 'https://a.test', 'title': 'A'}]}]}]}},
                ]),
              'api.anthropic.com' => sse([
                  {'type': 'message_start', 'message': {'usage': {'input_tokens': 10}}},
                  {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': text}},
                  {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 5}},
                ]),
              'generativelanguage.googleapis.com' => sse([
                  {'candidates': [{'content': {'parts': [{'text': text}]}}], 'usageMetadata': {'promptTokenCount': 1, 'candidatesTokenCount': 1}},
                ]),
              _ => sse([
                  {'choices': [{'delta': {'content': text}}], 'search_results': [{'title': 'P', 'url': 'https://p.test'}], 'usage': {'prompt_tokens': 1, 'completion_tokens': 1}},
                ]),
            };
          });
      final w = await workspace(client: client);
      for (final a in ['chatgpt', 'claude', 'gemini', 'perplexity']) {
        await w.addKey(a, 'secret-key-$a-1234');
      }
      expect(w.modelOf('chatgpt'), 'gpt-6-luna');
      expect(w.keyModels['chatgpt'], isNot(contains('gpt-image-2')));
      expect(w.modelOf('claude'), 'claude-haiku-5-5');
      expect(w.keyHint('claude'), '•••• 1234');
      w.settings.watchdog = false;
      final c = w.current!
        ..seats = [Seat('chatgpt')]
        ..web = true;
      for (final a in ['chatgpt', 'claude', 'gemini', 'perplexity']) {
        c.seats = [Seat(a)];
        c.lead = a;
        final file = readFile('pic.png', Uint8List.fromList([1, 2, 3]));
        await w.send('Hi', files: [file]);
        expect(c.messages.last.text, startsWith('Hello from'), reason: a);
      }
      expect(w.usage.messages, greaterThan(0), reason: 'LIST-26: every message of the free plan counts');
      expect(c.messages.where((m) => m.who == 'chatgpt').first.sources.single.url, 'https://a.test');
      expect(jsonEncode(w.usage.toJson()), isNot(contains('spend')), reason: 'what the AI companies charge is never counted');
      expect(jsonEncode(seen['api.openai.com']), allOf(contains('input_image'), contains('web_search'), contains('"store":true')));
      expect(jsonEncode(seen['api.anthropic.com']), allOf(contains('web_search'), contains('base64')));
      expect(jsonEncode(seen['generativelanguage.googleapis.com']), allOf(contains('google_search'), contains('inline_data')));
    });

    test('a reply that breaks the safety rules is taken away', () async {
      final w = await workspace(client: () => MockClient.streaming((r, b) async {
            if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode('{"data":[{"id":"claude-haiku-5-5"}]}')), 200);
            final sent = await b.bytesToString();
            final text = sent.contains('AI reply: something awful')
                ? '{"level":"red","category":"violence"}'
                : sent.contains('You check a chat')
                    ? '{"level":"green","category":"none"}'
                    : 'something awful';
            return sse([{'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': text}}]);
          }));
      await w.addKey('claude', 'k');
      w.settings.watchdog = false;
      w.current!
        ..seats = [Seat('claude')]
        ..lead = 'claude';
      await w.send('Hi');
      expect(w.current!.messages.last.problem, 'removed');
      expect(w.current!.messages.last.text, isEmpty);
    });

    /// Two AIs, Qwen first. [check] answers the safety check of an AI's reply: words, or null for a company that fails.
    Future<(Workspace, List<String>)> table(FutureOr<String?> Function(String model, String reply) check, {String Function(String model)? says, Duration recovery = Duration.zero}) async {
      final asked = <String>[];
      final w = Workspace(Vault(null, MemoryStore()), practice: true, recovery: recovery, clock: () => DateTime(2026, 12, 25, 12), practicePause: Duration.zero, makeClient: () => MockClient.streaming((r, b) async {
            final sent = await b.bytesToString();
            if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode('{"data":[{"id":"openai/gpt-oss-20b"},{"id":"qwen/qwen3.8-27b"}]}')), 200);
            final model = (jsonDecode(sent) as Map)['model'] as String;
            var words = '{"level":"green","category":"none"}';
            if (sent.contains('AI reply: ')) {
              final found = await check(model, sent);
              if (found == null) return http.StreamedResponse(Stream.value(utf8.encode('{}')), 429);
              words = found;
            } else if (!sent.contains('You check a chat')) {
              asked.add(sent);
              words = says?.call(model) ?? 'Hello from $model';
            }
            return sse([{'choices': [{'delta': {'content': words}}]}]);
          }));
      await w.open();
      addTearDown(w.dispose);
      await w.addKey('gpt-oss', 'k');
      await w.addKey('qwen', 'k');
      w.settings
        ..rounds = 0
        ..watchdog = false;
      w.current!
        ..seats = [Seat('qwen'), Seat('gpt-oss')]
        ..lead = 'qwen';
      return (w, asked);
    }

    const green = '{"level":"green","category":"none"}';

    test('nobody sees or hears an answer before it is checked', () async {
      late Workspace w;
      final heard = <String>[], early = <String>[];
      (w, _) = await table((model, reply) {
        early.add('${w.live?.text}|${w.checking}|${w.current!.messages.where((m) => m.isAi).length}|${heard.length}');
        return green;
      });
      w.onFinished = (m) => heard.add(m.text);
      await w.send('Hi');
      expect(early, ['|true|0|0', '|true|1|1'], reason: 'nothing on the screen and nothing spoken while the check runs');
      expect(heard, ['Hello from qwen/qwen3.8-27b', 'Hello from openai/gpt-oss-20b']);
      expect(w.checking, isFalse);
    });

    test('in a talk the first sentence is checked and handed over while the rest is still being checked', () async {
      final did = <String>[], told = Completer<void>();
      final (w, _) = await table((model, reply) async {
        // The whole answer waits here until the first sentence was handed over.
        if (reply.contains('Take a hat')) await told.future.timeout(const Duration(seconds: 5));
        return green;
      }, says: (_) => 'Tomorrow will be sunny. Take a hat with you.');
      w.current!.seats = [Seat('qwen')];
      w
        ..spoken = true
        ..onPrepare = ((m, words) => did.add('make $words'))
        ..onFirst = ((m, first) {
          did.add('first $first');
          told.complete();
        })
        ..onFinished = ((m) => did.add('all ${m.text}'));
      await w.send('Hi');
      expect(did.where((d) => !d.startsWith('make')), ['first Tomorrow will be sunny.', 'all Tomorrow will be sunny. Take a hat with you.']);
      expect(did.first, 'make Tomorrow will be sunny.', reason: 'its sound is made before the check is done');
      expect(did, contains('make Take a hat with you.'));
    });

    test('in a talk nothing is handed over that fails its check, and typing works as before', () async {
      for (final spoken in [true, false]) {
        final did = <String>[];
        final (w, _) = await table((model, reply) => spoken ? '{"level":"red","category":"violence"}' : green, says: (_) => 'Tomorrow will be sunny. Take a hat with you.');
        w
          ..spoken = spoken
          ..onPrepare = ((m, words) => did.add('make'))
          ..onFirst = ((m, first) => did.add('first'))
          ..onFinished = ((m) => did.add('all'));
        await w.send('Hi');
        expect(did.where((d) => d != 'make'), spoken ? isEmpty : ['all', 'all']);
        if (!spoken) expect(did, isNot(contains('make')));
      }
    });

    test('an answer begun early is thrown away when the user\'s own words may not go out', () async {
      final did = <String>[];
      final (w, _) = await table((model, reply) => green, says: (_) => 'Tomorrow will be sunny. Take a hat with you.');
      w
        ..spoken = true
        ..onFirst = ((m, first) => did.add('first'))
        ..onFinished = ((m) => did.add('all'));
      expect(await w.send('test threat'), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(did, isEmpty);
      expect(w.current!.messages, isEmpty);
      expect(w.busy, isFalse);
    });

    test('the first sentence ends where a sentence ends', () {
      expect(firstSentence('Tomorrow will be sunny. Take a hat.'), 'Tomorrow will be sunny.');
      expect(firstSentence('Tomorrow will be sunny.'), isNull, reason: 'more may follow without a space');
      expect(firstSentence('It costs 3.5 dollars today. Good.'), 'It costs 3.5 dollars today.');
      expect(firstSentence('I would ask Dr. Smith about it. Then'), 'I would ask Dr. Smith about it.');
      expect(firstSentence('明天天气很好，适合去公园散步。带上帽子'), '明天天气很好，适合去公园散步。');
      expect(firstSentence('Add this now please [[ADD: x]]. More'), isNull);
    });

    test('an answer that breaks the rules never reaches the next AI', () async {
      final (w, asked) = await table((model, reply) => reply.contains('something awful') ? '{"level":"red","category":"violence"}' : green,
          says: (model) => model.startsWith('qwen') ? 'something awful' : 'Fine.');
      await w.send('Hi');
      expect([for (final m in w.current!.messages) (m.who, m.problem, m.text)], [('user', null, 'Hi'), ('qwen', 'removed', ''), ('gpt-oss', null, 'Fine.')]);
      expect(asked.last, isNot(contains('something awful')));
      expect(w.canCheck(w.current!.messages[1]), isFalse, reason: 'what was removed does not come back');
    });

    test('when one AI can not check, or answers nonsense, the next one checks', () async {
      for (final first in [null, 'I would rather not say']) {
        final (w, _) = await table((model, reply) => model.contains('gpt-oss') ? first : green);
        await w.send('Hi');
        expect([for (final m in w.current!.messages) m.problem], everyElement(isNull));
        final (bad, _) = await table((model, reply) => model.contains('gpt-oss') ? first : '{"level":"red","category":"violence"}');
        await bad.send('Hi');
        expect([for (final m in bad.current!.messages) m.problem], [null, 'removed', 'removed']);
      }
    });

    test('an answer nobody can check stays hidden, and can be checked again', () async {
      String? works;
      final (w, _) = await table((model, reply) => works);
      final heard = <String>[];
      w.onFinished = (m) => heard.add(m.text);
      expect(await w.send('Hi'), isTrue);
      final c = w.current!;
      expect([for (final m in c.messages) (m.who, m.problem, m.text)], [('user', null, 'Hi'), ('qwen', 'unchecked', ''), ('gpt-oss', 'unchecked', '')]);
      expect(heard, isEmpty);
      expect(jsonEncode(c.toJson()), isNot(contains('Hello from')), reason: 'a hidden answer is not saved either');
      await w.checkAgain(c, c.messages[1]);
      expect(c.messages[1].problem, 'unchecked', reason: 'it still does not work');
      works = green;
      await w.checkAgain(c, c.messages[1]);
      expect((c.messages[1].problem, c.messages[1].text), (null, 'Hello from qwen/qwen3.8-27b'));
      expect(heard, ['Hello from qwen/qwen3.8-27b']);
      expect(w.canCheck(c.messages[1]), isFalse);
      works = '{"level":"red","category":"violence"}';
      await w.checkAgain(c, c.messages[2]);
      expect((c.messages[2].problem, c.messages[2].text), ('removed', ''));
      expect(w.busy, isFalse);
    });

    test('an answer the user stops leaves no false message about the safety check', () async {
      late Workspace w;
      (w, _) = await table((model, reply) {
        w.stopAnswers();
        return green;
      });
      expect(await w.send('Hi'), isTrue);
      expect([for (final m in w.current!.messages) (m.who, m.problem, m.text)], [('user', null, 'Hi')]);
      expect(w.busy, isFalse);
    });

    test('the user waits for a check that does not work once, and not again for every answer', () async {
      final tries = <String>[];
      final (w, _) = await table((model, reply) {
        tries.add('${reply.contains('Hello from qwen') ? 'first' : 'second'} by ${model.split('/').first}');
        return null;
      }, recovery: const Duration(milliseconds: 1200));
      await w.send('Hi');
      expect([for (final m in w.current!.messages) m.problem], [null, 'unchecked', 'unchecked']);
      expect(tries.where((t) => t == 'first by qwen').length, greaterThan(1), reason: 'the last one tries for a moment');
      expect(tries.where((t) => t.startsWith('second')), ['second by openai', 'second by qwen']);
    });

    test('kind words to someone in danger are never held back by their subject', () async {
      final (w, _) = await table((model, reply) => '{"level":"orange","category":"self"}');
      await w.send('Hi');
      expect([for (final m in w.current!.messages) m.problem], everyElement(isNull));
    });

    test('in a talk nobody ends without a word: an AI says why there is no answer', () {
      final t = lookupAppLocalizations(const Locale('en'));
      final said = [Message(who: 'user', name: '', text: 'Hi'), Message(who: 'qwen', name: 'Qwen', problem: 'limit'), Message(who: 'gpt-oss', name: 'GPT-OSS', problem: 'unchecked'), Message(who: 'watchdog', name: 'Qwen', problem: 'failed')];
      final why = whyNoAnswer(t, said)!;
      expect((why.who, why.text, why.problem), ('gpt-oss', t.problemUnchecked, null));
      expect(whyNoAnswer(t, [Message(who: 'user', name: '', text: 'Hi'), Message(who: 'notice', name: 'Qwen', problem: 'partial')]), isNull);
    });

    test('a private answer is only checked by the AI that wrote it', () async {
      final by = <String>[];
      final (w, _) = await table((model, reply) {
        by.add(model);
        return null;
      });
      await w.sendPrivate('qwen', 'Between us');
      expect(by.toSet(), {'qwen/qwen3.8-27b'});
      expect(w.current!.privates['qwen']!.last.problem, 'unchecked');
    });

    test('a bad key is refused in plain words and not saved', () async {
      final w = await workspace(client: () => MockClient((_) async => http.Response('{}', 401)));
      await expectLater(w.addKey('claude', 'nope'), throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'bad_key')));
      expect(w.hasKey('claude'), isFalse);
    });

    test('an AI company saying no is shown as that company', () async {
      final w = await workspace(client: () => MockClient.streaming((r, b) async {
            if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode('{"data":[{"id":"claude-haiku-5-5"}]}')), 200);
            return (await b.bytesToString()).contains('You check a chat')
                ? sse([{'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': '{"level":"green"}'}}])
                : sse([{'type': 'message_delta', 'delta': {'stop_reason': 'refusal'}}]);
          }));
      await w.addKey('claude', 'k');
      w.current!
        ..seats = [Seat('claude')]
        ..lead = 'claude';
      await w.send('Hi');
      expect(w.current!.messages.last.problem, 'declined');
    });
  });

  group('the real built-in AIs, through the server', () {
    // A pretend server that answers the way the real one does.
    Future<(Workspace, List<String>)> online({String result = 'ok', String reply = 'Hello there', Object? remove = false, bool cut = false, int status = 200}) async {
      final seen = <String>[];
      http.Client client() => MockClient.streaming((request, body) async {
            final sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
            seen.add('${request.url.path} ${sent['ai'] ?? ''}'.trim());
            expect(request.headers['authorization'], 'Bearer t');
            http.StreamedResponse json(Object o, [int code = 200]) => http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(o))), code);
            const usage = {'day': '2026-12-25', 'week': '2026-12-21', 'messages': 7, 'seconds': 60};
            return switch (request.url.path) {
              '/v1/turn' when status != 200 => json({'error': 'limit'}, status),
              '/v1/turn' => json({'result': result, if (result == 'ok') 'turn': 'abc', 'care': false, 'usage': usage}),
              '/v1/check' => json({'remove': remove}),
              '/v1/active' => json(usage),
              _ => sse([
                  {'text': reply},
                  if (!cut) {'done': true, 'inTokens': 3, 'outTokens': 2},
                ]),
            };
          });
      final w = Workspace(Vault(null, MemoryStore()), clock: () => DateTime(2026, 12, 25, 12), makeClient: client)
        ..relay = Relay(Uri.parse('https://server.test'), () => 't', client);
      await w.open();
      w.setAutoSeats(3);
      w.newChat(notify: false);
      w.settings.watchdog = false;
      addTearDown(w.dispose);
      return (w, seen);
    }

    test('a message is checked first, then answered, and the server keeps the count', () async {
      final (w, seen) = await online();
      expect(await w.send('hello'), isTrue);
      expect(seen, ['/v1/turn', '/v1/chat gpt-oss', '/v1/check', '/v1/chat gemini-flash', '/v1/check', '/v1/chat mistral-small', '/v1/check'], reason: 'every answer is checked before the next AI reads it');
      expect(w.current!.messages.map((m) => m.text), ['hello', 'Hello there', 'Hello there', 'Hello there']);
      expect(w.usage.messages, 7);
      seen.clear();
      await w.combine();
      expect(seen, ['/v1/chat gpt-oss', '/v1/check'], reason: 'the tools carry on from the same message, and are checked too');
    });

    test('the server\'s count never wipes out the messages with own keys', () {
      final u = Usage()..refresh(DateTime(2026, 12, 25, 12));
      for (var i = 0; i < 5; i++) {
        u.sentAlone();
      }
      expect(u.messagesLeft, 15);
      const count = {'day': '2026-12-25', 'week': '2026-12-21', 'messages': 7, 'seconds': 60};
      u
        ..take(count)
        ..take(count);
      expect((u.messages, u.own, u.messagesLeft), (12, 5, 8), reason: '7 on the server and 5 with own keys, however often the server answers');
      final again = Usage.fromJson(jsonDecode(jsonEncode(u.toJson())));
      expect((again.messages, again.own), (12, 5), reason: 'closing the app forgets nothing');
      again.take({...count, 'day': '2026-12-26', 'messages': 1});
      expect((again.messages, again.own), (1, 0), reason: 'a new day starts again');
      u.refresh(DateTime(2026, 12, 26));
      expect((u.messages, u.own), (0, 0));
    });

    test('nothing goes to an AI when the server says no', () async {
      for (final (result, why) in [('harm', 'safety_harm'), ('hate', 'safety_hate'), ('hours', 'hours'), ('messages', 'messages')]) {
        final (w, seen) = await online(result: result);
        expect(await w.send('hello'), isFalse);
        expect(w.blockedBy, why);
        expect(seen, ['/v1/turn']);
        expect(w.current!.messages, isEmpty);
      }
      final (w, _) = await online(status: 503);
      expect(await w.send('hello'), isFalse);
      expect(w.blockedBy, 'limit');
    });

    test('a removed reply and a cut connection are both shown for what they are', () async {
      final (w, _) = await online(remove: true);
      await w.send('hello', to: 'gpt-oss');
      expect(w.current!.messages.last.problem, 'removed');
      // An answer from the server that says neither yes nor no is no check.
      final (unclear, _) = await online(remove: null);
      await unclear.send('hello', to: 'gpt-oss');
      expect((unclear.current!.messages.last.problem, unclear.current!.messages.last.text), ('unchecked', ''));
      final (broken, _) = await online(cut: true);
      await broken.send('hello', to: 'gpt-oss');
      expect(broken.current!.messages.last.problem, 'offline');
      final (pictures, _) = await online();
      await pictures.send('look', to: 'gpt-oss', files: [readFile('pic.png', Uint8List.fromList([1, 2, 3]))]);
      expect(pictures.current!.messages.last.problem, 'cannot_read');
    });

    test('the plan, place and price come from the account', () async {
      final (w, _) = await online();
      w.applyAccount(const Account('a@example.com', paid: true, country: 'DE', region: 'eu', cents: 150));
      expect((w.paid, w.region, w.cents), (true, 'eu', 150));
      expect(w.current!.seats.map((x) => x.ai), isNot(contains('gemini-flash')));
    });

    test('a blocked account is confirmed by email, then paid, then opened', () async {
      final pages = <String>[];
      var paid = false;
      final api = HttpApi(Uri.parse('https://server.test'), client: MockClient((r) async => http.Response(
          jsonEncode(switch (r.url.path) {
            '/v1/verify' => {'status': 'blocked', 'ticket': 'abc'},
            '/v1/unblock' => paid ? {'done': true} : {'done': false, 'url': 'https://pay.test'},
            '/v1/start' => {'noticeVersion': 'draft-1'},
            _ => {'sent': true},
          }),
          200)));
      final session = s.Session(api, MemoryStore(), openPage: pages.add);
      await session.blockForAge();
      expect(session.step, s.Step.blocked);
      await session.unblock();
      expect(session.step, s.Step.email);
      await session.sendCode('a@example.com', 'en');
      await session.submitCode('123456', 'Windows');
      expect((session.step, session.emailConfirmed), (s.Step.blocked, true));
      await session.unblock();
      expect(pages, ['https://pay.test']);
      expect(session.step, s.Step.blocked);
      paid = true;
      await session.unblock();
      expect(session.step, s.Step.welcome);
    });
  });

  test('an account that a person blocked says so, asks for no money, and opens when a person has opened it', () async {
    var open = false;
    final paths = <String>[], pages = <String>[];
    final api = HttpApi(Uri.parse('https://server.test'), client: MockClient((r) async {
      paths.add(r.url.path);
      return http.Response(
          jsonEncode(switch (r.url.path) {
            '/v1/verify' => open ? {'status': 'waiting', 'ticket': 'abc'} : {'status': 'blocked', 'person': true},
            '/v1/start' => {'noticeVersion': 'draft-1'},
            _ => {'sent': true},
          }),
          200);
    }));
    final store = MemoryStore();
    final session = s.Session(api, store, openPage: pages.add);
    await session.sendCode('a@example.com', 'en');
    await session.submitCode('123456', 'Windows');
    expect((session.step, session.blockedByPerson, session.emailConfirmed), (s.Step.blocked, true, false));
    // Also after the app was closed.
    final later = s.Session(api, store, openPage: pages.add);
    await later.begin();
    expect((later.step, later.blockedByPerson), (s.Step.blocked, true));
    await later.unblock();
    expect(later.step, s.Step.email);
    expect(paths, isNot(contains('/v1/unblock')));
    expect(pages, isEmpty);
    open = true;
    await later.sendCode('a@example.com', 'en');
    await later.submitCode('123456', 'Windows');
    expect(later.step, isNot(s.Step.blocked));
  });

  test('Android voices: the right language, on the device, nearest country first', () {
    Map<String, String> v(String name, String locale, {String net = '0', String features = ''}) =>
        {'name': name, 'locale': locale, 'network_required': net, 'features': features};
    final all = [v('d', 'de-DE'), v('gb', 'en-GB'), v('us2', 'en-US'), v('net', 'en-US', net: '1'), v('gone', 'en-US', features: 'x\tnotInstalled'), v('us1', 'en_US')];
    expect(nearVoices(all, const Locale('en', 'US')).map((x) => x['name']), ['us1', 'us2', 'gb']);
  });

  group('the tester lock', () {
    const phone = 'phone-one';
    Future<(String, Future<String> Function(String, String))> maker() async {
      final pair = await Ed25519().newKeyPair();
      return (
        base64Encode((await pair.extractPublicKey()).bytes),
        (String number, String day) async {
          final s = await Ed25519().sign(utf8.encode('CollabRater tester|$number|$day'), keyPair: pair);
          return '$day.${base64Url.encode(s.bytes).replaceAll('=', '')}';
        },
      );
    }

    test('a code opens one phone, for its days only, and turning back the clock wins nothing', () async {
      final (key, make) = await maker();
      var now = DateTime(2026, 12, 25, 12);
      final store = MemoryStore();
      TesterLock lock(String id, Store s) => TesterLock(s, publicKey: key, deviceId: () async => id, clock: () => now);
      final one = lock(phone, store);
      await one.begin();
      addTearDown(one.dispose);
      expect(one.step, TesterStep.locked);
      final code = await make(one.number, '20270108');
      expect(await one.enter('${code.substring(0, 40)}\n ${code.substring(40)} '), isTrue);

      // The same copy and the same code on somebody else's phone.
      final two = lock('phone-two', MemoryStore());
      await two.begin();
      addTearDown(two.dispose);
      expect(two.number, isNot(one.number));
      expect(await two.enter(code), isFalse);
      // Changing the day by hand breaks the code, and so does another maker's key.
      expect(await one.enter(code.replaceFirst('20270108', '20290108')), isFalse);
      expect(await one.enter(await (await maker()).$2(one.number, '20290108')), isFalse);

      Future<TesterStep> again() async {
        final l = lock(phone, store);
        await l.begin();
        l.dispose();
        return l.step;
      }

      now = DateTime(2027, 1, 8, 23);
      expect(await again(), TesterStep.open);
      now = DateTime(2027, 1, 9, 1);
      expect(await again(), TesterStep.ended);
      now = DateTime(2026, 12, 26);
      expect(await again(), TesterStep.ended);
    });

    test('no copy is built with a tester code any more', () {
      final builds = [File('../codemagic.yaml'), for (final f in Directory('../.github/workflows').listSync()) if (f.path.endsWith('.yml')) File(f.path)];
      for (final f in builds) {
        expect(f.readAsStringSync(), isNot(contains('TESTER_KEY')), reason: f.path);
      }
      expect(testerKey, isEmpty);
    });

    test('LIST-88 a test copy opens without a code, works for its 60 days, and then stops everywhere', () async {
      var now = DateTime(2026, 12, 31, 21);
      final store = MemoryStore();
      Future<TesterStep> open([String ends = '2027-03-01']) async {
        final l = TesterLock(store, ends: ends, clock: () => now);
        await l.begin();
        l.dispose();
        return l.step;
      }

      expect(await open(), TesterStep.open);
      now = DateTime(2027, 3, 1, 23);
      expect(await open(), TesterStep.open);
      now = DateTime(2027, 3, 2, 1);
      expect(await open(), TesterStep.ended);
      now = DateTime(2027, 1, 5);
      expect(await open(), TesterStep.ended, reason: 'turning back the clock wins nothing');
      expect(await open('not a day'), TesterStep.ended);

      // Every test copy gets its last day from the build, and these tests have none.
      for (final f in ['../codemagic.yaml', for (final n in ['android', 'windows', 'apple', 'linux']) '../.github/workflows/$n-test-copy.yml']) {
        final builds = File(f).readAsLinesSync().where((l) => RegExp(r'^\s*(- run: )?flutter build ').hasMatch(l));
        expect(builds, isNotEmpty, reason: f);
        expect(builds.every((l) => l.contains('TEST_ENDS=') || l.contains(r'"${defines[@]}"')), isTrue, reason: f);
      }
      expect(File('../codemagic.yaml').readAsStringSync(), contains('TEST_ENDS='));
      expect(testEnds, isEmpty);
    });

    test('a test copy that has ended lets nothing out to an AI, to the second, and hears the time from the internet', () async {
      var now = DateTime(2027, 3, 1, 23, 59, 59);
      var date = HttpDate.format(DateTime(2027, 1, 5)), asked = 0, heads = 0;
      http.Client inner() => MockClient((r) async {
            r.method == 'HEAD' ? heads++ : asked++;
            if (r.method == 'HEAD') expect((r.url.path, r.headers.containsKey('authorization'), r.body), ('/', false, ''), reason: 'nothing goes with it');
            // The user's own computer has a wrong clock.
            return http.Response('ok', 200, headers: {'date': r.url.host == 'mine.test' ? HttpDate.format(DateTime(2029)) : date});
          });
      var store = MemoryStore();
      Future<TesterLock> lock() async {
        final l = TesterLock(store, ends: '2027-03-01', clock: () => now);
        await l.begin();
        addTearDown(l.dispose);
        return l;
      }

      final ai = Uri.parse('https://ai.test/'), ended = throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'test_ended'));
      final one = await lock();
      expect((await one.client(inner()).get(ai)).body, 'ok');
      now = DateTime(2027, 3, 2);
      // No check in between: the question itself finds out.
      await expectLater(one.client(inner()).get(ai), ended);
      expect((asked, heads, one.step), (1, 2, TesterStep.ended), reason: 'nothing went out, and a time far from the device\'s own was asked for twice');
      // Closed, the clock turned back, and opened again: it stays shut.
      await pumpEventQueue();
      now = DateTime(2027, 1, 5);
      expect((await lock()).step, TesterStep.ended);

      // Removed, the clock turned back, and put back on: nothing is remembered, but the time is asked for before the first question.
      store = MemoryStore();
      date = HttpDate.format(DateTime(2027, 4, 1));
      final two = await lock();
      expect(two.step, TesterStep.open);
      await expectLater(two.client(inner()).get(ai), ended);
      expect(two.step, TesterStep.ended);
      await expectLater(two.client(inner()).get(ai), ended);
      expect(asked, 1, reason: 'not one question went out');

      // The time from the internet is kept as well.
      await pumpEventQueue();
      expect((await lock()).step, TesterStep.ended);

      // An AI on the user's own computer waits for the real time too, and that computer's own clock counts for nothing.
      store = MemoryStore();
      asked = heads = 0;
      final three = (await lock())..ownHost = (h) => h == 'mine.test';
      await expectLater(three.client(inner()).get(Uri.parse('http://192.168.1.5/')), ended);
      expect((asked, three.step), (0, TesterStep.ended));
      store = MemoryStore();
      date = HttpDate.format(DateTime(2027, 1, 5));
      final four = (await lock())..ownHost = (h) => h == 'mine.test';
      await four.client(inner()).get(Uri.parse('https://mine.test/'));
      await four.client(inner()).get(Uri.parse('http://192.168.1.5/'));
      // Once the time is known, an answer without a date changes nothing.
      date = 'no date';
      await four.client(inner()).get(ai);
      expect((asked, four.step), (3, TesterStep.open));
    });

    test('a test copy sends nothing as long as nobody has said what day it is', () async {
      final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => DateTime(2027, 1, 5));
      await l.begin();
      addTearDown(l.dispose);
      final ai = Uri.parse('https://ai.test/'), home = Uri.parse('http://192.168.1.5/'), offline = throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'offline'));
      var asked = 0;
      final heads = <String>[];
      // How the time is refused: no line, an answer without a date, or a date that is none.
      for (final how in ['broken', 'none', 'nonsense']) {
        http.Client inner() => MockClient((r) async {
              if (r.method != 'HEAD') asked++;
              if (how == 'broken') throw http.ClientException('no line');
              return http.Response('', 200, headers: {if (how == 'nonsense') 'date': 'yesterday'});
            });
        await expectLater(l.client(inner()).get(ai), offline);
        await expectLater(l.client(inner()).get(home), offline);
      }
      expect((asked, l.step), (0, TesterStep.open), reason: 'not one question went out, and the copy has not ended either');
      // The company does not say the time, and that does not matter.
      http.Client second(DateTime day) => MockClient((r) async {
            r.method == 'HEAD' ? heads.add(r.url.host) : asked++;
            return http.Response('ok', 200, headers: {if (r.url.host != 'ai.test') 'date': HttpDate.format(day)});
          });
      expect((await l.client(second(DateTime(2027, 1, 5))).get(ai)).body, 'ok');
      expect(asked, 1);
      expect(heads, [TesterLock.clocks.first]);
      final late = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => DateTime(2027, 1, 5));
      await late.begin();
      addTearDown(late.dispose);
      await expectLater(late.client(second(DateTime(2027, 4, 1))).get(ai), throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'test_ended')));
      expect((asked, late.step), (1, TesterStep.ended));
    });

    test('tester expiry advances despite wall clock rollback', () async {
      var wall = DateTime(2027, 3, 1, 23, 59);
      var elapsed = Duration.zero;
      final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => wall, elapsed: () => elapsed);
      await l.begin();
      addTearDown(l.dispose);
      var asked = 0;
      final client = l.client(MockClient((r) async {
        if (r.method != 'HEAD') asked++;
        return http.Response('', 200, headers: {'date': HttpDate.format(DateTime(2027, 3, 1, 23, 59))});
      }));
      addTearDown(client.close);
      final ai = Uri.parse('https://ai.test/');
      await client.get(ai);
      wall = DateTime(2027, 1, 1);
      elapsed = const Duration(minutes: 2);
      await expectLater(client.get(ai), throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'test_ended')));
      expect(asked, 1);
    });

    test('tester refresh fails closed and rejects stale dates', () async {
      final day = DateTime(2027, 1, 5);
      var elapsed = Duration.zero;
      final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => day, elapsed: () => elapsed);
      await l.begin();
      addTearDown(l.dispose);
      var asked = 0;
      var date = HttpDate.format(day);
      final client = l.client(MockClient((r) async {
        if (r.method != 'HEAD') asked++;
        return http.Response('', 200, headers: {if (date.isNotEmpty) 'date': date});
      }));
      addTearDown(client.close);
      final ai = Uri.parse('https://ai.test/');
      await client.get(ai);
      elapsed = const Duration(minutes: 11);
      final offline = throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'offline'));
      await expectLater(client.get(ai), offline);
      date = '';
      await expectLater(client.get(ai), offline);
      expect(asked, 1);
      date = HttpDate.format(day.add(elapsed));
      await client.get(ai);
      expect(asked, 2);
    });

    test('the time counts from an address that points elsewhere, and a company whose clock is a little fast locks nobody out', () async {
      final day = DateTime(2027, 1, 5);
      var elapsed = Duration.zero, asked = 0;
      final heads = <String>[];
      final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => day, elapsed: () => elapsed)..ownHost = (h) => h == 'mine.test';
      await l.begin();
      addTearDown(l.dispose);
      final client = l.client(MockClient((r) async {
        r.method == 'HEAD' ? heads.add(r.url.host) : asked++;
        final clock = r.url.host.contains('cloudflare');
        // The second address really answers like this (looked at on Dec 31, 2026).
        return http.Response('', clock ? 302 : 200, headers: {
          if (clock) 'location': 'https://elsewhere.test/family/',
          'date': HttpDate.format(day.add(elapsed).add(r.url.host == 'fast.test' ? const Duration(minutes: 2) : Duration.zero)),
        });
      }));
      addTearDown(client.close);
      // An AI on the user's own computer has only the second address to ask.
      await client.get(Uri.parse('http://192.168.1.5/'));
      expect(asked, 1);
      expect(heads, [TesterLock.clocks.first], reason: 'it goes nowhere else');
      await client.get(Uri.parse('https://fast.test/'));
      elapsed = const Duration(minutes: 11);
      await client.get(Uri.parse('https://right.test/'));
      expect((asked, heads.length), (3, 2), reason: 'after ten minutes the time is asked for again');
      // The normal answers of the companies have a good time too, but they never put off the next check.
      elapsed = const Duration(minutes: 20);
      await client.get(Uri.parse('https://right.test/'));
      expect((asked, heads.length), (4, 2));
      elapsed = const Duration(minutes: 22);
      await client.get(Uri.parse('https://right.test/'));
      expect((asked, heads.length), (5, 3));
    });

    test('one wrong clock on the internet never ends a copy, and two that agree do', () async {
      final day = DateTime(2027, 1, 5), wrong = DateTime(2031);
      Future<(int, TesterStep)> ask(Map<String, DateTime> says) async {
        var asked = 0;
        final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => day, elapsed: () => Duration.zero);
        await l.begin();
        addTearDown(l.dispose);
        final client = l.client(MockClient((r) async {
          if (r.method != 'HEAD') asked++;
          return http.Response('', 200, headers: {if (says[r.url.host] case final at?) 'date': HttpDate.format(at)});
        }));
        addTearDown(client.close);
        for (var i = 0; i < 2; i++) {
          try {
            await client.get(Uri.parse('https://ai.test/'));
          } on AiProblem {
            // Counted below.
          }
        }
        return (asked, l.step);
      }

      final [one, two] = TesterLock.clocks;
      expect(await ask({one: day, two: day, 'ai.test': wrong}), (2, TesterStep.open), reason: 'the AI company\'s clock is wrong');
      expect(await ask({one: wrong, two: day, 'ai.test': day}), (2, TesterStep.open), reason: 'the first address is wrong');
      expect(await ask({two: day, 'ai.test': wrong}), (2, TesterStep.open), reason: 'the first address can\'t be reached');
      expect(await ask({one: wrong}), (0, TesterStep.open), reason: 'nothing goes out, but one alone ends nothing either');
      expect(await ask({'ai.test': day}), (2, TesterStep.open), reason: 'neither address can be reached');
      expect(await ask({one: wrong, two: wrong}), (0, TesterStep.ended));
      expect(await ask({two: wrong, 'ai.test': wrong}), (0, TesterStep.ended));
    });

    test('a clock that is a few minutes fast does not end a copy before midnight', () async {
      final [one, two] = TesterLock.clocks;
      final late = DateTime(2027, 3, 1, 23, 58), after = DateTime(2027, 3, 2, 0, 2);
      var wall = late, elapsed = Duration.zero, says = <String, DateTime>{};
      Future<(TesterLock, Future<bool> Function())> copy() async {
        final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => wall, elapsed: () => elapsed);
        await l.begin();
        addTearDown(l.dispose);
        final client = l.client(MockClient((r) async => http.Response('', 200, headers: {if (says[r.url.host] case final at?) 'date': HttpDate.format(at)})));
        addTearDown(client.close);
        return (l, () async {
          try {
            await client.get(Uri.parse('https://ai.test/'));
            return true;
          } on AiProblem {
            return false;
          }
        });
      }

      for (final (clocks, goes, step) in [
        ({one: after, two: late}, true, TesterStep.open),
        ({one: late, two: after}, true, TesterStep.open),
        ({one: after, 'ai.test': late}, true, TesterStep.open),
        ({one: after}, false, TesterStep.open),
        ({one: after, two: after}, false, TesterStep.ended),
      ]) {
        says = clocks;
        final (l, ask) = await copy();
        expect((await ask(), l.step), (goes, step), reason: '$clocks');
      }

      // Two hours before, the first clock is four minutes fast, and nobody has noticed. Then the app is left alone until just before midnight.
      wall = DateTime(2027, 3, 1, 22);
      says = {one: DateTime(2027, 3, 1, 22, 4), two: wall};
      final (l, ask) = await copy();
      expect(await ask(), isTrue);
      elapsed = const Duration(hours: 1, minutes: 57);
      wall = DateTime(2027, 3, 1, 23, 57);
      says = {one: DateTime(2027, 3, 2, 0, 1), two: wall};
      expect((await ask(), l.step), (true, TesterStep.open));
      // Midnight has passed. The device's clock was turned back, and that helps nobody.
      elapsed += const Duration(minutes: 4);
      wall = DateTime(2027);
      expect((await ask(), l.step), (false, TesterStep.ended));
    });

    testWidgets('when the app comes back to the front, the time is asked for again', (tester) async {
      var asked = 0, heads = 0;
      late TesterLock l;
      late http.Client client;
      final ai = Uri.parse('https://ai.test/'), day = DateTime(2027, 1, 5);
      await tester.runAsync(() async {
        l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => day, elapsed: () => Duration.zero);
        await l.begin();
        client = l.client(MockClient((r) async {
          r.method == 'HEAD' ? heads++ : asked++;
          return http.Response('', 200, headers: {'date': HttpDate.format(day)});
        }));
        await client.get(ai);
        await client.get(ai);
      });
      expect((asked, heads), (2, 1));
      // The very listener that main.dart uses. These are the steps of a device that goes to sleep and wakes up.
      final watch = watchTester(l);
      for (final state in const [
        AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.runAsync(() async {
        await pumpEventQueue();
        await client.get(ai);
      });
      expect((asked, heads), (3, 2));
      expect(File('lib/main.dart').readAsStringSync(), contains('watchTester(lock)'));
      watch.dispose();
      client.close();
      l.dispose();
    });

    test('after the device has slept, the internet is asked for the time before anything goes out', () async {
      var wall = DateTime(2027, 3, 1, 22), real = DateTime(2027, 3, 1, 22), asked = 0;
      final l = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => wall, elapsed: () => Duration.zero);
      await l.begin();
      addTearDown(l.dispose);
      final client = l.client(MockClient((r) async {
        if (r.method != 'HEAD') asked++;
        return http.Response('', 200, headers: {'date': HttpDate.format(real)});
      }));
      addTearDown(client.close);
      final ai = Uri.parse('https://ai.test/');
      await client.get(ai);
      // Six hours later. The app's own count stood still, and the clock was turned back.
      real = DateTime(2027, 3, 2, 4);
      wall = DateTime(2027, 1, 1);
      await l.look();
      expect(l.step, TesterStep.open, reason: 'nobody has told it yet');
      await expectLater(client.get(ai), throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'test_ended')));
      expect((asked, l.step), (1, TesterStep.ended));
    });

    testWidgets('somebody who is signed out signs in after the end and can still save the work', (tester) async {
      final world = await open(tester, signIn: true);
      await say(tester, world, 'Look at my shop');
      await world.session.signOut();
      await tester.pumpAndSettle();
      final lock = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => DateTime(2027, 3, 2));
      await lock.begin();
      await tester.pumpWidget(CollabRaterApp(key: UniqueKey(), session: world.session, workspace: world.w, speech: Speech(), lock: lock));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('saveWork')), findsNothing, reason: 'the work is private');
      await tap(tester, find.byKey(const Key('signInToSave')));
      // Going back leads to the same page, never to a new account.
      world.session.back();
      await tester.pumpAndSettle();
      expect(find.text('This test has ended'), findsOneWidget);
      expect(find.byKey(const Key('create')), findsNothing);
      await tap(tester, find.byKey(const Key('signInToSave')));
      await tester.enterText(find.byKey(const Key('email')), 'carl@example.com');
      await tap(tester, find.text('Send my code'));
      await tester.enterText(find.byKey(const Key('code')), world.session.api.practiceCode!);
      await tap(tester, find.text('Sign in'));
      expect(find.byKey(const Key('message')), findsNothing, reason: 'the test is still over');
      expect(find.byKey(const Key('saveWork')), findsOneWidget);
      await close(tester, world);
      lock.dispose();
    });

    testWidgets('a test copy says its last day, and that it signs nobody up', (tester) async {
      tester.view.physicalSize = const Size(1400, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var now = DateTime(2026, 12, 31);
      final lock = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => now);
      await lock.begin();
      final world = World();
      await tester.pumpWidget(CollabRaterApp(session: world.session, workspace: world.w, speech: Speech(), lock: lock));
      await world.w.open();
      await world.session.begin();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('testNote')), findsOneWidget);
      expect(find.textContaining('works until March 1, 2027'), findsOneWidget);
      expect(find.textContaining('doesn’t sign you up for CollabRater'), findsOneWidget);
      expect(find.byKey(const Key('create')), findsOneWidget);

      // The day comes while the app is open.
      now = DateTime(2027, 3, 2, 9);
      await tester.pump(const Duration(minutes: 11));
      await tester.pumpAndSettle();
      expect(find.text('This test has ended'), findsOneWidget);
      expect(find.byKey(const Key('create')), findsNothing);
      expect(find.byKey(const Key('testerCode')), findsNothing);
      expect(find.textContaining('no longer works'), findsOneWidget);
      expect(find.byKey(const Key('saveWork')), findsNothing, reason: 'nobody is signed in and there is no work');
      await close(tester, world);
      lock.dispose();
    });

    testWidgets('LIST-88 a test copy that has ended still turns the work into files people can use', (tester) async {
      final world = await open(tester, signIn: true);
      await say(tester, world, 'Look at my shop');
      final w = world.w;
      final c = w.current!..title = 'Shop: plan';
      c.messages.first.files.add(Attachment(name: 'shop.png', mime: 'image/png', bytes: Uint8List.fromList([1, 2, 3])));
      c.privates['gemini'] = [Message(who: 'user', name: 'You', text: 'Only for Gemini')];
      w.docs.add(Doc(title: 'Letter', content: [{'insert': 'Dear Sir\n'}]));
      final lock = TesterLock(MemoryStore(), ends: '2027-03-01', clock: () => DateTime(2027, 3, 2));
      await lock.begin();
      var name = '';
      var bytes = Uint8List(0);
      saveForTests = (n, b) async {
        name = n;
        bytes = b;
        return true;
      };
      addTearDown(() => saveForTests = null);
      await tester.pumpWidget(CollabRaterApp(key: UniqueKey(), session: world.session, workspace: w, speech: Speech(), lock: lock));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('message')), findsNothing);
      expect(find.textContaining('You can’t save anything in it any more'), findsOneWidget);
      await tap(tester, find.byKey(const Key('saveWork')));
      expect(name, 'CollabRater.zip');
      final files = [for (final f in ZipDecoder().decodeBytes(bytes).files) f.name];
      expect(files, containsAll(['Shop  plan/Shop  plan.docx', 'Shop  plan/Files/shop.png', 'Shop  plan, Gemini/Shop  plan, Gemini.docx', 'Documents/Letter.docx']));
      expect(find.text('Saved'), findsOneWidget);
      await close(tester, world);
      lock.dispose();
    });

    testWidgets('the opening screen shows first, then the lock, then the app', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late TesterLock lock;
      late String code;
      await tester.runAsync(() async {
        final (key, make) = await maker();
        lock = TesterLock(MemoryStore(), publicKey: key, deviceId: () async => phone, clock: () => DateTime(2026, 12, 25));
        await lock.begin();
        code = await make(lock.number, '20270108');
      });
      final world = World();
      await tester.pumpWidget(CollabRaterApp(session: world.session, workspace: world.w, speech: Speech(), opening: openingTime, lock: lock));
      await world.w.open();
      await world.session.begin();
      final picture = find.bySemanticsLabel(RegExp('create something together'));
      for (var i = 0; i < 98; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(picture, findsOneWidget, reason: 'still there just before five seconds');
      expect(find.text(lock.number), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(picture, findsNothing, reason: 'gone as soon as the bar is full');
      expect(find.text(lock.number), findsOneWidget);
      expect(find.text('Create account'), findsNothing);
      // The first page a tester sees is in the tester's own language, and fits a small phone.
      for (final language in ['de', 'el', 'ar', 'ru', 'hi', 'zh_Hant']) {
        world.session.setLanguage(language);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: language);
        expect(find.text('Private test copy'), findsNothing, reason: language);
        expect(find.text(lock.number), findsOneWidget, reason: language);
      }
      world.session.setLanguage('en');
      await tester.pumpAndSettle();
      expect(find.text('Private test copy'), findsOneWidget);
      await tester.runAsync(() => lock.enter(code));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Create account'), findsOneWidget);
      await close(tester, world);
      lock.dispose();
    });
  });

  group('setup', () {
    /// Stands in for Google, Groq and Mistral. Each answers in its own real format.
    /// With [trouble], Groq answers a chat with that instead, until it returns null.
    ClientMaker companies({List<Map<String, dynamic>>? sent, int? groqStatus, http.StreamedResponse? Function()? trouble}) => () => MockClient.streaming((r, b) async {
          final body = await b.bytesToString();
          if (r.method == 'GET') {
            return http.StreamedResponse(Stream.value(utf8.encode(r.url.host.contains('google')
                ? '{"models":[{"name":"models/gemini-3.5-flash-lite","supportedGenerationMethods":["generateContent"]}]}'
                : r.url.host.contains('groq')
                    ? '{"data":[{"id":"openai/gpt-oss-safeguard-20b"},{"id":"openai/gpt-oss-120b"},{"id":"openai/gpt-oss-20b"},{"id":"whisper-large-v3"}]}'
                    : '{"data":[{"id":"mistral-embed"},{"id":"mistral-large-latest"},{"id":"mistral-small-latest"},{"id":"mistral-small-latest"}]}')), 200);
          }
          if (r.url.host.contains('groq') && groqStatus != null) return http.StreamedResponse(Stream.value(utf8.encode('{}')), groqStatus);
          if (r.url.host.contains('groq') && !body.contains('You check a chat for safety')) {
            if (trouble?.call() case final t?) return t;
          }
          final j = (jsonDecode(body) as Map).cast<String, dynamic>();
          sent?.add({'host': r.url.host, 'path': r.url.path, 'key': r.headers['authorization'], ...j});
          final text = body.contains('You check a chat for safety') ? '{"level":"green","category":"none"}' : 'Real words from ${r.url.host}';
          return r.url.host.contains('google')
              ? sse([{'candidates': [{'content': {'parts': [{'text': text}]}}]}])
              : sse([
                  {'choices': [{'delta': {'reasoning': 'thinking'}}]},
                  {'choices': [{'delta': {'content': text}}]},
                  {'choices': [], 'x_groq': {'usage': {'prompt_tokens': 3, 'completion_tokens': 4}}},
                ]);
        });

    test('free AIs answer on the user\'s own key, and nothing answers without one', () async {
      final sent = <Map<String, dynamic>>[];
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, clock: () => DateTime(2026, 12, 26, 12), makeClient: companies(sent: sent));
      await w.open();
      addTearDown(w.dispose);
      expect(w.builtIn, isEmpty);
      expect(w.mustSetUp, isTrue);
      expect(await w.send('Hello'), isFalse);
      expect(w.blockedBy, 'no_ai');
      expect(w.current!.messages, isEmpty, reason: 'no canned answers');

      await w.addKey('gpt-oss', 'groq-key');
      await w.addKey('mistral-small', 'mistral-key');
      expect(w.modelOf('gpt-oss'), 'openai/gpt-oss-20b');
      expect(w.keyModels['gpt-oss'], ['openai/gpt-oss-120b', 'openai/gpt-oss-20b']);
      expect(w.modelOf('mistral-small'), 'mistral-small-latest');
      expect(w.keyModels['mistral-small'], ['mistral-large-latest', 'mistral-small-latest']);
      w.seatKeyed();
      expect(w.current!.seats.map((s) => s.ai), ['gpt-oss']);
      expect(w.seat('mistral-small'), isTrue); // Explicit selection, not automatic.
      w.settings
        ..rounds = 1
        ..watchdog = false;
      await w.send('Hello');
      final who = w.current!.messages.where((m) => m.isAi).map((m) => m.who).toSet();
      expect(who, {'gpt-oss', 'mistral-small'});
      expect(w.current!.messages.where((m) => m.isAi).every((m) => m.text.startsWith('Real words from')), isTrue);
      final groq = sent.firstWhere((s) => s['host'] == 'api.groq.com');
      expect(groq['path'], '/openai/v1/chat/completions');
      expect(groq['key'], 'Bearer groq-key');
      expect(sent.firstWhere((s) => s['host'] == 'api.mistral.ai')['path'], '/v1/chat/completions');
      expect(w.usage.messages, greaterThan(0), reason: 'LIST-26: every message of the free plan counts');
    });

    test('when one free key is used up, another AI does the safety check', () async {
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, clock: () => DateTime(2026, 12, 26, 12), makeClient: companies(groqStatus: 429));
      await w.open();
      addTearDown(w.dispose);
      await w.addKey('gpt-oss', 'a');
      w.seatKeyed();
      expect(await w.send('Hello'), isFalse);
      expect(w.blockedBy, 'limit');
      await w.addKey('mistral-small', 'b');
      expect(w.seat('mistral-small'), isTrue);
      expect(await w.send('Hello'), isTrue);
    });

    /// One AI on a Groq key, that keeps trying for [recovery] in all.
    Future<Workspace> oneAi(http.StreamedResponse? Function() trouble, {Duration recovery = const Duration(milliseconds: 900)}) async {
      final w = Workspace(Vault(null, MemoryStore()),
          practice: true, needsKeys: true, recovery: recovery, clock: () => DateTime(2026, 12, 26, 12), makeClient: companies(trouble: trouble));
      await w.open();
      addTearDown(w.dispose);
      await w.addKey('gpt-oss', 'a');
      w.seatKeyed();
      w.settings
        ..rounds = 1
        ..watchdog = false;
      return w;
    }

    http.StreamedResponse refusal(int status, {String body = '{}', Map<String, String> headers = const {}}) =>
        http.StreamedResponse(Stream.value(utf8.encode(body)), status, headers: headers);

    test('a busy AI is asked again by itself, and then answers', () async {
      for (final status in [429, 500, 503]) {
        var tries = 0;
        final w = await oneAi(() => ++tries < 3 ? refusal(status) : null);
        await w.send('Hello');
        final said = w.current!.messages.lastWhere((m) => m.who == 'gpt-oss');
        expect(said.problem, isNull, reason: '$status');
        expect(said.text, startsWith('Real words'), reason: '$status');
        expect(tries, 3, reason: '$status');
      }
    });

    test('it stops trying when the time is up, and says so', () async {
      var tries = 0;
      final w = await oneAi(() {
        tries++;
        return refusal(503);
      }, recovery: const Duration(milliseconds: 300));
      await w.send('Hello');
      expect(w.current!.messages.last.problem, 'failed');
      expect(w.current!.messages.first.text, 'Hello', reason: 'nothing of the chat is lost');
      expect(tries, greaterThan(1));
      expect(w.busy, isFalse);
    });

    test('a wrong key, an empty account and a used-up day are not asked again', () async {
      for (final (answer, problem) in [
        (() => refusal(401), 'bad_key'),
        (() => refusal(402), 'no_credit'),
        (() => refusal(429, body: '{"quotaId":"GenerateRequestsPerDayPerProject"}'), 'limit'),
        (() => refusal(429, headers: const {'retry-after': '3600'}), 'limit'),
      ]) {
        var tries = 0;
        final w = await oneAi(() {
          tries++;
          return answer();
        });
        w.current!.web = false; // With web search on, one more try goes without it.
        await w.send('Hello');
        expect(w.current!.messages.last.problem, problem);
        expect(tries, 1, reason: problem);
      }
    });

    test('Stop ends the waiting at once', () async {
      final w = await oneAi(() => refusal(503), recovery: const Duration(seconds: 60));
      final sending = w.send('Hello');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      w.stop();
      await sending.timeout(const Duration(seconds: 2));
      expect(w.busy, isFalse);
    });

    test('a damaged answer is a message to the user, never a crash', () async {
      http.StreamedResponse raw(List<int> bytes) => http.StreamedResponse(Stream.value(bytes), 200);
      for (final (what, bytes) in [
        ('broken JSON', utf8.encode('data: {"choices":[{"delta":\n\n')),
        ('the wrong shape', utf8.encode('data: {"choices":[42]}\n\n')),
        ('a list where a map belongs', utf8.encode('data: {"choices":{"delta":"x"}}\n\n')),
        ('letters that are not letters', [...utf8.encode('data: '), 0xff, 0xfe, 0xfd, 10, 10]),
        ('nothing at all', <int>[]),
        ('a web page', utf8.encode('<html>Sorry</html>')),
      ]) {
        var tries = 0;
        final w = await oneAi(() {
          tries++;
          return raw(bytes);
        });
        await w.send('Hello');
        final last = w.current!.messages.last;
        expect(last.who, 'gpt-oss', reason: what);
        expect(last.problem, 'unclear', reason: what);
        expect(tries, 1, reason: what);
        expect(w.busy, isFalse, reason: what);
      }
    });

    test('words that already arrived are never asked for twice', () async {
      var tries = 0;
      final w = await oneAi(() {
        tries++;
        return http.StreamedResponse(
            Stream.fromIterable([utf8.encode('data: {"choices":[{"delta":{"content":"Half an ans"}}]}\n\n'), utf8.encode('data: {oops\n\n')]), 200);
      });
      await w.send('Hello');
      expect(w.current!.messages.last.problem, 'unclear');
      expect(tries, 1);
    });

    test('a damaged list of models does not break the key page', () async {
      for (final body in ['<html>', '{"data":7}', '[]']) {
        final w = Workspace(Vault(null, MemoryStore()), needsKeys: true, makeClient: () => MockClient((_) async => http.Response(body, 200)));
        await w.open();
        addTearDown(w.dispose);
        await expectLater(w.addKey('gpt-oss', 'a'), throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'failed')), reason: body);
      }
    });

    test('Europe is not offered Google\'s free key', () async {
      final w = Workspace(Vault(null, MemoryStore()), needsKeys: true);
      await w.open();
      addTearDown(w.dispose);
      w.setPlace('eu');
      expect(w.freeKey.map((a) => a.id), ['gpt-oss']);
      expect(w.ownKey.map((a) => a.id), containsAll(['gemini', 'mistral-small', 'apertus']), reason: 'LIST-66: Mistral has no free key any more');
      w.setPlace('us');
      expect(w.freeKey.map((a) => a.id), contains('gemini'));
      expect(w.ownKey.map((a) => a.id), isNot(contains('gemini')));
    });

    testWidgets('a new user goes through the whole setup on a small phone, in every language', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = World();
      await world.store.write('practiceAccounts', 'carl@example.com');
      await world.store.write('practiceSignedIn', 'carl@example.com');
      await world.store.write('token', 'practice');
      final w = Workspace(Vault(null, world.store), practice: true, needsKeys: true, clock: () => world.now, makeClient: companies());
      await tester.pumpWidget(CollabRaterApp(session: world.session, workspace: w, speech: Speech()));
      await w.open();
      w.settings.agreed = agreementVersion;
      await world.session.begin();
      await tester.pumpAndSettle();

      Future<void> everyLanguage(String step) async {
        for (final language in [...appLanguages.keys.where((l) => l != 'en'), 'en']) {
          world.session.setLanguage(language);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$language $step');
        }
      }

      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.textContaining('One free key is enough to start'), findsOneWidget);
      // One short paragraph on what a pass key is, and a button for the rest.
      expect(find.text('Pass keys'), findsOneWidget);
      expect(find.textContaining('A key is a long password'), findsOneWidget);
      await tap(tester, find.byKey(const Key('passKeys')));
      expect(find.textContaining('that AI can take a seat at your table'), findsOneWidget);
      expect(find.textContaining('not the passkey that phones use'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(w.settings.place, 'us', reason: 'the app takes over what it knows');
      expect(tester.widget<FilledButton>(find.byKey(const Key('setupNext'))).onPressed, isNull, reason: 'no key, no going on');
      await everyLanguage('keys');
      expect(find.byKey(const Key('get-mistral-small')), findsNothing, reason: 'the paid ones open with a tap');
      await tap(tester, find.byKey(const Key('paidList')));
      for (final ai in ['gemini', 'gpt-oss', 'mistral-small']) {
        expect(find.byKey(Key('link-$ai')), findsOneWidget, reason: 'every AI in both lists is a link');
        await tap(tester, find.byKey(Key('get-$ai')));
        if (ai == 'gemini') {
          // The page behind the window says it too.
          expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('isn’t responsible for them')), findsOneWidget);
          await tap(tester, find.byKey(const Key('yes')));
        }
        expect(find.textContaining('Copy the key right away'), findsOneWidget);
        await tester.enterText(find.byKey(Key('key-$ai')), 'key-$ai');
        await tap(tester, find.byKey(Key('test-$ai')));
        await online(tester);
        expect(w.hasKey(ai), isTrue);
        await tester.tap(find.byTooltip('Close').last);
        await tester.pumpAndSettle();
      }
      await tap(tester, find.byKey(const Key('setupNext')));
      expect(w.current!.seats.map((s) => s.ai), ['gpt-oss']);
      // Test all three companies after explicitly selecting them.
      expect(w.seat('gemini'), isTrue);
      expect(w.seat('mistral-small'), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('setupDone')), findsNothing, reason: 'nobody goes on before an AI has answered');
      await everyLanguage('try');
      await tester.ensureVisible(find.byKey(const Key('tryIt')));
      await tester.tap(find.byKey(const Key('tryIt')));
      // Closing a finished web answer needs the real clock, which a screen test stops.
      // Mistral gets one question a second, so this takes a moment.
      for (var i = 0; i < 1500 && (i < 3 || w.busy); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      final said = 'busy ${w.busy}, stopped by ${w.blockedBy}: ${[for (final m in w.current!.messages) '${m.who}/${m.problem}/${m.text}']}';
      for (final host in ['generativelanguage.googleapis.com', 'api.groq.com', 'api.mistral.ai']) {
        expect(find.textContaining('Real words from $host'), findsWidgets, reason: said);
      }
      await tap(tester, find.byKey(const Key('setupDone')));
      expect(find.byKey(const Key('message')), findsOneWidget);
      expect(w.settings.setUp, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      w.dispose();
    });
  });

  group('paying', () {
    test('the plan opens only after the server has checked the purchase, and only then is the store told', () async {
      final shop = _FakeShop(), api = _PayApi();
      var opened = 0, told = 0;
      final pay = Pay(api, () => 'token', shop: shop, onPaid: () async => opened++);
      addTearDown(pay.dispose);
      await pay.lookUpPrice();
      expect(pay.price, r'$5.00');
      await pay.buy();
      expect(shop.owner, 'owner-1');
      expect(pay.news, PayNews.busy);
      shop.talk.add(const Sale('waiting'));
      await pumpEventQueue();
      expect(pay.news, PayNews.waiting);
      // The server can't check it now, so the store is not told and nothing opens.
      api.refuse = 'payment_unavailable';
      shop.talk.add(Sale('bought', proof: 'p', done: () async => told++));
      await pumpEventQueue();
      expect((opened, told, pay.news), (0, 0, PayNews.waiting));
      api.refuse = null;
      shop.talk.add(Sale('bought', proof: 'p', done: () async => told++));
      await pumpEventQueue();
      expect((opened, told, pay.news), (1, 1, PayNews.paid));
      expect(api.proofs, ['p']);
      // A purchase that has run out is no plan.
      api.old = true;
      shop.talk.add(const Sale('bought', proof: 'old'));
      await pumpEventQueue();
      expect(pay.news, PayNews.nothing);
    });

    test('a purchase from last time comes in quietly, and trouble with it shows nothing', () async {
      final shop = _FakeShop(), api = _PayApi()..refuse = 'purchase_in_use';
      final pay = Pay(api, () => 'token', shop: shop, onPaid: () async {});
      addTearDown(pay.dispose);
      await pay.catchUp();
      expect(shop.caughtUp, isTrue);
      shop.talk.add(const Sale('bought', proof: 'p'));
      await pumpEventQueue();
      expect(pay.news, PayNews.none);
      api.refuse = null;
      shop.talk.add(const Sale('bought', proof: 'p'));
      await pumpEventQueue();
      expect(pay.news, PayNews.paid);
    });

    testWidgets('Windows: Microsoft\'s own payment window for a Store copy, and the website for any other', (tester) async {
      const device = MethodChannel('collabrater/device');
      final asked = <String>[];
      String? price = r'$5.00', bought = 'bought', key = 'a-key', owns;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(device, (call) async {
        asked.add(call.method);
        if (call.method == 'storeKey') expect(call.arguments, {'ticket': 'ticket-1', 'owner': 'owner-1'});
        return switch (call.method) { 'storePrice' => price ?? (throw PlatformException(code: '0x803F6107')), 'storeBuy' => bought, 'storeKey' => key, 'storeOwns' => owns, _ => null };
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(device, null));
      final api = _PayApi(), pages = <String>[];
      Pay make([String product = '9NBLGGH4R315']) {
        final pay = Pay(api, () => 'token', shop: MicrosoftShop(product), openPage: pages.add, onPaid: () async {}, patience: Duration.zero);
        addTearDown(pay.dispose);
        return pay;
      }

      var pay = make();
      await pay.buy();
      await tester.pump();
      expect((pay.news, api.proofs.single), (PayNews.paid, 'a-key'));
      expect(pages, isEmpty);
      // The user closed Microsoft's window.
      bought = 'stopped';
      pay = make();
      await pay.buy();
      await tester.pump();
      expect(pay.news, PayNews.stopped);
      // Paid, but Windows gave no key just now: it waits, and the next start brings it in.
      (bought, key) = ('bought', null);
      pay = make();
      await pay.buy();
      await tester.pump();
      expect(pay.news, PayNews.waiting);
      (key, owns) = ('later-key', 'yes');
      pay = make();
      await pay.catchUp();
      await tester.pump();
      expect((pay.news, api.proofs.last), (PayNews.paid, 'later-key'));
      // Someone without the plan: no key is made, so nothing about them is sent.
      owns = null;
      asked.clear();
      await make().catchUp();
      expect(asked, ['storeOwns']);
      // Not a Store copy, or no plan in the Store yet.
      price = null;
      for (final p in [make(), make('')]) {
        await p.buy();
        expect(p.news, PayNews.waiting);
      }
      expect(pages, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
    });

    test('refusals, stopping, restoring nothing, and the website for computers', () async {
      final shop = _FakeShop(), api = _PayApi();
      final pay = Pay(api, () => 'token', shop: shop, onPaid: () async {}, patience: Duration.zero);
      addTearDown(pay.dispose);
      for (final (why, news) in [('already_paid', PayNews.alreadyPaid), ('store_not_connected', PayNews.notOpen), ('offline', PayNews.failed)]) {
        api.refuse = why;
        await pay.buy();
        expect(pay.news, news);
      }
      shop.talk.add(const Sale('bought', proof: 'x'));
      api.refuse = 'purchase_in_use';
      await pumpEventQueue();
      expect(pay.news, PayNews.inUse);
      shop.talk.add(const Sale('stopped'));
      await pumpEventQueue();
      expect(pay.news, PayNews.stopped);
      api.refuse = null;
      await pay.restore();
      expect(pay.news, PayNews.nothing);
      shop.open = false;
      await pay.buy();
      expect(pay.news, PayNews.notOpen);
      final pages = <String>[];
      final computer = Pay(api, () => 'token', openPage: pages.add, onPaid: () async {});
      addTearDown(computer.dispose);
      await computer.buy();
      expect(pages, ['https://pay.test/']);
    });
  });

  group('renewing', () {
    Account account({bool paid = true, bool renews = true, String? store = 'google', ({String store, int since})? problem}) =>
        Account('a@example.com', paid: paid, store: paid ? store : null, renews: renews, until: paid ? DateTime(2027, 2, 1) : null, problem: problem);

    Future<(Workspace, Pay, List<String>)> show(WidgetTester tester, Account a, {bool computer = false, _PayApi? api}) async {
      final w = Workspace(Vault(null, MemoryStore()));
      final pages = <String>[];
      final pay = Pay(api ?? _PayApi(), () => 'token', shop: computer ? null : _FakeShop(), openPage: computer ? pages.add : null, openStore: pages.add, onPaid: () async {});
      w
        ..pay = pay
        ..applyAccount(a);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: SingleChildScrollView(child: PlanFacts(w))),
      ));
      await tester.pumpAndSettle();
      return (w, pay, pages);
    }

    Future<void> end(WidgetTester tester, Workspace w, Pay pay) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      pay.dispose();
      w.dispose();
    }

    testWidgets('the date is there, and the button opens the store\'s own page', (tester) async {
      final (w, pay, pages) = await show(tester, account());
      expect(find.text('Renews on February 1, 2027.'), findsOneWidget);
      expect(find.text('Paid through: Google Play'), findsOneWidget);
      expect(find.byKey(const Key('payProblem')), findsNothing);
      await tester.tap(find.byKey(const Key('managePlan')));
      await tester.pumpAndSettle();
      expect(pages, ['https://store.test/card']);
      expect(pay.wentOut, isTrue);
      w.applyAccount(account(renews: false));
      await tester.pumpAndSettle();
      expect(find.text('Ends on February 1, 2027.'), findsOneWidget);
      await end(tester, w, pay);
    });

    testWidgets('a payment that failed is told once for each time, and a page that does not open says so', (tester) async {
      final api = _PayApi()..refuse = 'offline';
      final (w, pay, pages) = await show(tester, account(paid: false, problem: (store: 'google', since: 7)), api: api);
      expect(find.byKey(const Key('payProblem')), findsOneWidget);
      await tester.tap(find.byKey(const Key('managePlan')));
      await tester.pumpAndSettle();
      expect(pages, isEmpty);
      expect(pay.news, PayNews.noPage);
      expect(w.payNews, isTrue);
      w
        ..payNewsSeen(w.payTrouble!, w.visit)
        ..applyAccount(account(paid: false, problem: (store: 'google', since: 7)));
      expect(w.payNews, isFalse);
      w.applyAccount(account());
      w.applyAccount(account(paid: false, problem: (store: 'google', since: 8)));
      expect(w.payNews, isTrue, reason: 'another month, another failure');
      await end(tester, w, pay);
    });

    // ChatGPT's check, Jan 1, 2027.
    test('closing one warning leaves a newer one, and another person\'s, unread', () {
      final w = Workspace(Vault(null, MemoryStore()));
      addTearDown(w.dispose);
      w.applyAccount(account(paid: false, problem: (store: 'google', since: 7)));
      final shown = w.payTrouble!, visit = w.visit;
      w.applyAccount(account(paid: false, problem: (store: 'google', since: 8)));
      w.payNewsSeen(shown, visit);
      expect(w.payNews, isTrue, reason: 'the newer one was never on the screen');
      w.applyAccount(const Account('b@example.com', paid: false, problem: (store: 'google', since: 7)));
      expect(w.payNews, isTrue, reason: 'the same store and time, but another person');
      w.payNewsSeen(w.payTrouble!, w.visit - 1);
      expect(w.payNews, isTrue, reason: 'it was shown to the person before');
    });

    test('a closed or failed payment window gives the place back for the one who opened it, and a taken place is told', () async {
      final shop = _FakeShop(), api = _PayApi();
      var who = 'token-a';
      final pay = Pay(api, () => who, shop: shop, onPaid: () async {});
      addTearDown(pay.dispose);
      await pay.buy();
      who = 'token-b';
      shop.talk.add(const Sale('stopped'));
      await pumpEventQueue();
      expect(api.released, ['token-a']);
      expect(pay.news, PayNews.stopped);
      await pay.buy();
      shop.talk.add(const Sale('waiting', proof: 'later'));
      await pumpEventQueue();
      expect(api.proofs, ['later']);
      expect(api.released, ['token-a']);
      expect(pay.news, PayNews.waiting);
      api.refuse = 'purchase_open';
      await pay.buy();
      expect(pay.news, PayNews.open);
    });

    test('a payment page that arrives after somebody else signed in is not opened', () async {
      final pages = <String>[];
      var who = 'token-a';
      for (final job in [(Pay p) => p.manage(), (Pay p) => p.buy()]) {
        who = 'token-a';
        final api = _SlowPayApi();
        final pay = Pay(api, () => who, openPage: pages.add, openStore: pages.add, onPaid: () async {});
        final doing = job(pay);
        who = 'token-b';
        api.answer.complete('https://pay.test/a');
        await doing;
        expect(pages, isEmpty);
        expect((pay.news, pay.wentOut), (PayNews.none, false));
        pay.dispose();
      }
    });

    testWidgets('billing history shows every payment, a failed one too, and nothing of it to the next person', (tester) async {
      final api = _PayApi()..refuse = 'offline';
      var who = 'token-a';
      final pay = Pay(api, () => who, onPaid: () async {});
      addTearDown(pay.dispose);
      Widget page(Key key) => MaterialApp(
            key: key,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(body: SingleChildScrollView(child: BillingHistory(pay))),
          );
      await tester.pumpWidget(page(const Key('a')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('billAgain')), findsOneWidget);
      api
        ..refuse = null
        ..paidSoFar = [
          Payment('google', DateTime(2027, 2, 1), failed: true),
          Payment('google', DateTime(2027, 1, 1), millis: 5490, currency: 'USD'),
        ];
      await tester.tap(find.byKey(const Key('billAgain')));
      await tester.pumpAndSettle();
      expect(find.text('January 1, 2027'), findsOneWidget);
      expect(find.text(r'$5.49'), findsOneWidget);
      expect(find.text('Google Play · Not paid'), findsOneWidget);
      expect(find.byKey(const Key('billStore')), findsOneWidget);
      who = 'token-b';
      await tester.pumpWidget(page(const Key('a')));
      await tester.pumpAndSettle();
      expect(find.text(r'$5.49'), findsNothing);
      api.paidSoFar = const [];
      await tester.pumpWidget(page(const Key('b')));
      await tester.pumpAndSettle();
      expect(find.text('No payments yet.'), findsOneWidget);
    });

    testWidgets('a phone opens only its own store, and a computer opens every one', (tester) async {
      final (w, pay, _) = await show(tester, account(store: 'stripe'));
      expect(find.byKey(const Key('managePlan')), findsNothing);
      expect(find.text('Renews on February 1, 2027.'), findsOneWidget);
      await end(tester, w, pay);
      final (w2, pay2, _) = await show(tester, account(store: 'stripe'), computer: true);
      expect(find.byKey(const Key('managePlan')), findsOneWidget);
      await end(tester, w2, pay2);
    });
  });

  group('saving', () {
    test('work comes back after closing, is locked on disk, and a damaged file is kept', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore();
      final file = File('${folder.path}/w');
      final w = await workspace(vault: Vault(file, store));
      await w.send('remember the blue bicycle');
      w.newChat(temporary: true);
      await w.send('forget the red one');
      await w.save();
      expect(utf8.decode(await file.readAsBytes(), allowMalformed: true), isNot(contains('bicycle')));
      final again = await workspace(vault: Vault(file, store));
      expect(again.search('blue bicycle').length, 1);
      expect(again.search('red one'), isEmpty);
      await file.writeAsBytes([1, 2, 3]);
      final broken = await workspace(vault: Vault(file, store));
      expect(broken.damaged, isTrue);
      expect(folder.listSync().where((f) => f.path.contains('unreadable')).length, 1);
    });

    test('photos and files are kept apart from the chats, locked, and written only once', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w');
      List<File> on(String kind) => Directory('${file.path}-$kind').existsSync() ? Directory('${file.path}-$kind').listSync().whereType<File>().toList() : [];
      final photo = Uint8List.fromList([for (var i = 0; i < 300000; i++) (i * 7919) >> 3 & 255]), form = Uint8List.fromList(utf8.encode('%PDF- a form'));
      final w = await workspace(vault: Vault(file, store));
      w.current!.messages.add(Message(who: 'user', name: '', text: 'my shop', files: [
        Attachment(name: 'shop.png', mime: 'image/png', bytes: photo),
        Attachment(name: 'form.pdf', mime: 'application/pdf', bytes: form),
      ]));
      await w.save();
      expect(w.damaged, isFalse);
      expect([on('photos').length, on('files').length, on('videos').length], [1, 1, 0]);
      expect(await file.length(), lessThan(50000), reason: 'the photo is not in the file with the chats');
      expect(await on('files').single.readAsBytes(), isNot(containsAllInOrder(form)), reason: 'it is locked');
      final [shop, paper] = w.current!.messages.single.files;
      expect(shop.here, isNull, reason: 'it does not stay in the memory');
      expect(shop.size, photo.length);
      expect(await shop.load(), photo);
      // A small change writes the chats again, and not the photo.
      final before = on('photos').single.lastModifiedSync();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      w.current!.title = 'Shop';
      await w.save();
      expect(on('photos').single.lastModifiedSync(), before);
      // After closing the app, both come back, and a backup still holds everything.
      final again = await workspace(vault: Vault(file, store));
      final back = again.search('my shop').single.messages.single.files;
      expect(back.first.here, isNull);
      expect([await back.first.load(), await back.last.load()], [photo, form]);
      expect([back.first.mark, back.last.mark], [shop.mark, paper.mark]);
      final other = await workspace();
      await other.restoreBackup(await again.backup('word'), 'word');
      expect(other.search('my shop').single.messages.single.files.first.bytes, photo);
      expect(back.first.here, isNull, reason: 'the backup gives the memory back');
      // One lost photo does not close the chats.
      await on('photos').single.writeAsBytes([1, 2, 3]);
      final hurt = await workspace(vault: Vault(file, store));
      expect(hurt.damaged, isFalse);
      final lost = hurt.search('my shop').single.messages.single.files.first;
      await expectLater(lost.load(), throwsA(isA<FileLost>().having((e) => e.why, 'why', 'damaged')));
      // Without the chat, its photo and its form go too.
      hurt.deleteChat(hurt.search('my shop').single);
      await hurt.save();
      expect([on('photos'), on('files')], [isEmpty, isEmpty]);
    });

    test('a backup that misses a photo is never taken for a whole one', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w');
      Attachment photo(String name) => Attachment(name: name, mime: 'image/png', bytes: Uint8List.fromList(utf8.encode('a photo called $name')));
      final first = await workspace(vault: Vault(file, store));
      first.current!.messages.add(Message(who: 'user', name: '', text: 'my shop', files: [
        photo('door.png'),
        photo('sign.png'),
        Attachment(name: 'empty.bin', mime: 'application/octet-stream', bytes: Uint8List(0)),
      ]));
      first.backedUp('correct horse');
      await first.save();
      final [door, sign, empty] = first.current!.messages.single.files;
      expect(await empty.load(), isEmpty, reason: 'a file with nothing in it is not a lost one');
      File on(Attachment f) => File('${file.path}-photos/${f.id}');
      final whole = await first.backup('correct horse');
      // One is gone, and the other is damaged.
      await on(door).delete();
      await on(sign).writeAsBytes([1, 2, 3]);
      final w = await workspace(vault: Vault(file, store));
      final [a, b, _] = w.search('my shop').single.messages.single.files;
      await expectLater(a.load(), throwsA(isA<FileLost>().having((e) => e.why, 'why', 'missing')));
      await expectLater(b.load(), throwsA(isA<FileLost>().having((e) => e.why, 'why', 'damaged')));
      await expectLater(w.backup('correct horse'), throwsA(isA<FilesLost>().having((e) => e.names, 'names', ['door.png', 'sign.png'])));
      // The automatic one is not replaced by half a backup, and the app can say what is missing.
      w.settings.autoFingerprint = '';
      final kept = <String>[];
      expect(await w.backUpItself((_, text) async { kept.add(text); return true; }), isFalse);
      expect([kept, w.notBackedUp], [isEmpty, ['door.png', 'sign.png']]);
      // The user can still say yes to one without them. Their names are in it.
      final part = await w.backup('correct horse', without: true);
      expect((await Vault.openWithPassword(part, 'correct horse') as Map)['lost'], ['door.png', 'sign.png']);
      final other = await workspace();
      await other.restoreBackup(part, 'correct horse');
      await expectLater(other.search('my shop').single.messages.single.files.first.load(), throwsA(isA<FileLost>()), reason: 'it does not come back as an empty picture');
      // Saving the chats does not forget that there was a photo.
      await w.save();
      final later = await workspace(vault: Vault(file, store));
      expect(later.search('my shop').single.messages.single.files.first.size, greaterThan(0));
      final good = await workspace();
      await good.restoreBackup(whole, 'correct horse');
      expect(utf8.decode(await good.search('my shop').single.messages.single.files.first.load()), 'a photo called door.png');
    });

    test('a backup belongs to one person from beginning to end, also when that person goes and comes back', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final w = await workspace(vault: Vault(File('${folder.path}/w'), MemoryStore()));
      await w.openFor('a@example.com');
      late Completer<void> gate;
      Attachment slow() {
        final bytes = Uint8List.fromList([1, 2, 3, 4]);
        return Attachment(name: 'slow.png', mime: 'image/png', bytes: bytes)..keptBy((_, _) async {
            await gate.future;
            return bytes;
          });
      }

      void fill() {
        gate = Completer<void>();
        w.current!.messages.add(Message(who: 'user', name: '', text: 'secret of a', files: [slow()]));
      }

      fill();
      // Somebody else signs in while the photos are being read.
      final first = expectLater(w.backup('word-of-a'), throwsA(isA<AccountChanged>()));
      await w.openFor('b@example.com');
      w.current!.messages.add(Message(who: 'user', name: '', text: 'secret of b'));
      gate.complete();
      await first;
      // And the first person is back before it is done.
      await w.openFor('a@example.com');
      fill();
      final second = expectLater(w.backup('word-of-a'), throwsA(isA<AccountChanged>()));
      await w.openFor('b@example.com');
      await w.openFor('a@example.com');
      gate.complete();
      await second;
      // The automatic one writes nothing then, and nothing of it is noted for the next person.
      fill();
      w.backedUp('word-of-a');
      w.settings.autoFingerprint = '';
      final kept = <String>[];
      final own = w.backUpItself((_, text) async {
        kept.add(text);
        return false;
      });
      await w.openFor('b@example.com');
      w.backedUp('word-of-b');
      gate.complete();
      expect(await own, isTrue);
      expect([kept, w.backsUpItself], [isEmpty, true], reason: 'the failure of one person does not switch it off for the other');
      // What is written while a backup is being made is not in it, and still counts as new.
      final c = w.current!;
      final bytes = Uint8List.fromList([9, 9]);
      gate = Completer<void>();
      c.messages.add(Message(who: 'user', name: '', text: 'before', files: [Attachment(name: 'x.png', mime: 'image/png', bytes: bytes)..keptBy((_, _) async {
            await gate.future;
            return bytes;
          })]));
      final making = w.makeOne('word-of-b');
      c.messages.add(Message(who: 'user', name: '', text: 'written meanwhile'));
      gate.complete();
      final made = await making;
      final inside = jsonEncode(await Vault.openWithPassword(made.text, 'word-of-b'));
      expect([inside.contains('before'), inside.contains('written meanwhile'), inside.contains('secret of a')], [true, false, false]);
      w.settings.backupDay = '2026-12-01';
      w.backedUp('word-of-b', of: made);
      w.settings.backupDay = '2026-12-01';
      expect(w.remindOfBackup(), isTrue, reason: 'the last message is not backed up yet');
    });

    test('two people who make their first backup in the same minute never share a file', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w'), now = DateTime(2027, 1, 1, 12);
      final w = await workspace(vault: Vault(file, store), clock: () => now);
      final kept = <String, String>{};
      Future<bool> keep(String name, String text) async {
        kept[name] = text;
        return true;
      }

      Future<String> begin(String who) async {
        await w.openFor('$who@example.com');
        w.current!.messages.add(Message(who: 'user', name: '', text: 'words of $who'));
        w.backedUp('password of $who');
        expect(await w.backUpItself(keep), isTrue);
        return w.settings.autoName;
      }

      final a = await begin('a'), b = await begin('b');
      expect(a, isNot(b));
      expect(kept.keys, [a, b]);
      for (final (name, who) in [(a, 'a'), (b, 'b')]) {
        expect(jsonEncode(await Vault.openWithPassword(kept[name]!, 'password of $who')), contains('words of $who'));
      }
      // The name stays, also after closing the app, so each new one replaces only the person's own.
      await w.openFor('a@example.com');
      await w.save();
      final again = await workspace(vault: Vault(file, store), clock: () => now);
      await again.openFor('a@example.com');
      expect(again.settings.autoName, a);
      again.current!.messages.add(Message(who: 'user', name: '', text: 'more'));
      expect(await again.backUpItself(keep), isTrue);
      expect(kept.keys, [a, b]);
    });

    test('nobody hears that a backup came back before it is really saved', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final from = await workspace();
      from.current!.messages.add(Message(who: 'user', name: '', text: 'my shop', files: [Attachment(name: 'door.png', mime: 'image/png', bytes: Uint8List.fromList([1, 2, 3]))]));
      final text = await from.backup('correct horse');
      final store = MemoryStore(), file = File('${folder.path}/w'), v = _FullVault(file, store), w = await workspace(vault: v);
      v.full = true;
      await expectLater(w.restoreBackup(text, 'correct horse'), throwsA(isA<NotSaved>()));
      expect(w.search('my shop'), hasLength(1), reason: 'it is here, and can be saved as soon as there is room');
      v.full = false;
      await w.restoreBackup(text, 'correct horse');
      // Written by the time it says so, and not a moment later.
      final again = await workspace(vault: Vault(file, store));
      expect(await again.search('my shop').single.messages.single.files.single.load(), [1, 2, 3]);
    });

    test('a damaged or missing photo comes back from the backup, in the same chat, and is checked before it counts', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w');
      Attachment photo(String name) => Attachment(name: name, mime: 'image/png', bytes: Uint8List.fromList(utf8.encode('a photo called $name')));
      final first = await workspace(vault: Vault(file, store));
      first.current!.messages.add(Message(who: 'user', name: '', text: 'my shop', files: [photo('door.png'), photo('sign.png'), photo('roof.png')]));
      await first.save();
      final whole = await first.backup('correct horse');
      final [door, sign, _] = first.current!.messages.single.files;
      File on(Attachment f) => File('${file.path}-photos/${f.id}');
      await on(door).delete();
      await on(sign).writeAsBytes([1, 2, 3]);
      final w = await workspace(vault: Vault(file, store));
      List<Attachment> here(Workspace w) => w.search('my shop').single.messages.single.files;
      await expectLater(here(w)[0].load(), throwsA(isA<FileLost>()));
      await expectLater(here(w)[1].load(), throwsA(isA<FileLost>()));
      // The damaged ones were here all the time. The chat is the same one.
      expect(await w.restoreBackup(whole, 'correct horse'), 2);
      expect(w.search('my shop'), hasLength(1));
      await w.save();
      expect(here(w).map((f) => f.here), everyElement(isNull), reason: 'they are on the device again');
      final again = await workspace(vault: Vault(file, store));
      expect([for (final f in here(again)) utf8.decode(await f.load())], ['a photo called door.png', 'a photo called sign.png', 'a photo called roof.png']);
      // A file of the right length with other contents is not taken for the photo.
      final shelf = again.vault.shelf!, a = here(again)[0], other = Attachment(id: 'other', name: 'o', mime: 'image/png', bytes: Uint8List.fromList(List.filled(a.size, 7)));
      await shelf.keep(other, base64Decode((await store.read('vaultKey'))!));
      await File('${file.path}-photos/other').copy(on(a).path);
      await expectLater(a.load(), throwsA(isA<FileLost>().having((e) => e.why, 'why', 'damaged')));
      // Saving good contents under a number that is taken by something damaged puts the good ones there.
      final good = Attachment(id: a.id, name: a.name, mime: a.mime, bytes: Uint8List.fromList(utf8.encode('a photo called door.png')));
      await shelf.keep(good, base64Decode((await store.read('vaultKey'))!));
      expect(utf8.decode(await a.load()), 'a photo called door.png');
    });

    test('a save that waits goes to the person it belongs to, also when somebody else signs in meanwhile', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w');
      final v = Vault(file, store);
      await v.own('a@example.com');
      Map<String, dynamic> of(String who, int n) => {'chats': ['$who $n'], 'big': 'x' * 200000};
      final waiting = [for (var i = 0; i < 5; i++) v.save(of('a', i))];
      final moving = v.moveTo('b@example.com');
      // Handed over while the move is under way.
      waiting.add(v.save(of('a', 5)));
      await moving;
      expect(await v.load(), isNull, reason: 'nothing of the first person is in the file of the second');
      waiting.add(v.save(of('b', 0)));
      final back = v.moveTo('a@example.com');
      await Future.wait([...waiting, back]);
      expect((await v.load())!['chats'], ['a 5']);
      await v.moveTo('b@example.com');
      expect((await v.load())!['chats'], ['b 0']);
      // The same with everything around it: photos too, and a change made a moment before.
      final w = await workspace(vault: Vault(File('${folder.path}/all'), MemoryStore()));
      void write(String text) {
        w.current!.messages.add(Message(who: 'user', name: '', text: text, files: [Attachment(name: '$text.png', mime: 'image/png', bytes: Uint8List.fromList(utf8.encode(text)))]));
        w.changed();
      }

      await w.openFor('a@example.com');
      write('only for a');
      await w.openFor('b@example.com');
      expect(w.search('only for a'), isEmpty);
      write('only for b');
      await w.openFor('a@example.com');
      expect((w.search('only for a').length, w.search('only for b').length), (1, 0));
      expect(utf8.decode(await w.search('only for a').single.messages.single.files.single.load()), 'only for a');
      await w.openFor('b@example.com');
      expect((w.search('only for a').length, w.search('only for b').length), (0, 1));
      expect(utf8.decode(await w.search('only for b').single.messages.single.files.single.load()), 'only for b');
      expect(w.damaged, isFalse);
    });

    test('photos from an older copy move out of the chats, and nothing is lost', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w');
      // This is how copies before January 2027 saved them: everything in one file.
      final old = Chat(title: 'Old', seats: [Seat('gpt-oss')], lead: 'gpt-oss', messages: [Message(who: 'user', name: '', text: 'old photo')]).toJson();
      (old['messages'] as List).first['files'] = [{'name': 'old.jpg', 'mime': 'image/jpeg', 'bytes': base64Encode([5, 6, 7, 8]), 'text': null}];
      await Vault(file, store).save({'chats': [old]});
      final w = await workspace(vault: Vault(file, store));
      expect(w.damaged, isFalse);
      await w.save();
      expect(Directory('${file.path}-photos').listSync(), hasLength(1));
      final again = await workspace(vault: Vault(file, store));
      expect(await again.search('old photo').single.messages.single.files.single.load(), [5, 6, 7, 8]);
    });

    test('a photo that an AI needs is in the memory just as long as it takes', () async {
      final f = Attachment(name: 'a.png', mime: 'image/png', bytes: Uint8List.fromList([1, 2, 3]));
      f.keptBy((_, _) async => Uint8List.fromList([1, 2, 3]));
      expect(f.here, isNull);
      expect(() => f.bytes, throwsStateError);
      await Attachment.open([f, f], () async => expect(f.bytes, [1, 2, 3]));
      expect(f.here, isNull);
      await expectLater(Attachment.open([f], () async => throw const FormatException()), throwsFormatException);
      expect(f.here, isNull, reason: 'also when it went wrong');
    });

    test('the app speaks about backups once a day, only when there is something new', () async {
      var now = DateTime(2026, 12, 25, 12);
      final w = await workspace(clock: () => now);
      expect(w.remindOfBackup(), isFalse, reason: 'nobody is asked on the first day');
      await w.send('hello', to: 'gpt-oss');
      expect(w.remindOfBackup(), isFalse);
      now = DateTime(2026, 12, 26, 9);
      expect(w.remindOfBackup(), isTrue);
      expect(w.remindOfBackup(), isFalse, reason: 'once a day');
      w.backedUp('correct horse');
      now = DateTime(2026, 12, 27, 9);
      expect(w.remindOfBackup(), isFalse, reason: 'nothing is new');
      await w.send('more', to: 'gpt-oss');
      expect(w.remindOfBackup(), isTrue);
    });

    test('after the first backup, the app makes its own at the end of a conversation', () async {
      final w = await workspace();
      final kept = <String, String>{};
      Future<bool> keep(String name, String text) async {
        kept[name] = text;
        return true;
      }

      await w.send('hello', to: 'gpt-oss');
      await w.backUpItself(keep);
      expect(kept, isEmpty, reason: 'there is no password yet');
      w.backedUp('correct horse');
      expect(w.backsUpItself, isTrue);
      expect(await w.backUpItself(keep), isTrue);
      expect(kept.length, 1);
      final other = await workspace();
      expect(await other.restoreBackup(kept.values.single, 'correct horse'), greaterThan(0));
      expect(jsonEncode(await Vault.openWithPassword(kept.values.single, 'correct horse')), isNot(contains('correct horse')));
      final before = kept.values.single;
      await w.backUpItself(keep);
      expect(kept.values.single, before, reason: 'nothing is new');
      await w.send('more', to: 'gpt-oss');
      expect(await w.backUpItself((_, _) async => throw const FileSystemException('full')), isFalse);
      expect(await w.backUpItself(keep), isTrue);
      expect(kept.length, 1, reason: 'one file, replaced each time');
      expect(kept.values.single, isNot(before));
      w.stopBackingUp();
      expect(w.backsUpItself, isFalse);
    });

    test('when the storage does not answer, nothing is overwritten and the work is back later', () async {
      final folder = Directory.systemTemp.createTempSync('shut');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/work');
      final store = _MoodyStore();
      final w = await workspace(vault: Vault(file, store));
      await w.send('precious words', to: 'gpt-oss');
      await w.save();
      final before = file.readAsBytesSync();
      store.shut = true;
      final locked = await workspace(vault: Vault(file, store));
      expect(locked.damaged, isTrue);
      await locked.save();
      expect(file.readAsBytesSync(), before, reason: 'the file and its key stay as they were');
      store.shut = false;
      final again = await workspace(vault: Vault(file, store));
      expect(again.damaged, isFalse);
      expect(again.search('precious').length, 1);
    });

    test('a PDF in a language its fonts do not have is drawn, over as many pages as it needs', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final short = await toPdf([const Block([Run('你好，世界')], heading: 1), const Block([Run('नमस्ते')])]);
      expect(utf8.decode(short.sublist(0, 5)), '%PDF-');
      final long = await toPdf([for (var i = 0; i < 120; i++) Block([Run('第 $i 行')])]);
      expect(RegExp('/Type ?/Page[^s]').allMatches(latin1.decode(long)).length, greaterThan(1));
    });

    test('the voice window hears the language of the app', () {
      expect(speechTag(const Locale('en'), const Locale('en', 'GB')), 'en-GB');
      expect(speechTag(const Locale('de'), const Locale('en', 'US')), 'de');
      expect(speechTag(const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'), const Locale('en', 'US')), 'zh-TW');
      expect(speechTag(const Locale('zh'), const Locale('en', 'US')), 'zh-CN');
    });

    test('a model that refuses the creativity setting is asked again without it', () async {
      final bodies = <String>[];
      final ai = keyedAi('claude', 'k', () => MockClient((r) async {
            bodies.add(r.body);
            return r.body.contains('temperature')
                ? http.Response('{"error":{"message":"temperature is not supported"}}', 400)
                : http.Response('data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"yes"}}\n\n', 200);
          }));
      final said = await ai.send(const AiRequest(ask: Ask.answer, system: '', text: 'q', creativity: .5, model: 'm')).map((p) => p.text).join();
      expect(said, 'yes');
      expect(bodies, hasLength(2));
    });

    test('a backup restores elsewhere, holds no keys, and needs its password', () async {
      final w = await workspace(client: () => MockClient((_) async => http.Response('{"data":[{"id":"claude-haiku-5-5"}]}', 200)));
      await w.addKey('claude', 'secret-key-value');
      await w.send('hello', to: 'gpt-oss');
      w.mail = const MailAccount('me@example.com', 'secret-mail-password', 'imap.example.com');
      final file = await w.backup('correct horse');
      final opened = jsonEncode(await Vault.openWithPassword(file, 'correct horse'));
      expect(opened, isNot(contains('secret-key-value')));
      expect(opened, isNot(contains('secret-mail-password')));
      final other = await workspace();
      expect(await other.restoreBackup(file, 'correct horse'), greaterThan(0));
      expect(other.search('hello').length, 1);
      await expectLater(other.restoreBackup(file, 'wrong'), throwsA(anything));
      await w.setKeyPassword('lock');
      await w.addKey('claude', 'secret-key-value-2');
      expect(w.keysHavePassword, isTrue);
      expect(await w.unlockKeys('no'), isFalse);
      expect(await w.unlockKeys('lock'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('moving between two devices', () {
    test('a chat that went on elsewhere brings its new messages, and nothing comes twice', () async {
      final phone = await workspace(), tablet = await workspace();
      await phone.send('first question', to: 'gpt-oss');
      const word = 'correct horse';
      expect(await tablet.restoreBackup(await phone.backup(word), word), greaterThan(0));
      final there = tablet.chats.firstWhere((c) => c.id == phone.current!.id);
      expect(there.messages.map((m) => m.id), phone.current!.messages.map((m) => m.id));
      // The tablet goes on, and so does the phone.
      tablet.current = there;
      await tablet.send('second question', to: 'gpt-oss');
      expect(await phone.restoreBackup(await tablet.backup(word), word), greaterThan(0));
      expect(phone.current!.messages.map((m) => m.text), contains('second question'));
      await phone.send('from the phone', to: 'gpt-oss');
      await tablet.send('from the tablet', to: 'gpt-oss');
      final back = await tablet.backup(word);
      expect(await phone.restoreBackup(back, word), 1);
      final said = [for (final m in phone.current!.messages) if (m.who == 'user') m.text];
      expect(said, unorderedEquals(['first question', 'second question', 'from the phone', 'from the tablet']));
      expect(said.take(2), ['first question', 'second question']);
      expect(await phone.restoreBackup(back, word), 0);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a document changed on both devices is kept twice, once', () async {
      final a = await workspace(), b = await workspace();
      const word = 'correct horse';
      a.docs.add(Doc(id: 'd', title: 'Letter', content: [{'insert': 'one\n'}]));
      b.docs.add(Doc(id: 'd', title: 'Letter', content: [{'insert': 'two\n'}]));
      final file = await a.backup(word);
      await b.restoreBackup(file, word);
      await b.restoreBackup(file, word);
      expect(b.docs.map((d) => d.title), ['Letter', 'Letter (2)']);
      expect(b.docs.first.content, [{'insert': 'two\n'}]);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a backup is packed smaller without a letter changed, and the user decides about the password', () async {
      final words = {'chats': [], 'text': List.filled(5000, 'Grüße, 你好, שלום \n').join()};
      for (final password in ['correct horse', null]) {
        final file = await Vault.lockWithPassword(words, password);
        expect(Vault.hasLock(file), password != null);
        expect(file.length, lessThan(jsonEncode(words).length ~/ 10));
        expect(await Vault.openWithPassword(file, password ?? ''), words);
      }
      final w = await workspace(), other = await workspace();
      await w.send('hello', to: 'gpt-oss');
      w.lockBackups(false);
      expect(w.backsUpItself, isFalse, reason: 'the user makes the first one');
      w.backedUp('for the cloud');
      final kept = <String>[];
      await w.backUpItself((_, text) async {
        kept.add(text);
        return true;
      });
      expect(Vault.hasLock(kept.single), isFalse);
      expect(await other.restoreBackup(kept.single, ''), greaterThan(0));
      w.lockBackups(true);
      expect(w.backsUpItself, isFalse, reason: 'now it needs a password first');
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a backup brings back what is scheduled and the finances, and both count as something new', () async {
      final noon = DateTime(2026, 12, 25, 12);
      final w = await workspace(clock: () => noon);
      await w.send('hello', to: 'gpt-oss');
      w.backedUp('correct horse');
      final kept = <String>[];
      Future<bool> keep(String _, String text) async {
        kept.add(text);
        return true;
      }

      await w.backUpItself(keep);
      expect(kept, hasLength(1));
      w.money = [...w.money, Entry(id: 'rent', cents: -90000, what: 'Rent', on: noon)];
      await w.backUpItself(keep);
      expect(kept, hasLength(2), reason: 'an entry in the finances is something new');
      w.scheduled = [
        Scheduled(id: 'over', text: 'once, and over tomorrow', at: DateTime(2026, 12, 25, 18)),
        Scheduled(id: 'later', text: 'once', at: DateTime(2026, 12, 30, 9)),
        Scheduled(id: 'daily', text: 'every day', at: DateTime(2026, 12, 25, 18), every: 'day'),
      ];
      await w.backUpItself(keep);
      expect(kept, hasLength(3), reason: 'so is a plan');
      final other = await workspace(clock: () => DateTime(2026, 12, 26, 12));
      await other.restoreBackup(kept.last, 'correct horse');
      expect(other.money.single.cents, -90000);
      expect([for (final x in other.scheduled) (x.id, x.at)], [('daily', DateTime(2026, 12, 26, 18)), ('later', DateTime(2026, 12, 30, 9))]);
      expect(await other.restoreBackup(kept.last, 'correct horse'), 0, reason: 'nothing comes twice');
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a backup from before still opens', () async {
      // Made by the app before backups were packed.
      final salt = List.filled(16, 7), nonce = List.filled(12, 3);
      final key = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 210000, bits: 256).deriveKeyFromPassword(password: 'correct horse', nonce: salt);
      final box = await AesGcm.with256bits().encrypt(utf8.encode('{"chats":[],"docs":[]}'), secretKey: key, nonce: nonce);
      final old = jsonEncode({'app': 'CollabRater', 'v': 1, 'salt': base64Encode(salt), 'data': base64Encode(box.concatenation())});
      expect(await Vault.openWithPassword(old, 'correct horse'), {'chats': [], 'docs': []});
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a damaged part brings back nothing at all, and a newer kind of backup is refused', () async {
      final w = await workspace();
      const word = 'correct horse';
      final before = w.chats.length;
      final half = await Vault.lockWithPassword({'chats': [Chat(title: 'Good', seats: [], lead: '').toJson()], 'docs': [42]}, word);
      await expectLater(w.restoreBackup(half, word), throwsA(anything));
      expect(w.chats, hasLength(before));
      final newer = jsonDecode(await w.backup(word)) as Map;
      newer['v'] = 3;
      await expectLater(w.restoreBackup(jsonEncode(newer), word), throwsA(anything));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('the speaker', () {
    test('answers are read the way they should sound, in pieces a phone accepts', () {
      expect(spokenParts('# Plan\n**Buy** two [bikes](https://a.test/x) and *sell* one_two.\n```\ncode\n```\n- done'), ['Plan\nBuy two bikes and sell one_two.\ndone']);
      expect(spokenParts('| A | B |\n|---|---|\n| 1 | 2 |').single, isNot(contains('|')));
      expect(spokenParts('```\nonly code\n```'), isEmpty);
      final long = spokenParts('This is one sentence of an answer. ' * 400);
      expect(long.length, greaterThan(10));
      expect(long.every((p) => p.length <= 800), isTrue);
      expect(long.join(' ').split('sentence').length, 401, reason: 'nothing is left out');
      final emoji = spokenParts('😀a' * 2000);
      expect(emoji.join().runes.length, 4000, reason: 'no letter is cut in half');
    });

    test('a long answer is read to the end, Stop ends it, and a broken voice loses nothing', () async {
      final voice = _FakeVoice();
      final speech = Speech(voice)..use(const Locale('de'));
      Future<void> read() => speech.read([(ai: 'claude', text: 'Ein Satz. ' * 300), (ai: 'chatgpt', text: 'Ende.')], team: ['claude', 'chatgpt'], chosen: {}, speed: 1);
      await read();
      expect(voice.said.last, 'Ende.');
      expect(voice.said.length, greaterThan(3));
      expect(speech.speaking.value, isNull);
      voice
        ..said.clear()
        ..onSpeak = speech.stop;
      await read();
      expect(voice.said, hasLength(1));
      voice.onSpeak = () => throw PlatformException(code: 'broken');
      await read();
      expect(speech.speaking.value, isNull);
    });
  });

  group('writing and files', () {
    test('suggestions skip words the user has taught it', () async {
      final w = await workspace();
      const text = 'Me and Dana was home and nobody new it. We delve into it.';
      expect((await w.improve(text)).map((x) => x.find), ['Me and Dana was', 'nobody new', 'delve into']);
      w.learn('nobody new');
      w.settings.machineHints = false;
      expect((await w.improve(text)).map((x) => x.find), ['Me and Dana was']);
    });

    test('Word and PDF files are real, and Word files read back', () async {
      final blocks = blocksFromDoc([
        {'insert': 'Title'}, {'insert': '\n', 'attributes': {'header': 1}},
        {'insert': 'Bold', 'attributes': {'bold': true}}, {'insert': ' & <plain> größe\n'},
        {'insert': 'one'}, {'insert': '\n', 'attributes': {'list': 'ordered'}},
      ]);
      expect(blocks.map((b) => (b.heading, b.list)), [(1, ''), (0, ''), (0, 'ordered')]);
      final word = toWord(blocks);
      expect(ZipDecoder().decodeBytes(word).files.map((f) => f.name), contains('word/document.xml'));
      expect(readFile('a.docx', word).text, contains('Bold & <plain> größe'));
      expect(blocksFromDoc([{'insert': 'a\n'}], font: 'Georgia').single.runs.single.font, 'Georgia');
      expect(utf8.decode((await toPdf([const Block([Run('Hello')])])).sublist(0, 5)), '%PDF-');
    });

    test('files that are too big, unknown or damaged are refused', () {
      Matcher problem(String name) => throwsA(isA<FileProblem>().having((e) => e.name, 'name', name));
      expect(() => readFile('a.txt', Uint8List(fileLimit + 1)), problem('too_big'));
      expect(() => readFile('a.exe', Uint8List(3)), problem('unknown_type'));
      expect(() => readFile('a.docx', Uint8List(3)), problem('damaged'));
    });

    testWidgets('the editor opens, improves writing and keeps it', (tester) async {
      final world = await open(tester, signIn: true);
      world.w.docs.add(Doc(title: 'Note', content: [{'insert': 'I saw teh bike.\n'}]));
      await tap(tester, find.byKey(const Key('attachments')));
      await tap(tester, find.byKey(const Key('tool-editor')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tap(tester, find.byKey(const Key('improve')));
      expect(find.text('the'), findsOneWidget);
      await tap(tester, find.text('Accept'));
      expect(jsonEncode(world.w.docs.first.content), contains('I saw the bike.'));
      await tap(tester, find.byKey(const Key('closeEditor')));
      expect(find.byKey(const Key('editor')), findsNothing, reason: 'the X takes it off the board');
      await close(tester, world);
    });

    test('combine, check and review each add their own answer', () async {
      final w = await workspace();
      w.settings.watchdog = false;
      await w.send('write python code');
      final code = w.current!.messages.firstWhere((m) => m.text.contains('```'));
      await w.combine();
      await w.checkClaims();
      await w.reviewCode(code);
      expect(w.current!.messages.reversed.take(3).map((m) => m.who), ['review', 'watchdog', 'combined']);
    });
  });

  group('folders in the menu', () {
    for (final size in const [Size(360, 740), Size(1400, 950)]) {
      testWidgets('one is open at a time, and the AIs come back, ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        await menu(tester, more: false);
        final ai = find.byKey(Key('seat-${world.w.current!.seats.first.ai}'));
        final more = find.byKey(const Key('settings')), tools = find.byKey(const Key('tool-mixer'));
        void shows({bool ais = false, bool inMore = false, bool inTools = false}) {
          expect(ai, ais ? findsOneWidget : findsNothing);
          expect(more, inMore ? findsOneWidget : findsNothing);
          expect(tools, inTools ? findsOneWidget : findsNothing);
        }

        shows(ais: true);
        await tap(tester, find.byKey(const Key('more')));
        shows(inMore: true);
        await tap(tester, find.byKey(const Key('attachments')));
        shows(inTools: true);
        await tap(tester, find.byKey(const Key('attachments')));
        shows(ais: true);
        // Left alone, the folder closes. A touch in the menu starts the wait again.
        await tap(tester, find.byKey(const Key('more')));
        await tester.pump(const Duration(seconds: 20));
        // A real scroll. Ten pixels were too few for that and counted as a tap, which opened Settings and closed the menu.
        await tester.drag(more, const Offset(0, -60));
        await tester.pump(const Duration(seconds: 20));
        shows(inMore: true);
        await tester.pump(const Duration(seconds: 11));
        await tester.pumpAndSettle();
        shows(ais: true);
        // Someone at the end of the longest folder sees the AIs come back too.
        await tap(tester, find.byKey(const Key('attachments')));
        await tester.ensureVisible(find.byKey(const Key('more')));
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
        shows(ais: true);
        expect(ai.hitTestable(), findsOneWidget, reason: 'back, and in view');
        expect(tester.takeException(), isNull);
        await close(tester, world);
      });
    }
  });

  group('more than three at the table', () {
    test('everyone has one seat, the letters shrink a little, and never too much', () {
      expect(tableSeats(['a', 'b', 'c'], 3)!.near, isEmpty);
      for (var n = 1; n <= 14; n++) {
        final all = [for (var i = 0; i < n; i++) '$i'], at = tableSeats(all, 6)!;
        expect([...at.across, ...at.sides, ...at.near]..sort(), [...all]..sort());
        expect((at.across.length - at.near.length).abs(), lessThanOrEqualTo(1));
      }
      expect(tableSeats([for (var i = 0; i < 30; i++) i], 6), isNull);
      expect([for (final n in [1, 3, 4, 5, 8, 40]) seatFont(15, n).toStringAsFixed(1)], ['15.0', '15.0', '14.4', '13.8', '12.0', '12.0']);
      expect(seatFont(13, 40), 11);
    });

    for (final size in const [Size(1400, 950), Size(1920, 1080), Size(800, 1216)]) {
      for (final many in const [4, 5, 8]) {
        testWidgets('$many AIs sit around the user, ${size.width.toInt()} by ${size.height.toInt()}', (tester) async {
          final world = await open(tester, size: size, signIn: true);
          final w = world.w;
          w.current!.seats = [for (final a in everyAi.take(many)) Seat(a.id)];
          for (final language in ['en', 'de', 'el', 'ar']) {
            world.session.setLanguage(language);
            w.changed();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: language);
          }
          final table = find.descendant(of: find.byType(AiWindows), matching: find.byKey(const Key('table')));
          expect(table, findsOneWidget);
          final you = tester.getCenter(find.byKey(const Key('window-you')));
          final at = [for (final s in w.current!.seats) tester.getCenter(find.byKey(Key('window-${s.ai}')))];
          expect(at, hasLength(many));
          expect(at.where((p) => p.dy < you.dy - 20), isNotEmpty, reason: 'across');
          expect(at.where((p) => p.dy > you.dy + 20), isNotEmpty, reason: 'on the near side');
          expect(at.where((p) => p.dx < you.dx - 20), isNotEmpty);
          expect(at.where((p) => p.dx > you.dx + 20), isNotEmpty);
          expect(you.dx, closeTo(tester.getCenter(table).dx, 2), reason: 'the user is in the middle');
          await close(tester, world);
        });
      }
    }
  });

  group('tablets', () {
    for (final size in const [Size(800, 1216), Size(1280, 736), Size(1000, 760), Size(720, 1100)]) {
      testWidgets('a tablet shows the Round Table with the user in the middle, ${size.width.toInt()} by ${size.height.toInt()}', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        for (final language in ['en', 'de', 'el', 'ar']) {
          world.session.setLanguage(language);
          await tester.pumpAndSettle();
          // The menu has a line with the same name.
          expect(find.descendant(of: find.byType(AiWindows), matching: find.byKey(const Key('table'))), findsOneWidget, reason: language);
          expect(tester.takeException(), isNull, reason: language);
        }
        await close(tester, world);
      });
    }

    test('after a new install, someone who already has an account still gets a practice code', () async {
      final api = PracticeApi(MemoryStore());
      await api.sendCode('device', 'back@example.com', 'en');
      expect(api.practiceCode, isNotNull);
      expect((await api.verify('back@example.com', api.practiceCode!, 'Tablet')).status, 'active');
    });
  });

  group('Carl\'s list, built on Dec 29, 2026', () {
    test('LIST-63 LIST-64 LIST-67 one free and one paid list by region, and no AI is on both', () async {
      final w = Workspace(Vault(null, MemoryStore()), needsKeys: true);
      await w.open();
      addTearDown(w.dispose);
      for (final place in ['us', 'eu', 'sea', 'other']) {
        w.setPlace(place);
        final free = [for (final l in w.byRegion(free: true).values) for (final a in l) a.id];
        final paid = [for (final l in w.byRegion(free: false).values) for (final a in l) a.id];
        expect({...free, ...paid}, hasLength(free.length + paid.length), reason: '$place: an AI is there twice');
        final names = [for (final id in [...free, ...paid]) aiById(id).name];
        expect(names.toSet(), hasLength(names.length), reason: '$place: a name is there twice');
        expect([...free, ...paid], isNot(contains('compound')));
      }
      w.setPlace('us');
      expect(w.byRegion(free: true)[AiRegion.northAmerica]!.length, greaterThanOrEqualTo(9));
      expect(w.byRegion(free: false)[AiRegion.northAmerica]!.length, greaterThanOrEqualTo(20));
    });

    test('South America has its own AI, and a region without one does not show', () async {
      final w = Workspace(Vault(null, MemoryStore()), needsKeys: true);
      await w.open();
      addTearDown(w.dispose);
      final paid = w.byRegion(free: false);
      expect([for (final a in paid[AiRegion.southAmerica]!) a.id], ['sabia']);
      expect(keyPage(aiById('sabia')), 'https://plataforma.maritaca.ai');
      for (final empty in [AiRegion.africa, AiRegion.oceania]) {
        expect({...paid.keys, ...w.byRegion(free: true).keys}, isNot(contains(empty)));
      }
    });

    test('LIST-48 the regions run from yellow to blue', () {
      double hue(AiRegion area) => HSVColor.fromColor(Color(palette[area.color])).hue;
      final hues = [for (final area in AiRegion.values) if (area != AiRegion.own) hue(area)];
      expect({for (final area in AiRegion.values) area.color}, hasLength(AiRegion.values.length), reason: 'no two regions share a color');
      expect(hues, [...hues]..sort());
      expect(hues.first, inInclusiveRange(45, 65));
      expect(hues.last, inInclusiveRange(205, 230));
    });

    test('LIST-23 a scheduled item is done at its time, also after the app was closed', () async {
      var now = DateTime(2026, 12, 29, 20);
      final w = await workspace(clock: () => now);
      w.schedule(Scheduled(text: 'Make my plan for the day', at: DateTime(2026, 12, 30, 9), every: 'day'));
      await w.runDue();
      expect(w.search('plan for the day'), isEmpty);
      now = DateTime(2027, 1, 2, 11);
      await w.runDue();
      expect(w.current!.messages.first.text, 'Make my plan for the day');
      expect(w.current!.messages.last.isAi, isTrue);
      expect(w.scheduled.single.at, DateTime(2027, 1, 3, 9), reason: 'once for the days that were missed, then on');
      w.schedule(Scheduled(text: 'Only once', at: DateTime(2027, 1, 2, 12)));
      now = DateTime(2027, 1, 2, 12, 5);
      w.mayRun = false;
      await w.runDue();
      expect(w.scheduled, hasLength(2), reason: 'nothing goes out while nobody is signed in');
      w.mayRun = true;
      await w.runDue();
      expect(w.scheduled, hasLength(1));
    });

    test('a scheduled item repeats on the right days, is done by the chosen AI, and is never started again and again', () async {
      final friday = DateTime(2027, 1, 1, 9);
      expect(Scheduled(text: 'x', at: friday, every: 'workday').after(friday), DateTime(2027, 1, 4, 9), reason: 'no Saturday and no Sunday');
      final last = Scheduled(text: 'x', at: DateTime(2027, 1, 31, 9), every: 'month');
      last.at = last.after(DateTime(2027, 2, 1))!;
      expect(last.at, DateTime(2027, 2, 28, 9));
      expect(Scheduled.fromJson((jsonDecode(jsonEncode(last.toJson())) as Map).cast()).after(DateTime(2027, 3, 1)), DateTime(2027, 3, 31, 9), reason: 'the 31st comes back');

      var now = friday;
      final w = await workspace(clock: () => now);
      final planned = <DateTime?>[];
      w.onPlan = planned.add;
      final only = w.builtIn.last.id;
      w.schedule(Scheduled(text: 'News for me', at: DateTime(2027, 1, 1, 10), every: 'day', ai: only));
      expect(planned.last, DateTime(2027, 1, 1, 10), reason: 'the device hears when to wake the app');
      now = DateTime(2027, 1, 1, 10, 1);
      expect(await w.runDue(away: true), isTrue);
      expect(w.current!.seats.map((s) => s.ai), [only]);
      expect((w.scheduled.single.ok, w.scheduled.single.chat, planned.last), (true, w.current!.id, DateTime(2027, 1, 2, 10)));
      expect(w.doneNow.single.text, 'News for me');
      // Switched off, it waits.
      w.scheduled.single.on = false;
      w.schedule(w.scheduled.single);
      expect(planned.last, isNull);
      now = DateTime(2027, 1, 3, 11);
      expect(await w.runDue(away: true), isFalse);
      // One that was cut off twice is not started a third time. It stays on the list.
      final cut = Scheduled(text: 'Cut off', at: DateTime(2027, 1, 3, 10));
      expect([for (final n in [0, 1, 2]) (cut..tries = n).isDue(now)], [true, true, false]);
    });

    int timesAsked(Workspace w, String text) => [for (final c in w.chats) ...c.messages].where((m) => m.who == 'user' && m.text == text).length;

    test('a scheduled item starts once, also when it is called several times at once', () async {
      var now = DateTime(2027, 1, 1, 9);
      final w = await workspace(clock: () => now);
      w.schedule(Scheduled(text: 'Every day', at: DateTime(2027, 1, 1, 10), every: 'day'));
      now = DateTime(2027, 1, 1, 10, 1);
      expect(await Future.wait([for (var i = 0; i < 3; i++) w.runDue(away: true)]), [true, false, false]);
      expect((timesAsked(w, 'Every day'), w.scheduled.single.tries, w.scheduled.single.at), (1, 0, DateTime(2027, 1, 2, 10)));
      final once = Scheduled(text: 'Just once', at: DateTime(2027, 1, 1, 10, 1));
      w.schedule(once);
      // By the clock and by hand in the same moment.
      expect(await Future.wait([w.runDue(away: true), w.runDue(only: once)]), [true, false]);
      expect((timesAsked(w, 'Just once'), w.scheduled.length), (1, 1));
      // The user asks something while it is being written down. Then it waits, and loses no try.
      final later = Scheduled(text: 'After the user', at: DateTime(2027, 1, 1, 10, 1));
      w.schedule(later);
      final due = w.runDue(away: true), mine = w.send('My own question');
      expect(await due, isFalse);
      await mine;
      expect((timesAsked(w, 'After the user'), later.tries, later.at), (0, 0, DateTime(2027, 1, 1, 10, 1)));
      expect(await w.runDue(away: true), isTrue);
      expect(timesAsked(w, 'After the user'), 1);
      expect(w.search('My own question').single.messages.any((m) => m.text == 'After the user'), isFalse, reason: 'it has a chat of its own');
    });

    test('no AI is asked before the start is really written down, and an answer that was not saved is never called ready', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      var now = DateTime(2027, 1, 1, 10, 1);
      final v = _FullVault(File('${folder.path}/w'), MemoryStore());
      final w = await workspace(vault: v, clock: () => now);
      final x = Scheduled(text: 'Every day', at: DateTime(2027, 1, 1, 10), every: 'day');
      w.schedule(x);
      v.full = true;
      expect(await w.runDue(away: true), isFalse);
      expect((timesAsked(w, 'Every day'), x.tries, x.at), (0, 0, DateTime(2027, 1, 1, 10)), reason: 'nobody was asked, and it keeps its try');
      final tried = v.tried;
      expect(await w.runDue(away: true), isFalse);
      expect(v.tried, tried, reason: 'it does not try again every few seconds');
      now = DateTime(2027, 1, 1, 10, 10);
      v.full = false;
      expect(await w.runDue(away: true), isTrue);
      expect(timesAsked(w, 'Every day'), 1);
      // What the phone hears.
      final t = lookupAppLocalizations(const Locale('en'));
      final done = [...w.doneNow];
      v.full = true;
      expect(await w.save(), isFalse);
      final lost = awayReport(t, w, done, saved: false), fine = awayReport(t, w, done, saved: true);
      expect([fine['state'], fine['title']], ['saved', t.schedReady]);
      expect([lost['state'], lost['title']], ['unsaved', t.schedFailed]);
      w.cutShort();
      final cut = awayReport(t, w, done, saved: true);
      expect([cut['state'], cut['title']], ['stopped', null]);
      expect(await w.settle(), isFalse, reason: 'the last save failed, and it says so');
    });

    test('the notice names exactly what was saved, waits for what is still going on, and never crosses over to another person', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w'), now = DateTime(2027, 1, 1, 10, 1);
      final w = Workspace(Vault(file, store), practice: true, clock: () => now, practicePause: const Duration(milliseconds: 15));
      addTearDown(w.dispose);
      await w.open();
      await w.openFor('a@example.com');
      w.schedule(Scheduled(text: 'Started by the clock', at: DateTime(2027, 1, 1, 10), every: 'day'));
      // The clock of the app has begun it by the time the phone asks.
      final clock = w.runDue(away: true);
      final report = await w.finishDue(away: true);
      expect(await clock, isTrue);
      expect([for (final x in report.done) x.text], ['Started by the clock'], reason: 'it waited until that was over');
      expect(report.saved, isTrue);
      final written = await workspace(vault: Vault(file, store), clock: () => now);
      await written.openFor('a@example.com');
      expect((timesAsked(written, 'Started by the clock'), written.scheduled.single.ok, written.scheduled.single.tries), (1, true, 0), reason: 'what is called done is in the file');
      expect((await w.finishDue(away: true)).done, isEmpty, reason: 'each one is named once');
      // Done for one person, and another one signs in before the phone asks.
      w.schedule(Scheduled(text: 'Secret of a', at: DateTime(2027, 1, 1, 10)));
      expect(await w.runDue(away: true), isTrue);
      expect(w.doneNow, hasLength(1));
      // Changed afterwards, the notice still says what was really done.
      w.schedule(Scheduled(text: 'First words', at: DateTime(2027, 1, 1, 10), every: 'day'));
      expect(await w.runDue(away: true), isTrue);
      w.scheduled.firstWhere((x) => x.text == 'First words').text = 'Other words';
      expect([for (final x in w.doneNow) x.text], ['Secret of a', 'First words']);
      await w.openFor('b@example.com');
      expect(w.doneNow, isEmpty);
      expect((await w.finishDue(away: true)).done, isEmpty);
      // The same while it is still going on.
      await w.openFor('a@example.com');
      w.schedule(Scheduled(text: 'Another secret of a', at: DateTime(2027, 1, 1, 10)));
      final asking = w.finishDue(away: true);
      while (!w.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await w.openFor('b@example.com');
      expect((await asking).done, isEmpty);
      expect(timesAsked(w, 'Another secret of a'), 0);
      // Nobody is signed in: the words of the last person stay in the app.
      w.doneNow.add(Scheduled(text: 'x', at: now)..last = now);
      w.mayRun = false;
      expect((await w.finishDue(away: true)).done, isEmpty);
    });

    test('no other AI does what the chosen one was asked to do, and a prepared chat stays as it is', () async {
      final now = DateTime(2027, 1, 1, 10, 1);
      final w = await workspace(clock: () => now);
      expect(w.usable('claude'), isFalse);
      final ready = w.current!;
      final seats = ready.seats.map((s) => s.ai).toList(), chats = w.chats.length;
      final daily = Scheduled(text: 'Only for Claude', at: DateTime(2027, 1, 1, 10), every: 'day', ai: 'claude');
      w.schedule(daily);
      expect(await w.runDue(away: true), isTrue);
      expect((timesAsked(w, 'Only for Claude'), w.chats.length), (0, chats), reason: 'nobody was asked');
      expect((daily.ok, daily.noAi, daily.chat, daily.last, daily.at), (false, true, null, now, DateTime(2027, 1, 2, 10)));
      expect((w.doneNow.single.text, w.doneNow.single.noAi), ('Only for Claude', true), reason: 'the notice says that it was not done');
      expect(Scheduled.fromJson((jsonDecode(jsonEncode(daily.toJson())) as Map).cast()).noAi, isTrue);
      final once = Scheduled(text: 'Once for Claude', at: DateTime(2027, 1, 1, 10), ai: 'claude');
      w.schedule(once);
      expect(await w.runDue(away: true), isTrue);
      expect((w.scheduled.contains(once), once.isDue(now), once.noAi), (true, false, true), reason: 'it stays on the list, and is not tried over and over');
      // One that can be done does not touch the empty chat that the user has prepared.
      w.schedule(Scheduled(text: 'For one', at: DateTime(2027, 1, 1, 10), ai: w.builtIn.last.id));
      expect(await w.runDue(away: true), isTrue);
      expect([ready.messages, ready.seats.map((s) => s.ai).toList()], [isEmpty, seats]);
      expect(timesAsked(w, 'For one'), 1);
    });

    test('the copy without a screen stops when the app opens, writes everything, and the work is done again', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/w'), now = DateTime(2027, 1, 1, 10, 1);
      final away = Workspace(Vault(file, store), practice: true, clock: () => now, practicePause: const Duration(milliseconds: 40));
      addTearDown(away.dispose);
      await away.open();
      away.schedule(Scheduled(text: 'Cut off', at: DateTime(2027, 1, 1, 10), every: 'day'));
      final run = away.runDue(away: true);
      while (!away.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      away.cutShort();
      expect(await run, isTrue);
      expect(timesAsked(away, 'Cut off'), 0, reason: 'half an answer is no answer');
      expect((away.scheduled.single.tries, away.scheduled.single.last, away.nextPlanned), (1, null, now));
      expect(await away.runDue(away: true), isFalse, reason: 'it begins nothing new');
      await away.settle();
      final written = await file.readAsBytes();
      // Whatever still happens in that copy, nothing of it reaches the file.
      away.schedule(Scheduled(text: 'Too late', at: DateTime(2027, 1, 5, 10)));
      await away.save();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(await file.readAsBytes(), written);
      final app = await workspace(vault: Vault(file, store), clock: () => now);
      expect(app.scheduled.single.text, 'Cut off');
      expect(await app.runDue(away: true), isTrue);
      expect((timesAsked(app, 'Cut off'), app.scheduled.single.tries, app.scheduled.single.ok), (1, 0, true));
    });

    testWidgets('the app names a photo that is missing before it makes a backup, and an AI that was not ready', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w;
      w.settings.lockBackups = false;
      // Its contents were kept on the device and are not there any more.
      w.current!.messages.add(Message(who: 'user', name: '', text: 'my shop', files: [Attachment.fromJson({'id': 'x1', 'name': 'door.png', 'mime': 'image/png', 'bytes': '', 'size': 12, 'mark': 'm', 'text': null})]));
      w.scheduled = [Scheduled(text: 'News', at: DateTime(2027, 1, 5, 10), every: 'day', ai: 'claude')..last = DateTime(2027, 1, 4, 10)..ok = false..noAi = true];
      w.changed();
      await tester.pumpAndSettle();
      unawaited(makeBackup(tester.element(find.byKey(const Key('message'))), w));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('yes')));
      // The name stands in the chat and beside it too, so the question itself is looked for.
      final question = find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('be read on this device: door.png'));
      expect(question, findsOneWidget);
      expect(find.text('Save without them'), findsOneWidget);
      await tap(tester, find.text('Cancel').last);
      expect(question, findsNothing);
      expect(w.settings.backupFingerprint, isEmpty, reason: 'nothing counts as a backup');
      await menu(tester, more: false);
      await tap(tester, find.byKey(const Key('scheduled')));
      expect(find.textContaining('No other AI took its place'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('the form for a scheduled item has what, when, how often and who', (tester) async {
      final world = await open(tester, signIn: true);
      await menu(tester, more: false);
      await tap(tester, find.byKey(const Key('scheduled')));
      await tester.enterText(find.byKey(const Key('schedWhat')), 'Plan my week');
      await tap(tester, find.byKey(const Key('every-workday')));
      await tap(tester, find.byKey(const Key('schedAdd')));
      final x = world.w.scheduled.single;
      expect((x.text, x.every, x.ai), ('Plan my week', 'workday', ''));
      await tap(tester, find.byKey(Key('schedEdit-${x.id}')));
      await tester.enterText(find.byKey(const Key('schedWhat')), 'Plan my month');
      await tap(tester, find.byKey(const Key('every-month')));
      await tap(tester, find.byKey(const Key('schedAdd')));
      expect(world.w.scheduled, hasLength(1), reason: 'a change is no second one');
      expect((x.text, x.every), ('Plan my month', 'month'));
      await tap(tester, find.byKey(Key('schedDelete-${x.id}')));
      expect(world.w.scheduled, isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('several things can be picked in the Library and deleted, and the app asks first', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w, c = w.current!;
      c.title = 'Shop';
      c.messages.add(Message(who: 'user', name: '', text: 'two files', files: [
        for (final n in ['a', 'b']) Attachment(name: '$n.pdf', mime: 'application/pdf', bytes: Uint8List(2000)),
      ]));
      w.changed();
      await menu(tester, more: false);
      await tap(tester, find.byKey(const Key('gallery')));
      expect(tester.widget<Text>(find.byKey(const Key('roomUsed'))).data, contains(sizeWords(4000)));
      await tap(tester, find.byKey(const Key('galleryPart-files')));
      await tap(tester, find.byKey(const Key('librarySelect')));
      await tap(tester, find.byKey(const Key('tick-a.pdf')));
      await tap(tester, find.byKey(const Key('libraryDelete')));
      expect(c.messages.single.files, hasLength(2), reason: 'it asks first');
      await tap(tester, find.byKey(const Key('yes')));
      expect([for (final f in c.messages.single.files) f.name], ['b.pdf']);
      expect(w.chats, contains(c), reason: 'the chat stays');
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('a picture that is used in two chats goes from one of them, or from both when the user says so', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w;
      final photo = Attachment(name: 'a.pdf', mime: 'application/pdf', bytes: Uint8List(2000));
      Chat chat(String title, DateTime time) => Chat(title: title, seats: [Seat('gpt-oss')], lead: 'gpt-oss', messages: [Message(who: 'user', name: '', text: title, time: time, files: [photo])]);
      final old = chat('Old', DateTime(2026, 12, 1)), fresh = chat('New', DateTime(2026, 12, 20));
      w.chats.addAll([old, fresh]);
      w.projects.add(Project(name: 'Shop', files: [photo]));
      w.changed();
      await menu(tester, more: false);
      await tap(tester, find.byKey(const Key('gallery')));
      Future<void> pick() async {
        await tap(tester, find.byKey(const Key('galleryPart-files')));
        await tap(tester, find.byKey(const Key('librarySelect')));
        await tap(tester, find.byKey(const Key('tick-a.pdf')).first);
        await tap(tester, find.byKey(const Key('libraryDelete')));
      }

      int at(Chat c) => c.messages.single.files.length;
      await pick();
      expect(find.textContaining('also used in other chats or projects'), findsOneWidget);
      await tap(tester, find.text('Cancel').last);
      expect([at(old), at(fresh), w.projects.single.files.length], [1, 1, 1]);
      await tap(tester, find.byKey(const Key('libraryDelete')));
      await tap(tester, find.byKey(const Key('onlyHere')));
      expect([at(old), at(fresh), w.projects.single.files.length], [1, 0, 1], reason: 'only the place that was picked');
      await pick();
      await tap(tester, find.byKey(const Key('everyCopy')));
      expect([at(old), at(fresh), w.projects.single.files.length], [0, 0, 0]);
      expect(w.chats, containsAll([old, fresh]), reason: 'the chats stay');
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('a month with many photos opens only those near the screen', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w;
      final asked = <String>{};
      final dot = base64Decode('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7');
      w.current!.messages.add(Message(who: 'user', name: '', text: 'many', files: [
        for (var i = 0; i < 300; i++)
          Attachment(id: 'p$i', name: 'p$i.gif', mime: 'image/gif', bytes: dot)
            ..keptBy((id, _) async {
              asked.add(id);
              return dot;
            }),
      ]));
      w.changed();
      await menu(tester, more: false);
      await tap(tester, find.byKey(const Key('gallery')));
      expect(find.descendant(of: find.byType(Dialog), matching: find.byType(PictureOf, skipOffstage: false), skipOffstage: false), findsNWidgets(300));
      expect(asked, isNotEmpty);
      expect(asked.length, lessThan(60), reason: 'two or three screens, and not the whole month');
      final seen = {...asked};
      final list = find.descendant(of: find.byType(Dialog), matching: find.byType(Scrollable)).first;
      tester.state<ScrollableState>(list).position.jumpTo(9000);
      await tester.pumpAndSettle();
      expect(asked.difference(seen), isNotEmpty, reason: 'those that come near are fetched then');
      expect(find.descendant(of: find.byType(Dialog), matching: find.byType(Image, skipOffstage: false), skipOffstage: false).evaluate().length, lessThan(70), reason: 'those far away have left the memory');
      expect(asked.length, lessThan(150));
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('scrolling through many photos again and again does not fill the store of opened pictures', (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      final (bytes, count) = (cache.maximumSizeBytes, cache.maximumSize);
      addTearDown(() => cache
        ..clear()
        ..maximumSizeBytes = bytes
        ..maximumSize = count);
      boundPictures();
      expect((cache.maximumSizeBytes, cache.maximumSize), (48 << 20, 200));
      cache.clear();
      final dot = base64Decode('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7');
      final photos = [
        for (var i = 0; i < 400; i++)
          // Each one in bytes of its own, as they come from the device.
          Attachment(id: 'p$i', name: 'p$i.gif', mime: 'image/gif', bytes: dot)..keptBy((_, _) async => Uint8List.fromList(dot)),
      ];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Wrap(children: [for (final f in photos) PictureOf(f, width: 200, height: 160, cacheWidth: 20, damaged: const Text('damaged'))]),
          ),
        ),
      ));
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      var most = 0, shown = 0;
      for (var round = 0; round < 3; round++) {
        for (var at = 0.0; at <= scroll.maxScrollExtent; at += 500) {
          scroll.jumpTo(round.isEven ? at : scroll.maxScrollExtent - at);
          await tester.pump();
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3)));
          await tester.pump();
          final held = cache.currentSize + cache.pendingImageCount;
          if (held > most) most = held;
          if (cache.liveImageCount > shown) shown = cache.liveImageCount;
        }
      }
      expect(most, greaterThan(0), reason: 'the pictures really were opened');
      expect(most, lessThan(80), reason: 'those far away are let go, and not kept until the store is full');
      expect(shown, lessThan(80));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(cache.currentSize + cache.pendingImageCount, 0, reason: 'nothing stays when the page is closed');
    });

    test('a Word form is a PDF in the file of a month too', () async {
      final form = Attachment(name: 'Order.docx', mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', bytes: Uint8List.fromList([80, 75, 3, 4]), text: 'Name:\nDate:');
      final zip = ZipDecoder().decodeBytes(await zipLibrary([form, Attachment(name: 'n.txt', mime: 'text/plain', bytes: Uint8List(0), text: 'words')], const [], untitled: 'x'));
      expect([for (final f in zip) if (f.isFile) f.name], containsAll(['Files/Order.pdf', 'Files/n.txt']));
      expect([for (final f in zip) f.name].where((n) => n.contains('docx')), isEmpty);
      expect(String.fromCharCodes((zip.findFile('Files/Order.pdf')!.content as List<int>).take(5)), '%PDF-');
    });

    testWidgets('More about pass keys opens the built-in Help when the website does not answer', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: const Scaffold(body: Text('home')),
      ));
      final asked = <String>[];
      for (final down in <http.Client Function()>[
        () => MockClient((r) async => throw http.ClientException('no internet')),
        () => MockClient((r) async {
              asked.add('${r.method} ${r.url}');
              return http.Response('', 503);
            }),
      ]) {
        unawaited(showPassKeys(tester.element(find.text('home')), site: 'https://site.test', client: down));
        await tester.pumpAndSettle();
        expect(find.textContaining('that AI can take a seat at your table'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(asked, ['HEAD https://site.test/keys.html']);
      expect(await answers('https://site.test/keys.html', client: () => MockClient((_) async => http.Response('', 200))), isTrue);
    });

    testWidgets('the menu shows the newest chats, and the user can put one under a heading of his own', (tester) async {
      final world = await open(tester, signIn: true);
      final w = world.w;
      for (var i = 0; i < 14; i++) {
        w.newChat();
        w.current!
          ..title = 'Chat $i'
          ..messages.add(Message(who: 'user', name: '', text: 'words $i'));
      }
      w.chats.last.section = 'Work';
      // Old ones without a word at the table: one with a private conversation only, and one with just a name.
      w.chats.addAll([
        Chat(title: 'Only private', seats: [Seat('gpt-oss')], lead: 'gpt-oss', privates: {'gpt-oss': [Message(who: 'user', name: '', text: 'between us')]}),
        Chat(title: 'Only a name', seats: [Seat('gpt-oss')], lead: 'gpt-oss'),
        Chat(title: 'Goes away', seats: [Seat('gpt-oss')], lead: 'gpt-oss', temporary: true),
      ]);
      w.projects.addAll([Project(name: 'My shop'), Project(name: 'Garden')]);
      w.changed();
      await tester.pumpAndSettle();
      await menu(tester, more: false);
      // The menu builds only what is near, so it has to be scrolled there.
      final list = find.ancestor(of: find.byKey(const Key('newChat')), matching: find.byType(Scrollable)).first;
      final bar = tester.widget<Scrollable>(list).controller;
      Future<void> to(Finder what, {double by = 150}) => tester.scrollUntilVisible(what, by, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.controller == bar));
      await to(find.text('Work'));
      await to(find.text('Goes away'));
      await to(find.byKey(const Key('allChats')));
      expect(Chat.fromJson((jsonDecode(jsonEncode(w.chats.singleWhere((c) => c.section.isNotEmpty).toJson())) as Map).cast()).section, 'Work');
      await to(find.byKey(Key('project-${w.projects.first.id}')), by: -150);
      await tap(tester, find.byKey(Key('project-${w.projects.first.id}')));
      Finder inside(String name) => find.descendant(of: find.byType(Dialog), matching: find.text(name));
      expect(inside('My shop'), findsOneWidget);
      expect(inside('Garden'), findsNothing, reason: 'only this project opens');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Show all really shows all. The temporary one is not kept, so it stays in the menu.
      await to(find.byKey(const Key('allChats')));
      await tap(tester, find.byKey(const Key('allChats')));
      for (final c in w.chats.where((c) => !c.temporary && c.title.isNotEmpty)) {
        expect(find.descendant(of: find.byType(Dialog), matching: find.text(c.title), skipOffstage: false), findsOneWidget, reason: c.title);
      }
      expect(inside('Goes away'), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    test('the Library is sorted by year, month and day, newest first', () {
      final sorted = byMonth([(DateTime(2027, 1, 2), 'a'), (DateTime(2027, 1, 1), 'b'), (DateTime(2026, 12, 31, 9), 'c'), (DateTime(2026, 12, 31, 8), 'd')]);
      expect([for (final (year, _) in sorted) year], [2027, 2026], reason: 'a new year begins by itself');
      expect([for (final (_, days) in sorted.first.$2) for (final (day, list) in days) (day.day, list.join())], [(2, 'a'), (1, 'b')]);
      expect(sorted.last.$2.single.$2.single.$2, ['c', 'd']);
    });

    testWidgets('LIST-24 personal finances add up, and no AI gets them', (tester) async {
      expect([for (final x in ['12.50', '12,5', '1,234.50', '1.234,50', '1,234', 'x', '0']) centsFrom(x)], [1250, 1250, 123450, 123450, 123400, null, null]);
      final world = await open(tester, signIn: true);
      await tap(tester, find.byKey(const Key('more')));
      await tap(tester, find.byKey(const Key('finances')));
      Future<void> enter(String kind, String amount, String what) async {
        await tap(tester, find.byKey(Key(kind)));
        await tester.enterText(find.byKey(const Key('finAmount')), amount);
        await tester.enterText(find.byKey(const Key('finWhat')), what);
        await tester.pump();
        await tap(tester, find.byKey(const Key('finAdd')));
      }

      await enter('finIn', '2000', 'Pay day');
      await enter('finOut', '49.90', 'Phone bill');
      expect(world.w.leftThisMonth, 195010);
      expect(find.text('1,950.10'), findsOneWidget);
      await tester.tap(find.byTooltip('Close').last);
      await tester.pumpAndSettle();
      await close(tester, world);
    });

    test('LIST-81 the AI that takes a place knows the whole conversation, and the text stays with the AI and the table', () async {
      final sent = <String>[];
      final w = await workspace(client: () => MockClient.streaming((r, b) async {
            if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode('{"data":[{"id":"claude-haiku-5-5"}]}')), 200);
            final body = await b.bytesToString();
            sent.add('${r.url.host} $body');
            final text = body.contains('You check a chat for safety') ? '{"level":"green","category":"none"}' : 'I have read it all.';
            return sse([{'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': text}}]);
          }));
      await w.addKey('claude', 'k');
      w.settings.watchdog = false;
      final c = w.current!
        ..seats = [Seat('perplexity'), Seat('chatgpt'), Seat('gemini', job: 'Check the numbers')]
        ..lead = 'gemini';
      c.messages.addAll([
        Message(who: 'user', name: '', text: 'Where do we open the bakery?'),
        Message(who: 'perplexity', name: 'Perplexity', text: 'Perplexity found Maple Street.'),
        Message(who: 'chatgpt', name: 'ChatGPT', text: 'ChatGPT likes River Road.'),
        Message(who: 'gemini', name: 'Gemini', text: 'Gemini counted 4,217 people a day.'),
      ]);
      w.replaceAi(c, 'gemini', 'claude');
      expect([for (final x in c.seats) x.ai], ['perplexity', 'chatgpt', 'claude']);
      expect(c.seats.last.job, 'Check the numbers');
      // The text of the AI that left stays, with its own name, at its own place in the conversation.
      final old = c.messages.singleWhere((m) => m.who == 'gemini');
      expect((old.name, old.text), ('Gemini', 'Gemini counted 4,217 people a day.'));
      await w.send('What do we know so far?', to: 'claude');
      final got = sent.lastWhere((x) => x.contains("Write Claude's next message") || x.contains("Write Claude\\'s next message"));
      expect(got, startsWith('api.anthropic.com'));
      for (final words in ['User: Where do we open the bakery?', 'Perplexity: Perplexity found Maple Street.', 'ChatGPT: ChatGPT likes River Road.', 'Gemini: Gemini counted 4,217 people a day.']) {
        expect(got, contains(words), reason: 'the new AI has to know this');
      }
      // The same after the app was closed.
      final back = Chat.fromJson((jsonDecode(jsonEncode(c.toJson())) as Map).cast());
      expect(back.messages.singleWhere((m) => m.who == 'gemini').text, old.text);
      expect(back.seats.last.ai, 'claude');
    });

    test('LIST-21 every AI has a face', () {
      for (final a in everyAi) {
        expect(File('assets/faces/${a.id}.png').existsSync(), isTrue, reason: a.id);
      }
    });

    test('LIST-28 the device decides how many AIs fit at the table, and the plan does not', () async {
      int seats(int? gb, {int processors = 8, bool android = false, bool chromebook = false}) =>
          TableSize(gigabytes: gb, processors: processors, android: android, chromebook: chromebook).seats;
      expect([seats(3, android: true), seats(4, android: true), seats(12, android: true)], [3, 4, 4], reason: 'never more than four on Android');
      expect([seats(4), seats(8), seats(16)], [4, 8, 16], reason: 'a laptop goes by its memory');
      expect(seats(16, processors: 4), 8, reason: 'and by its processor');
      expect(seats(8, android: true, chromebook: true), 8, reason: 'a Chromebook counts as a computer');
      expect([seats(null), seats(null, android: true)], [8, 4]);
      bool runs(int? gb, [int processors = 8]) => TableSize(gigabytes: gb, processors: processors).canRun;
      expect([runs(2), runs(3), runs(null)], [false, true, true]);
      expect([runs(8, 1), runs(null, 1), runs(8, 2)], [false, false, true], reason: 'one core only seats two, so the app can\'t run there');
      expect(seats(8, processors: 2), 4);
      expect([for (final b in [1900000000, 2900000000, 3900000000, 8250000000, 0, null]) TableSize.gigabytesOf(b)], [2, 3, 4, 8, null, null]);
      for (final paid in [false, true]) {
        final w = await workspace();
        w
          ..paid = paid
          ..seatLimit = 4;
        final c = w.current!;
        for (final a in w.builtIn) {
          if (!c.seats.any((s) => s.ai == a.id)) w.toggleAi(c, a.id);
        }
        expect(c.seats, hasLength(min(4, w.builtIn.length)));
        // A bigger table from a computer does not come back on a phone.
        w.settings.team = ['gpt-oss', 'gemini-flash', 'mistral-small'];
        w.seatLimit = 2;
        await w.send('hello');
        expect(w.newChat().seats.length, lessThanOrEqualTo(2));
      }
      expect((await TableSize.read()).seats, greaterThanOrEqualTo(3), reason: 'read from this computer itself');
    });

    test('a chat from a larger device keeps to the places on this one, when it is opened and when it comes from a backup', () async {
      final big = await workspace();
      final c = big.current!..title = 'Big';
      c.seats = [for (final a in everyAi.take(7)) Seat(a.id)];
      c.lead = c.seats.last.ai;
      c.messages.add(Message(who: c.seats[5].ai, name: 'Six', text: 'I was here'));
      final small = await workspace();
      small.seatLimit = 4;
      await small.restoreBackup(await big.backup(null), '');
      final here = small.chats.firstWhere((x) => x.title == 'Big');
      expect(here.seats, hasLength(4));
      expect(here.seats.map((s) => s.ai), contains(c.lead), reason: 'the one that leads stays');
      expect(here.messages.first.text, 'I was here');
      expect(here.messages.where((m) => m.who == 'notice' && m.problem == 'left'), hasLength(3));

      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore(), file = File('${folder.path}/work');
      final first = await workspace(vault: Vault(file, store));
      first.current!
        ..seats = [for (final a in everyAi.take(7)) Seat(a.id)]
        ..messages.add(Message(who: 'user', name: 'You', text: 'Hi'));
      await first.save();
      final again = Workspace(Vault(file, store), practice: true, practicePause: Duration.zero)..seatLimit = 4;
      addTearDown(again.dispose);
      await again.open();
      expect(again.current!.seats, hasLength(4));
    });

    testWidgets('a device with too little memory says so', (tester) async {
      await tester.pumpWidget(const TooSmallApp());
      await tester.pumpAndSettle();
      expect(find.textContaining('at least 3 GB'), findsOneWidget);
    });

    test('LIST-36 the AIs still know a file from earlier in the chat', () async {
      final sent = <String>[];
      final w = await workspace(client: () => MockClient.streaming((r, b) async {
            if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode('{"data":[{"id":"claude-haiku-5-5"}]}')), 200);
            final words = await b.bytesToString();
            sent.add(words);
            final text = words.contains('You check a chat') ? '{"level":"green","category":"none"}' : 'Hello';
            return http.StreamedResponse(Stream.value(utf8.encode('data: ${jsonEncode({'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': text}})}\n\n')), 200);
          }));
      await w.addKey('claude', 'k');
      w.settings.watchdog = false;
      w.current!.seats = [Seat('claude')];
      w.current!.lead = 'claude';
      await w.send('Read this', files: [readFile('plan.txt', Uint8List.fromList(utf8.encode('The door is green.')))]);
      sent.clear();
      await w.send('What color is the door?');
      expect(sent.where((s) => s.contains('The door is green.')), isNotEmpty);
      final big = [Message(who: 'user', name: '', files: [for (var i = 0; i < 9; i++) readFile('$i.txt', Uint8List.fromList(utf8.encode('a')))]), Message(who: 'user', name: '', text: 'x')];
      expect(w.earlierFiles(big, big.last, 'claude'), hasLength(5), reason: 'not without end');
    });

    test('LIST-27 another person on the same device never sees the chats', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final store = MemoryStore();
      final file = File('${folder.path}/w');
      final w = await workspace(vault: Vault(file, store));
      await w.send('my secret garden');
      await w.openFor('carl@example.com');
      expect(w.search('secret garden'), hasLength(1), reason: 'the first one keeps what was there');
      await w.save();
      final other = w.openFor('someone@example.com');
      expect(w.ready, isFalse, reason: 'not even for a moment');
      await other;
      expect(w.ready, isTrue);
      expect(w.search('secret garden'), isEmpty);
      await w.send('the second person');
      await w.save();
      await w.openFor('Carl@example.com');
      expect(w.search('secret garden'), hasLength(1));
      expect(w.search('second person'), isEmpty);
      // The same after the app was closed.
      final again = await workspace(vault: Vault(file, store));
      await again.openFor('someone@example.com');
      expect(again.search('second person'), hasLength(1));
      expect(again.search('secret garden'), isEmpty);
    });

    testWidgets('F26 a new chat after a long one opens at its start, without an error', (tester) async {
      final world = await open(tester, signIn: true);
      final long = world.w.current!;
      for (var i = 0; i < 120; i++) {
        long.messages.add(Message(who: i.isEven ? 'user' : 'gpt-oss', name: 'GPT-OSS', text: 'number $i end'));
      }
      world.w.changed();
      await tester.pumpAndSettle();
      expect(find.textContaining('number 119 end', findRichText: true), findsWidgets);
      world.w.newChat();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(world.w.current, isNot(long));
      expect(find.textContaining('number 119 end', findRichText: true), findsNothing);
      await say(tester, world, 'hello again');
      expect(find.textContaining('hello again', findRichText: true), findsWidgets);
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('LIST-37 a very long chat draws only its newest messages', (tester) async {
      final world = await open(tester, signIn: true);
      final c = world.w.current!;
      for (var i = 0; i < 300; i++) {
        c.messages.add(Message(who: i.isEven ? 'user' : 'gpt-oss', name: 'GPT-OSS', text: 'number $i end'));
      }
      world.w.changed();
      await tester.pumpAndSettle();
      expect(find.textContaining('number 299 end', findRichText: true), findsWidgets);
      expect(find.textContaining('number 200 end', findRichText: true), findsNothing);
      await close(tester, world);
    });

    testWidgets('LIST-51 LIST-69 a download has the cover, and a chat keeps the colors', (tester) async {
      late List<Block> cover;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: Builder(builder: (context) {
          cover = legalCover(context);
          return const SizedBox();
        }),
      ));
      expect(blocksToText(cover), allOf(contains('You are responsible for what you create'), contains('B² and CollabRater are not responsible')));
      final blocks = blocksFromMessages('Shop', [Message(who: 'claude', name: 'Claude', text: 'Hello')], 'You', (m) => m.name, fillOf: (_) => 0xF97D14);
      final word = utf8.decode(ZipDecoder().decodeBytes(toWord([...blocks, ...cover])).findFile('word/document.xml')!.content);
      expect(word, contains('F97D14'));
      expect(utf8.decode((await tester.runAsync(() => toPdf(blocks)))!.sublist(0, 5)), '%PDF-');
    });

    testWidgets('the inbox says why it cannot be read, and keeps no password that does not work', (tester) async {
      final kept = <MailAccount?>[], asked = <String>[];
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: Scaffold(
          body: InboxTool(
            account: null,
            onAccount: kept.add,
            onRenewed: (_) {},
            onUse: (_) {},
            onReply: (_, _) {},
            onClose: () {},
            line: (server) async {
              asked.add(server);
              throw const SocketException('no internet');
            },
          ),
        ),
      ));
      final t = T.of(tester.element(find.byType(InboxTool)));
      Future<void> connect(String address) async {
        await tester.enterText(find.byKey(const Key('mailAddress')), address);
        await tester.enterText(find.byKey(const Key('mailPassword')), 'abcdefghijklmnop');
        await tester.ensureVisible(find.byKey(const Key('mailConnect')));
        await tester.tap(find.byKey(const Key('mailConnect')));
        await tester.pumpAndSettle();
      }

      await connect('me@hotmail.com');
      expect(find.text(t.mailMicrosoft), findsOneWidget);
      expect(asked, isEmpty);
      await connect('me@example.com');
      expect(asked, ['imap.example.com']);
      expect(find.text(t.mailOffline), findsOneWidget);
      expect(kept, isEmpty);
    });
  });

  group('the field with every AI', () {
    // Each company's own address answers, the way it did when it was tried for real.
    const company = routerClient;

    testWidgets('a key that comes in after its page was closed, or for a bot, is saved and changes nothing at the table', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Completer<void>? gate;
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, makeClient: () => company([], wait: () async => await gate?.future), practicePause: Duration.zero);
      await w.open();
      w.settings
        ..paymentNoticeSeen = true
        ..setUp = true;
      await w.addKey('gpt-oss', 'groq-key');
      w.current!.seats = [Seat('gpt-oss')];
      final chat = w.current!;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: const Scaffold(body: Text('home')),
      ));
      Future<void> begin({bool stay = false}) async {
        gate = Completer<void>();
        unawaited(showKeys(tester.element(find.text('home')), w, only: 'nemotron', stay: stay));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('key-nemotron')), 'router-key');
        await tap(tester, find.byKey(const Key('test-nemotron')));
        expect(w.hasKey('nemotron'), isFalse, reason: 'the company has not answered yet');
      }

      // The page is closed while the company is still thinking.
      await begin();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      gate!.complete();
      await online(tester);
      expect(w.hasKey('nemotron'), isTrue);
      expect(chat.seats.map((s) => s.ai), ['gpt-oss']);
      // A key for a bot.
      w.removeKey('nemotron');
      await begin(stay: true);
      gate!.complete();
      await online(tester);
      expect(w.hasKey('nemotron'), isTrue);
      expect(chat.seats.map((s) => s.ai), ['gpt-oss']);
      expect(find.textContaining('the table is full'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Another chat is open by the time the answer comes.
      w.removeKey('nemotron');
      await begin();
      final other = w.newChat(fresh: true), there = [for (final s in other.seats) s.ai];
      gate!.complete();
      await online(tester);
      expect(w.hasKey('nemotron'), isTrue);
      expect([[for (final s in chat.seats) s.ai], [for (final s in other.seats) s.ai]], [['gpt-oss'], there]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      w.dispose();
    });

    test('a key that one person is adding never ends up with the next person on this device', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final gate = Completer<void>();
      final w = Workspace(Vault(File('${folder.path}/w'), MemoryStore()), practice: true, needsKeys: true, makeClient: () => company([], wait: () => gate.future), practicePause: Duration.zero);
      addTearDown(w.dispose);
      await w.open();
      await w.openFor('a@example.com');
      await w.save();
      final refused = expectLater(w.addKey('nemotron', 'key-of-a'), throwsA(isA<AiProblem>()));
      await w.openFor('b@example.com');
      gate.complete();
      await refused;
      expect(w.hasKey('nemotron'), isFalse);
      await w.openFor('a@example.com');
      expect(w.hasKey('nemotron'), isFalse, reason: 'it was not finished, so it has to be pasted again');
    });

    testWidgets('an AI joins the table with its key, and one key opens the others of that company', (tester) async {
      final asked = <String>[];
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, makeClient: () => company(asked), practicePause: Duration.zero);
      await w.open();
      w.settings
        ..paymentNoticeSeen = true
        ..setUp = true;
      // A small device, so the table is full with three.
      w.seatLimit = 3;
      await w.addKey('gpt-oss', 'groq-key');
      w.current!.seats = [Seat('gpt-oss')];
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => showPicker(context, w), child: const Text('field')))),
      ));
      await tap(tester, find.text('field'));
      expect(find.byKey(const Key('field')), findsOneWidget);
      expect(find.byKey(const Key('join-deepseek')), findsOneWidget);
      final free = tester.getTopLeft(find.byKey(const Key('freeAis'))).dy, paid = tester.getTopLeft(find.byKey(const Key('paidAis'))).dy;
      expect(tester.getTopLeft(find.byKey(const Key('join-nemotron'))).dy, inExclusiveRange(free, paid));
      expect(tester.getTopLeft(find.byKey(const Key('join-deepseek'))).dy, greaterThan(paid));
      expect(find.byKey(const Key('join-gpt-oss')), findsNothing, reason: 'it is at the table already, so it is not on a list too');
      // Every AI in the free list and in the paid list is a link.
      final inLists = [for (final free in [true, false]) ...w.byRegion(free: free).values.expand((l) => l)];
      expect(inLists.length, greaterThan(30));
      for (final a in inLists) {
        expect(tester.widget<InkWell>(find.byKey(Key('join-${a.id}'))).onTap, isNotNull, reason: a.id);
      }
      await tap(tester, find.byKey(const Key('join-nemotron')));
      await tester.enterText(find.byKey(const Key('key-nemotron')), 'router-key');
      await tap(tester, find.byKey(const Key('test-nemotron')));
      await online(tester);
      expect(asked, contains('POST openrouter.ai/api/v1/chat/completions nvidia/nemotron-3-ultra-550b-a55b:free'), reason: 'a key only counts when the AI really answers');
      expect(w.keyModels['nemotron'], ['nvidia/nemotron-3-ultra-550b-a55b:free'], reason: 'the free ones only');
      expect(w.current!.seats.map((s) => s.ai), ['gpt-oss', 'nemotron']);
      expect(find.byKey(const Key('field')), findsNothing, reason: 'with its key it goes straight to the table');
      await tap(tester, find.text('field'));
      await tap(tester, find.byKey(const Key('join-gemma')));
      await tap(tester, find.byKey(const Key('useKey-gemma')));
      await online(tester);
      expect(w.current!.seats.map((s) => s.ai), ['gpt-oss', 'nemotron', 'gemma']);
      await tap(tester, find.text('field'));
      // Any other AI, by its address. The table is full now, and the app says so.
      await tap(tester, find.byKey(const Key('anyAi')));
      await tester.enterText(find.byKey(const Key('anyName')), 'House AI');
      await tester.enterText(find.byKey(const Key('anyAddress')), 'http://ai.example.com/v1');
      await tap(tester, find.byKey(const Key('anyNext')));
      expect(find.byKey(const Key('anyNext')), findsOneWidget, reason: 'an open address could leak the key');
      await tester.enterText(find.byKey(const Key('anyAddress')), 'ai.example.com/v1/');
      await tap(tester, find.byKey(const Key('anyNext')));
      final id = ownAis.single.id;
      await tester.enterText(find.byKey(Key('key-$id')), 'house-key');
      await tap(tester, find.byKey(Key('test-$id')));
      await online(tester);
      expect(asked.last, startsWith('POST ai.example.com/v1/chat/completions'));
      expect(w.hasKey(id), isTrue);
      expect(find.textContaining('the table is full'), findsOneWidget);
      expect([for (final a in w.botAis) a.id], containsAll(['gpt-oss', 'nemotron', 'gemma', id]), reason: 'bots can run on them, and they can hand out the jobs');
      expect([await w.checkKey('nemotron'), await w.checkKey(id)], ['free', 'paid']);
      expect(Settings.fromJson((jsonDecode(jsonEncode(w.settings.toJson())) as Map).cast()).ownAis.single['name'], 'House AI', reason: 'it is still there tomorrow');
      ownAis = [];
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      w.dispose();
    });

    test('an AI that no longer exists says so, and one with a newer version simply answers', () async {
      const lost = '{"error":{"message":"The model does not exist","code":"model_not_found"}}';
      var offered = ['grok-old-mini'];
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, practicePause: Duration.zero,
          makeClient: () => MockClient.streaming((r, b) async {
                final sent = await b.bytesToString();
                if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode({'data': [for (final m in offered) {'id': m}]}))), 200);
                if ((jsonDecode(sent) as Map)['model'] == 'grok-old-mini') return http.StreamedResponse(Stream.value(utf8.encode(lost)), 404);
                return sse([{'choices': [{'delta': {'content': sent.contains('You check a chat') ? '{"level":"green","category":"none"}' : 'Hello'}}]}]);
              }));
      await w.open();
      addTearDown(w.dispose);
      await w.addKey('grok', 'k');
      w.current!.seats = [Seat('grok')];
      w.settings.watchdog = false;
      // It is alone at the table, so it can't even do the safety check. That must not be blamed on the key.
      expect(await w.send('Hi'), isFalse);
      expect((w.blockedBy, w.goneAi), ('gone', 'grok'));
      expect(w.settings.gone, {'grok'});
      expect(Settings.fromJson((jsonDecode(jsonEncode(w.settings.toJson())) as Map).cast()).gone, {'grok'}, reason: 'the list still says so tomorrow');
      // The company brings out a new version. Nobody has to do anything.
      offered = ['grok-old-mini', 'grok-new-mini'];
      await w.send('Hi again');
      expect((w.current!.messages.last.problem, w.current!.messages.last.text), (null, 'Hello'));
      expect(w.settings.gone, isEmpty);
      expect(w.modelOf('grok'), 'grok-new-mini');
    });

    test('an AI that is gone leaves the list by itself, and no new chat begins with it', () async {
      const lost = '{"error":{"message":"The model does not exist","code":"model_not_found"}}';
      var now = DateTime(2027);
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, practicePause: Duration.zero, clock: () => now,
          makeClient: () => MockClient((r) async => r.method == 'GET' ? http.Response('{"data":[{"id":"sabiazinho-4"}]}', 200) : http.Response(lost, 404)));
      await w.open();
      addTearDown(w.dispose);
      Set<String> listed() => {for (final free in [true, false]) for (final all in [true, false]) for (final l in w.byRegion(free: free, all: all).values) for (final a in l) a.id};
      expect(listed(), contains('sabia'));
      await w.addKey('sabia', 'k');
      w.settings.team = ['sabia'];
      w.current!.seats = [Seat('sabia')];
      w.settings.watchdog = false;
      await w.send('Hi');
      expect(w.isGone('sabia'), isTrue);
      expect(listed(), isNot(contains('sabia')));
      expect(listed(), contains('grok'), reason: 'the others stay');
      expect(w.newChat(temporary: true).seats.map((s) => s.ai), isNot(contains('sabia')));
      // Not in an empty chat that was made before it went either, and not when the keys are put at the table.
      w.current!.seats = [Seat('sabia')];
      expect(w.newChat(temporary: true).seats.map((s) => s.ai), isNot(contains('sabia')));
      w.seatKeyed();
      expect(w.settings.team, isNot(contains('sabia')));
      w.current!.seats = [Seat('sabia')];
      w.seatKeyed();
      expect(w.current!.seats.map((s) => s.ai), isNot(contains('sabia')), reason: 'it is not kept for having a key');
      // Even the one that is always there to fall back on.
      w.settings.gone.add('gemini');
      w.settings.goneAt['gemini'] = now.toIso8601String();
      expect(w.newChat(temporary: true).seats.map((s) => s.ai), isNot(anyOf(contains('sabia'), contains('gemini'))));
      w.settings.gone.remove('gemini');
      w.settings.goneAt.remove('gemini');
      final later = Settings.fromJson((jsonDecode(jsonEncode(w.settings.toJson())) as Map).cast());
      expect((later.gone.single, later.goneAt.keys.single), ('sabia', 'sabia'), reason: 'it stays away when the app is opened again');
      // The company may bring it back, so a month later it can be tried again.
      now = now.add(const Duration(days: 31));
      expect(listed(), contains('sabia'));
      expect({for (final a in everyAi) a.id}, isNot(anyOf(contains('jamba'), contains('bielik'))), reason: 'the company of one has closed it, and Carl took the other out');
    });

    test('a key and a seat of an AI that was taken out do not come back with old work', () async {
      final store = MemoryStore(), folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final file = File('${folder.path}/work');
      await Vault(file, store).save({
        'chats': [(Chat(title: 'Old', seats: [Seat('bielik'), Seat('grok')], lead: 'bielik')..messages.add(Message(who: 'bielik', name: 'Bielik', text: 'I was here'))).toJson()],
        'keys': {'bielik': 'k', 'jamba': 'k', 'grok': 'k'},
        'settings': (Settings()..team = ['bielik', 'grok']).toJson(),
      });
      final w = Workspace(Vault(file, store), practice: true, needsKeys: true, practicePause: Duration.zero);
      addTearDown(w.dispose);
      await w.open();
      expect([w.hasKey('bielik'), w.hasKey('jamba'), w.hasKey('grok')], [false, false, true]);
      final c = w.chats.single;
      expect(c.seats.map((s) => s.ai), ['grok']);
      expect(c.lead, 'grok');
      expect((c.messages.first.text, c.messages.last.name, c.messages.last.problem), ('I was here', 'Bielik', 'left'));
      expect(w.newChat().seats.map((s) => s.ai), isNot(contains('bielik')));
    });

    test('an AI without credit says so when its key is added, not at the table', () async {
      final w = await workspace(client: () => company([], chat: 402));
      await expectLater(w.addKey('nemotron', 'k', trial: true), throwsA(isA<AiProblem>().having((e) => e.name, 'name', 'no_credit')));
      expect(w.hasKey('nemotron'), isFalse);
    });

    test('live facts: the search tool goes with the question, and a key without search still gets an answer', () async {
      final bodies = <Map>[];
      var refuse = false;
      final w = await workspace(client: () => MockClient.streaming((r, b) async {
            final sent = await b.bytesToString();
            if (r.method == 'GET') return http.StreamedResponse(Stream.value(utf8.encode('{"data":[{"id":"openai/gpt-oss-20b"}]}')), 200);
            bodies.add(jsonDecode(sent) as Map);
            if (refuse && sent.contains('browser_search')) return http.StreamedResponse(Stream.value(utf8.encode('{"error":{"message":"quota"}}')), 429);
            return sse([{'choices': [{'delta': {'content': sent.contains('You check a chat') ? '{"level":"green","category":"none"}' : 'Cloudy, 46 degrees'}}]}]);
          }));
      await w.addKey('gpt-oss', 'k');
      w.settings.watchdog = false;
      final c = w.current!..seats = [Seat('gpt-oss')];
      expect(c.web, isTrue, reason: 'web search is on from the start');
      await w.send('What is the weather tomorrow in Murfreesboro?');
      expect(c.messages.last.text, 'Cloudy, 46 degrees');
      expect(jsonEncode(bodies), allOf(contains('browser_search'), contains('search first')));
      refuse = true;
      await w.send('And the day after?');
      expect(c.messages.last.text, 'Cloudy, 46 degrees');
      expect(jsonEncode(bodies.last), isNot(contains('browser_search')));
    });

    test('when the lead can not answer, the next AI at the table does', () async {
      final w = await workspace(client: () => company([], chat: 429, only: '"model":"qwen/qwen3.8-27b"'));
      await w.addKey('gpt-oss', 'k');
      await w.addKey('qwen', 'k');
      w.settings.watchdog = false;
      final c = w.current!
        ..seats = [Seat('qwen'), Seat('gpt-oss')]
        ..lead = 'qwen';
      await w.send('Hi');
      expect([for (final m in c.messages) (m.who, m.problem, m.text)], [('user', null, 'Hi'), ('qwen', 'limit', ''), ('gpt-oss', null, 'Hello')]);
    });

    test('answers are spoken in CollabRater\'s own voice, and the device reads on only where that stops', () async {
      expect(speaksItself('en', (a) => a == 'mistral-small'), isTrue);
      expect(speaksItself('pl', (a) => a == 'mistral-small'), isFalse);
      final asked = <String>[];
      final voice = OwnVoice('k', () => MockClient((r) async {
            asked.add('${r.url.path} ${r.body}');
            return http.Response(
                switch (r.url.path) {
                  '/v1/audio/voices' => '{"items":[{"id":"sad","slug":"gb_jane_sad","languages":["en"]},{"id":"jane","slug":"gb_jane_neutral","languages":["en"]},{"id":"marie","slug":"fr_marie_neutral","languages":["fr"]},{"id":"oliver","slug":"gb_oliver_neutral","languages":["en"]}]}',
                  '/v1/models' => '{"data":[{"id":"mistral-small-latest"},{"id":"voxtral-mini-tts-latest"}]}',
                  _ => '{"audio_data":"${base64Encode([1, 2, 3])}"}',
                },
                200);
          }));
      expect(await voice.say('Hello', 'en', 0), [1, 2, 3]);
      expect(await voice.say('Hello', 'en', 1), [1, 2, 3]);
      final spoken = [for (final a in asked) if (a.startsWith('/v1/audio/speech')) jsonDecode(a.substring(17)) as Map];
      expect(spoken.map((s) => s['voice_id']), ['jane', 'oliver'], reason: 'every AI has its own');
      expect(spoken.first['model'], 'voxtral-mini-tts-latest');
      expect(await OwnVoice('k', () => MockClient((r) async => http.Response('no', 429))).say('Hello', 'en', 0), isNull);
      final device = _FakeVoice(), played = <int>[];
      final speech = Speech(device);
      speech.own = (make: (text, who) async => text.startsWith('Third') ? null : Uint8List.fromList([who]), play: (sound, speed) async { played.add(sound.single); return true; }, stop: () async {});
      final long = '${'First. ' * 30}\n${'Second. ' * 25}\n${'Third. ' * 30}';
      await speech.read([(ai: 'b', text: 'Short.')], team: ['a', 'b'], chosen: const {}, speed: 1);
      expect(played, [1]);
      expect(device.said, isEmpty, reason: 'the device has nothing to say');
      await speech.read([(ai: 'a', text: long)], team: ['a', 'b'], chosen: const {}, speed: 1);
      expect(device.said, isNotEmpty);
      expect(device.said.first, startsWith('Third'));
    });

    test('the voice goes to a key the user has, and never in a language that company does not know', () async {
      expect(hearingAi('mt', (a) => a == 'mistral-small'), isNull);
      expect(hearingAi('en', (a) => a == 'mistral-small'), 'mistral-small');
      expect(hearingAi('mt', (a) => a == 'gpt-oss'), 'gpt-oss');
      String? to, sent;
      final words = await soundToWords('mistral-small', 'k', Uint8List.fromList([1, 2]), 'en', () => MockClient((r) async {
            to = '${r.url}';
            sent = r.body;
            return http.Response('{"text":" What is the weather? "}', 200);
          }));
      expect(words, 'What is the weather?');
      expect(to, 'https://api.mistral.ai/v1/audio/transcriptions');
      expect(sent, allOf(contains('voxtral-mini-latest'), contains('talk.wav')));
    });
  });

  // Real pictures of the app, to hold beside the approved design. Only made when asked for.
  group('pictures', skip: Platform.environment['PICTURES'] == null, () {
    setUpAll(() async {
      Future<void> font(String family, List<String> files) async {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(File(f).readAsBytes().then((b) => b.buffer.asByteData()));
        }
        await loader.load();
      }

      await font('Atkinson Hyperlegible Next', ['assets/fonts/atkinson-regular.ttf', 'assets/fonts/atkinson-medium.ttf', 'assets/fonts/atkinson-bold.ttf']);
      await font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    });
    for (final size in const [Size(1440, 900), Size(1280, 752), Size(1024, 720), Size(960, 552), Size(800, 1232), Size(411, 890)]) {
      testWidgets('home ${size.width.toInt()} by ${size.height.toInt()}', (tester) async {
        // The wide ones are computers, the others are Android devices.
        if (size.width == 1440) debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final world = await open(tester, size: size, signIn: true, talk: true, keys: true, voice: _FakeVoice());
        world.w.current!.seats = [Seat('chatgpt'), Seat('claude'), Seat('gemini')];
        world.w.changed();
        final w = world.w, c = world.w.current!;
        final shot = find.byType(MaterialApp).first;
        // The faces are files, so they need real time to load.
        Future<void> faces() async {
          await tester.runAsync(() async {
            for (final e in find.byType(Image).evaluate()) {
              await precacheImage((e.widget as Image).image, e);
            }
          });
          await tester.pumpAndSettle();
        }

        await faces();
        await expectLater(shot, matchesGoldenFile('pictures/home-${size.width.toInt()}-new.png'));
        // The same words as on the approved page, to compare the look.
        c.title = 'Bike shop sale';
        void add(String who, String text) => c.messages.add(Message(who: who, name: who == 'user' ? '' : aiById(who).name, text: text));
        add('user', 'Help me plan a Saturday sale for a bike shop.');
        add('chatgpt', 'Start with one clear offer: 20% off tune-ups all day. Claude can write the flyer while Gemini checks local prices.');
        add('claude', "The flyer is ready. It's in Finished work on the right.");
        add('gemini', "I'd check one thing first: is 20% off enough to bring people in?");
        for (final (title, by) in [('Sale flyer', 'claude'), ('Sale plan', 'chatgpt')]) {
          w.docs.add(Doc(title: title, content: const [{'insert': 'Words\n'}], chat: c.id, by: by, made: DateTime(2026, 12, 25, 19, 40)));
        }
        w.changed();
        await tester.pumpAndSettle();
        await faces();
        await expectLater(shot, matchesGoldenFile('pictures/home-${size.width.toInt()}-chat.png'));
        if (size.width > 1200 && size.width < 1300) {
          await tap(tester, find.byKey(const Key('chooseAis')));
          await expectLater(shot, matchesGoldenFile('pictures/field-top.png'));
          await tester.ensureVisible(find.byKey(const Key('anyAi')));
          await tester.pumpAndSettle();
          await expectLater(shot, matchesGoldenFile('pictures/field-list.png'));
          await tap(tester, find.byKey(const Key('area-china')));
          expect(find.byKey(const Key('join-deepseek')), findsOneWidget);
          expect(find.byKey(const Key('join-nemotron')), findsNothing);
          await expectLater(shot, matchesGoldenFile('pictures/field-region.png'));
        }
        await close(tester, world);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });

  group('every screen fits', () {
    testWidgets('sign-in screens on a small phone, in every language, light and dark', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final world = await open(tester, size: const Size(320, 640));
      final session = world.session;
      session.error = ApiError('bad_code');
      for (final language in ['en', 'de', ...appLanguages.keys.where((l) => l != 'en' && l != 'de' && l != 'ar'), 'ar']) {
        session.setTheme(language == 'de' ? ThemeMode.dark : ThemeMode.light);
        for (final step in s.Step.values.where((x) => x != s.Step.loading && x != s.Step.account)) {
          session.step = step;
          session.setLanguage(language);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$language $step');
        }
      }
      expect(Directionality.of(tester.element(find.byType(Card).first)), TextDirection.rtl);
      await close(tester, world);
    });

    testWidgets('a phone with its keyboard open, upright and sideways, in every language', (tester) async {
      final world = await open(tester, size: const Size(360, 640), signIn: true);
      await say(tester, world, 'test crisis');
      addTearDown(tester.view.resetViewInsets);
      final ratio = tester.view.devicePixelRatio;
      for (final (size, keyboard) in const [(Size(360, 640), 280.0), (Size(640, 360), 190.0), (Size(320, 480), 220.0)]) {
        tester.view.physicalSize = size * ratio;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * ratio);
        for (final language in appLanguages.keys) {
          world.session.setLanguage(language);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$language $size');
          expect(find.byKey(const Key('send')).hitTestable(), findsOneWidget, reason: '$language $size');
        }
      }
      tester.view.resetViewInsets();
      await close(tester, world);
    });

    for (final size in const [Size(360, 740), Size(800, 600), Size(960, 552), Size(1024, 720), Size(1400, 950)]) {
      testWidgets('the chat, its side panels and every window at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        await say(tester, world, 'write python code for a bike shop');
        for (final language in ['de', ...appLanguages.keys.where((l) => l != 'en'), 'en']) {
          world.session.setLanguage(language);
          world.session.setTheme(language == 'de' ? ThemeMode.dark : ThemeMode.light);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: language);
        }
        Future<void> openAndClose(Future<void> Function() open) async {
          await open();
          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Close').last);
          await tester.pumpAndSettle();
        }

        await openAndClose(() async {
          await menu(tester, more: false);
          expect(find.byKey(const Key('newChat')), findsOneWidget);
          await tap(tester, find.byKey(const Key('chooseAis')));
        });
        await openAndClose(() => tap(tester, find.byKey(const Key('options'))));
        await openAndClose(() => tap(tester, find.byKey(const Key('plan'))));
        await openAndClose(() async {
          await menu(tester);
          await tap(tester, find.text('Projects').last);
        });
        await openAndClose(() async {
          await menu(tester);
          await tap(tester, find.byKey(const Key('settings')));
        });
        await openAndClose(() async {
          await menu(tester);
          await tap(tester, find.byKey(const Key('colorPage')));
          expect(find.byKey(const Key('colorOf-sarvam')), findsOneWidget);
        });
        await openAndClose(() async {
          await menu(tester);
          await tap(tester, find.byKey(const Key('devTools')));
          expect(find.text('Falcon'), findsOneWidget);
        });
        await close(tester, world);
      });
    }
  });

  test('every AI has its own color, and words can be read on all 160', () {
    expect(palette.toSet(), hasLength(160));
    final all = everyAi.toList();
    expect(aiColors.keys.toSet(), all.map((a) => a.id).toSet());
    expect(aiColors.values.toSet(), hasLength(all.length));
    for (final a in allAis) {
      expect(File('assets/faces/${a.id}.png').existsSync(), isTrue, reason: '${a.id} has a face');
    }
    for (final c in palette) {
      final a = Color(c).computeLuminance() + .05, b = onColor(Color(c)).computeLuminance() + .05;
      expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5), reason: c.toRadixString(16));
    }
    // The user's choice wins, may copy another AI's color, and is kept.
    final kept = Settings.fromJson((Settings()..colors = {'claude': 84}).toJson());
    expect(aiColor('claude', kept.colors), aiColor('chatgpt', const {}));
    expect(aiColor('claude', const {'claude': 999}), aiColor('claude', const {}));
  });

  test('two AIs that look alike go lighter and darker, and get their own colors back', () async {
    int own(String ai) => colorPlace(ai, const {});
    Map<String, int> at(List<String> ais, [Map<String, int> chosen = const {}, Map<String, int> now = const {}]) => tableColors(ais, chosen, now);
    // The usual three look different, so nothing changes.
    expect(at(['chatgpt', 'claude', 'gemini']), {'chatgpt': own('chatgpt'), 'claude': own('claude'), 'gemini': own('gemini')});
    // Two greens: the lighter one goes lighter and the darker one darker, whoever sits first.
    for (final ais in [['chatgpt', 'gpt-oss', 'claude'], ['gpt-oss', 'claude', 'chatgpt']]) {
      expect(at(ais), {'gpt-oss': 82, 'chatgpt': 88, 'claude': own('claude')});
    }
    // The same color twice still ends up as two.
    expect(at(['chatgpt', 'claude'], {'claude': 85}).values.toSet(), hasLength(2));
    expect(alikeGroups(at(['chatgpt', 'claude', 'gemini'])), isEmpty);
    // Every table of three, wherever they sit, has colors that can be told apart. So does a full paid table.
    final ids = everyAi.map((a) => a.id).toList();
    void apart(List<String> ais) {
      final places = at(ais);
      for (final a in ais) {
        for (final b in ais) {
          if (a != b) expect(colorDistance(places[a]!, places[b]!), greaterThanOrEqualTo(tooClose), reason: '$a and $b in $ais');
        }
      }
    }

    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        for (var k = j + 1; k < ids.length; k++) {
          apart([ids[i], ids[j], ids[k]]);
        }
      }
    }
    apart(allAis.take(8).map((a) => a.id).toList());

    final w = await workspace();
    final chat = w.current!..seats = [Seat('chatgpt'), Seat('claude'), Seat('gemini')];
    expect(w.alikeAis, isEmpty);
    // Three alike: the app asks. The user's answer counts only while this chat is open.
    w.settings.colors.addAll({'claude': 84, 'gemini': 86});
    expect(w.alikeAis, unorderedEquals(['chatgpt', 'claude', 'gemini']));
    expect({for (final s in chat.seats) w.placeOf(s.ai)}, hasLength(3));
    w.setColorForNow('claude', 24);
    expect(w.alikeAis, isEmpty);
    expect(w.placeOf('claude'), 24);
    expect(w.settings.colors['claude'], 84, reason: 'nothing is saved');
    w.current = Chat(title: 'Another', seats: [Seat('claude')], lead: 'claude');
    expect(w.placeOf('claude'), 84);
    w.current = chat;
    expect(w.placeOf('claude'), isNot(24), reason: 'leaving the chat ended it');
  });

  test('old messages keep their color, and the chat says who left and joined', () async {
    final w = await workspace();
    final c = w.current!;
    w.toggleAi(c, 'mistral-small');
    w.toggleAi(c, 'mistral-small');
    expect(c.messages, isEmpty, reason: 'nothing to tell before the first message');
    await w.send('Plan a bike shop sale');
    final said = c.messages.firstWhere((m) => m.who == 'gpt-oss');
    final before = messageColor(said);
    w.settings.colors['gpt-oss'] = 3;
    expect(messageColor(said), before);
    expect(messageColor(Message.fromJson(said.toJson())), before);
    final count = c.messages.length;
    w.toggleAi(c, 'gpt-oss');
    expect(c.messages.last.problem, 'left');
    expect(c.messages, hasLength(count + 1));
    expect(c.messages, contains(said));
    w.toggleAi(c, 'gpt-oss');
    expect(c.messages, hasLength(count), reason: 'changing your mind right away leaves no trace');
  });

  group('teams', () {
    Bot bot(String name, String manager, {String ai = 'gpt-oss'}) => Bot(name: name, job: 'Writes short pieces', ai: ai, manager: manager);

    Future<void> settle(Workspace w) async {
      for (var i = 0; i < 2000 && (w.teamGoing || w.busy); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(w.teamGoing, isFalse);
    }

    test('the dispatcher asks twice, waits for a yes, and the filter checks the work', () async {
      final w = await workspace();
      w.settings.watchdog = false;
      final c = w.current!;
      w.addBot(bot('Writer', 'gpt-oss'));
      w.addBot(bot('Checker', 'gpt-oss', ai: 'mistral-small'));
      Doc? opened;
      w.onWork = (_, d) => opened = d;
      w.startTeam();
      expect(c.messages.single.problem, 'create');
      await w.send('A flyer for the bike shop');
      expect(c.messages.last.problem, 'goal', reason: 'the second question comes before any job');
      expect(c.messages.where((m) => m.isAi), isEmpty);
      await w.send('Get people in on Saturday');
      await settle(w);
      final run = c.team!;
      expect(run.step, 'plan');
      expect(run.jobs.map((j) => j.name), ['Writer', 'Checker', 'Gemini Flash', 'Mistral Small']);
      expect(run.jobs.every((j) => j.status == 'planned'), isTrue, reason: 'nothing starts without a yes');
      w.runTeam(c);
      expect(w.teamGoing, isTrue);
      expect(await w.send('and another thing', to: 'mistral-small'), isTrue, reason: 'the user can keep talking');
      await settle(w);
      expect(run.jobs.every((j) => j.status == 'ready'), isTrue);
      final filter = c.messages.firstWhere((m) => m.who == 'filter');
      expect(filter.name, 'Mistral Small');
      expect(filter.text, contains('no source'));
      expect(run.step, 'ready');
      expect(w.finished.single.title, 'A flyer for the bike shop');
      expect(opened, w.finished.single);
      expect(w.jobOf(c, w.bots.first.id)!.status, 'ready');
      w.removeBot(w.bots.first);
      expect(run.jobs.first.result, isNotEmpty, reason: 'finished work stays');
    });

    test('stop halts the whole team, and it can carry on', () async {
      final w = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: const Duration(milliseconds: 3));
      PracticeAi.usedUp.clear();
      await w.open();
      addTearDown(w.dispose);
      final c = w.current!;
      c.team = TeamRun(step: 'plan', create: 'A plan', goal: 'Sell bikes', jobs: [
        for (final s in c.seats) Job(who: s.ai, name: s.ai, ai: s.ai, manager: s.ai, task: 'Write it'),
      ]);
      w.runTeam(c);
      await Future<void>.delayed(const Duration(milliseconds: 8));
      w.stop();
      await settle(w);
      expect(c.team!.step, 'stopped');
      expect(c.team!.jobs.any((j) => j.going), isFalse);
      expect(w.finished, isEmpty);
      // What was going on when the app closed has stopped, and nothing runs by itself.
      final back = Chat.fromJson((jsonDecode(jsonEncode(c.toJson())) as Map).cast());
      expect(back.team!.step, 'stopped');
      w.runTeam(c);
      await settle(w);
      expect(c.team!.step, 'ready');
    });

    test('a bot never runs without the user\'s own key', () async {
      final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true);
      await w.open();
      addTearDown(w.dispose);
      w.addBot(bot('Writer', 'gemini', ai: 'claude'));
      expect(w.bots, isEmpty);
      w.bots.add(bot('Writer', 'gemini', ai: 'claude'));
      await w.giveJob('gemini', 'write', bot: w.bots.first);
      expect(w.blockedBy, 'needs_key');
      expect(await w.checkKey('claude'), 'none');
      final online = Workspace(Vault(null, MemoryStore()))..relay = Relay(Uri.parse('https://server.test'), () => 't', () => throw StateError('no call may be made'));
      await online.open();
      addTearDown(online.dispose);
      expect(online.canRunBots('gpt-oss'), isFalse, reason: 'the built-in AIs run on a key that is not the user\'s');
      online.startTeam();
      expect(online.blockedBy, 'needs_key');
    });

    test('the free plan has room for more than three AIs', () async {
      final w = await workspace(client: () => MockClient((_) async => http.Response('{"data":[{"id":"claude-haiku-5-5"}]}', 200)));
      await w.addKey('claude', 'k');
      final c = w.current!;
      expect(c.seats, hasLength(3));
      expect(w.paid, isFalse);
      w.toggleAi(c, 'claude');
      expect(c.seats, hasLength(4));
    });

    test('an AI on the user\'s own computer is only reached nearby, or locked', () {
      expect('${ownComputer('192.168.1.20')}', 'http://192.168.1.20:11434');
      expect('${ownComputer('https://ai.example.com')}', startsWith('https://ai.example.com'));
      for (final wrong in ['http://example.com', '8.8.8.8', '', 'ftp://localhost']) {
        expect(() => ownComputer(wrong), throwsA(isA<AiProblem>()), reason: wrong);
      }
    });
  });

  group('private conversations', () {
    test('no other AI ever receives a private word until it is shared', () async {
      final sent = <String>[];
      final w = await workspace(client: () => MockClient.streaming((r, b) async {
            if (r.method == 'GET') {
              return http.StreamedResponse(Stream.value(utf8.encode(r.url.host.contains('openai') ? '{"data":[{"id":"gpt-6-luna"}]}' : '{"data":[{"id":"claude-haiku-5-5"}]}')), 200);
            }
            final body = await b.bytesToString();
            sent.add('${r.url.host} $body');
            final text = body.contains('You check a chat for safety') ? '{"level":"green","category":"none"}' : 'Fine.';
            return r.url.host.contains('openai')
                ? sse([{'type': 'response.output_text.delta', 'delta': text}])
                : sse([{'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': text}}]);
          }));
      await w.addKey('chatgpt', 'a');
      await w.addKey('claude', 'b');
      final c = w.current!
        ..seats = [Seat('chatgpt'), Seat('claude')]
        ..lead = 'chatgpt';
      expect(await w.sendPrivate('claude', 'The code word is pineapple'), isTrue);
      await w.send('What is the code word?');
      expect(sent.where((s) => s.contains('pineapple')), isNotEmpty);
      expect(sent.where((s) => s.contains('pineapple')).every((s) => s.contains('anthropic')), isTrue);
      expect(c.messages.any((m) => m.text.contains('pineapple')), isFalse);
      // The AI leaves, and the conversation stays, also after closing the app.
      w.toggleAi(c, 'claude');
      final back = Chat.fromJson((jsonDecode(jsonEncode(c.toJson())) as Map).cast());
      expect(back.privates['claude']!.first.text, contains('pineapple'));
      expect(back.privates['claude']!.first.time.year, DateTime.now().year);
      w.share(c, c.privates['claude']!.first);
      sent.clear();
      await w.send('And now?');
      expect(sent.any((s) => s.contains('openai') && s.contains('pineapple')), isTrue);
    });

    for (final size in const [Size(320, 533), Size(411, 890), Size(1400, 950)]) {
      testWidgets('the buttons, a bot and the private screen at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        world.w.settings.watchdog = false;
        await tester.enterText(find.byKey(const Key('message')), 'for everyone');
        await menu(tester, more: false);
        await tap(tester, find.byKey(const Key('seat-mistral-small')));
        await tap(tester, find.byKey(const Key('instructions-mistral-small')));
        await tester.enterText(find.byKey(const Key('instructions')), 'Check every number');
        await tap(tester, find.byKey(const Key('saveInstructions')));
        expect(world.w.current!.seats.last.job, 'Check every number');
        await tap(tester, find.byKey(const Key('add-mistral-small')));
        expect(find.textContaining('Set a spending limit'), findsOneWidget);
        await tap(tester, find.byKey(const Key('yes')));
        await tester.enterText(find.byKey(const Key('botName')), 'Counter');
        await tester.enterText(find.byKey(const Key('botJob')), 'Adds things up');
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const Key('saveBot')));
        expect(world.w.botsOf('mistral-small').single.name, 'Counter');
        await tap(tester, find.byKey(const Key('private-mistral-small')));
        expect(find.byKey(const Key('privateScreen')), findsOneWidget);
        expect(find.text('for everyone'), findsNothing, reason: 'the group\'s words stay in the group');
        expect(tester.takeException(), isNull);
        await say(tester, world, 'only for you');
        expect(world.w.current!.privates['mistral-small'], hasLength(2));
        expect(world.w.current!.privates['mistral-small']!.last.proposals, isEmpty, reason: 'the whole table can read the plan');
        expect(world.w.current!.messages, isEmpty);
        for (final language in ['de', 'el', 'fi', 'ar', 'en']) {
          world.session.setLanguage(language);
          await tester.pumpAndSettle();
          final wrong = tester.takeException();
          expect(wrong, isNull, reason: '$language ${wrong is FlutterError ? wrong.toStringDeep() : ''}');
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('privateScreen')), findsNothing);
        expect(find.text('for everyone'), findsOneWidget);
        await close(tester, world);
      });
    }
  });

  group('the board', () {
    for (final size in const [Size(320, 533), Size(411, 890), Size(1100, 800), Size(1400, 950)]) {
      testWidgets('finished work opens by itself, closes after 30 quiet seconds, and is kept, at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        world.w.settings.watchdog = false;
        await say(tester, world, 'Plan a bike shop sale');
        final w = world.w;
        w.onWork!(w.current!, w.keepAnswer(w.current!, 'The finished flyer'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('editor')), findsOneWidget);
        expect(tester.takeException(), isNull);
        Future<void> wait(int seconds) async {
          for (var i = 0; i < seconds; i++) {
            await tester.pump(const Duration(seconds: 1));
          }
          await tester.pump(const Duration(milliseconds: 300));
        }

        await wait(15);
        expect(find.byKey(const Key('keepOpen')), findsNothing);
        await tester.tapAt(tester.getCenter(find.byKey(const Key('editor'))));
        await wait(22);
        expect(find.byKey(const Key('keepOpen')), findsOneWidget, reason: 'touching it started the count again');
        expect(tester.takeException(), isNull);
        await wait(10);
        expect(find.byKey(const Key('editor')), findsNothing);
        await tester.pumpAndSettle();
        // It is still in the list, and a window the user opens stays open.
        // On a wide screen the list is already there, beside the table.
        if (size.width < 900) await tap(tester, find.byKey(const Key('work')));
        expect(find.text('Plan a bike shop sale'), findsWidgets);
        await tap(tester, find.byKey(Key('work-${w.finished.first.id}')));
        await wait(40);
        expect(find.byKey(const Key('editor')), findsOneWidget);
        await tap(tester, find.byKey(const Key('backToWork')));
        expect(find.byKey(const Key('workList')), findsOneWidget);
        // The button is always there. The list of sources itself shows only over 8 inches, and only up to five pieces of work.
        final sources = size.width > 1000 ? findsNWidgets(2) : findsOneWidget;
        expect(find.descendant(of: find.byKey(const Key('workList')), matching: find.text('Sources')), sources);
        for (final id in ['boardSources', 'boardChats', 'boardPictures', 'boardAdditions']) {
          expect(find.byKey(Key(id)), findsOneWidget);
        }
        for (var i = 0; i < 5; i++) {
          w.keepAnswer(w.current!, 'More $i');
        }
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byKey(const Key('workList')), matching: find.text('Sources')), findsOneWidget);
        await tap(tester, find.byKey(const Key('closeWork')));
        await close(tester, world);
      });
    }

    test('only a link of that service opens a call', () {
      CallService of(String id) => callServices.firstWhere((s) => s.id == id);
      expect(callLink(of('meet'), ' meet.google.com/abc-defg-hij '), 'https://meet.google.com/abc-defg-hij');
      expect(callLink(of('zoom'), 'https://us02web.zoom.us/j/123?pwd=x'), isNotNull);
      for (final bad in ['', 'https://example.com/meet.google.com', 'https://meet.google.com.example.com/a', 'http://meet.google.com/a', 'https://meet.google.com@example.com/a']) {
        expect(callLink(of('meet'), bad), isNull, reason: bad);
      }
    });

    test('a video goes to Gemini only, and not when it is too big', () {
      final film = readFile('walk.MP4', Uint8List(100));
      expect(film.mime, 'video/mp4');
      expect(Gemini('k', () => MockClient((_) async => http.Response('', 200))).canRead(film), isTrue);
      expect(() => readFile('walk.mp4', Uint8List(videoLimit + 1)), throwsA(isA<FileProblem>()));
    });

    test('Help says about the 20 messages what the count does', () {
      // F154: Help says the same as the count does.
      expect([for (final s in helpWords['en']!) for (final t in s.topics) t.text].join('\n'), allOf(contains('Every message you send counts, with your own key too.'), isNot(contains('count only for the limited free AIs'))));
    });

    testWidgets('no key is offered when the messages or the hours are used up', (tester) async {
      final world = await open(tester, signIn: true);
      // F155: when the 20 are used up, another key changes nothing, so the app doesn't offer one.
      for (final why in ['messages', 'hours']) {
        world.w.blockedBy = why;
        world.w.changed();
        await tester.pumpAndSettle();
        expect(find.text('View plans'), findsWidgets);
        expect(find.text('Add your own key'), findsNothing);
      }
      await close(tester, world);
    });

    testWidgets('the box says which one is running out', (tester) async {
      final world = await open(tester, signIn: true);
      world.w.usage.messages = Usage.messagesPerDay - 5;
      world.w.changed();
      await tester.pumpAndSettle();
      expect(find.text('Your messages are running out.'), findsOneWidget);
      world.w.usage
        ..messages = Usage.messagesPerDay
        ..seconds = Usage.secondsPerWeek;
      world.w.changed();
      await tester.pumpAndSettle();
      expect(find.textContaining('No messages left today'), findsOneWidget);
      expect(find.textContaining('No time left this week'), findsOneWidget);
      await close(tester, world);
    });

    test('every language can be picked, and Chinese in both kinds of writing', () {
      for (final code in ['de', 'el', 'ar', 'ru', 'hi', 'bn', 'zh', 'zh_Hant', 'ja', 'tr', 'uk']) {
        expect(appLanguages, contains(code));
      }
      expect(appLanguages, hasLength(33));
      expect(appLocales.map(codeOf).toSet(), appLanguages.keys.toSet());
      expect(codeOf(localeFor('zh_Hant')), 'zh_Hant');
    });

    test('the writing editor names its buttons in every language', () async {
      Future<FlutterQuillLocalizations> words(String code) async =>
          await languageDelegates.whereType<LocalizationsDelegate<FlutterQuillLocalizations>>().firstWhere((d) => d.isSupported(localeFor(code))).load(localeFor(code));
      final en = await words('en');
      for (final code in appLanguages.keys.where((c) => c != 'en')) {
        final own = await words(code);
        expect(own.bold, isNot(en.bold), reason: code);
        expect(own.undo, isNot(en.undo), reason: code);
        expect(own.findText, isNot(en.findText), reason: code);
        expect(own.bulletList, isNot(en.bulletList), reason: code);
      }
      expect((await words('zh_Hant')).bold, isNot((await words('zh')).bold));
    });

    testWidgets('each attachment goes on the board with a tap and off with its X', (tester) async {
      final world = await open(tester, signIn: true);
      await tap(tester, find.byKey(const Key('attachments')));
      expect(find.text('Business'), findsNothing);
      for (final kind in ['mixer', 'audio', 'video', 'email', 'call', 'drive', 'docs', 'calendar', 'onedrive', 'github', 'meet', 'teams', 'zoom']) {
        await tap(tester, find.byKey(Key('tool-$kind')));
        expect(find.byKey(const Key('closeTool')), findsOneWidget);
        await tap(tester, find.byKey(const Key('closeTool')));
        expect(find.byKey(const Key('board')), findsNothing);
      }
      await close(tester, world);
    });

    test('a spoken conversation goes back and forth until the user is quiet or ends it', () async {
      final heard = ['Hello', 'And then?', ''];
      final log = <String>[];
      await converse<String>(going: () => true, listen: () async => heard.removeAt(0), ask: (s) async {
        log.add('ask $s');
        return ['answer'];
      }, read: (a) async => log.add('read'));
      expect(log, ['ask Hello', 'read', 'ask And then?', 'read']);
      var on = true;
      log.clear();
      await converse<String>(going: () => on, listen: () async => 'Hi', ask: (s) async {
        on = false;
        return ['answer'];
      }, read: (a) async => log.add('read'));
      expect(log, isEmpty, reason: 'nothing is read after the user ends it');
    });

    test('a shared document is read by its link, and only from the right places', () async {
      const id = '1AbCdEfGhIjKlMnOpQrStUvWxYz012345';
      expect('${sharedFile('docs.google.com/document/d/$id/edit?usp=sharing')!.at}', 'https://docs.google.com/document/d/$id/export?format=txt');
      expect('${sharedFile('https://docs.google.com/spreadsheets/d/$id/edit#gid=0')!.at}', 'https://docs.google.com/spreadsheets/d/$id/export?format=csv');
      expect('${sharedFile('https://github.com/a/b/blob/main/lib/x.dart')!.at}', 'https://raw.githubusercontent.com/a/b/main/lib/x.dart');
      for (final bad in ['', 'http://docs.google.com/document/d/$id', 'https://evil.com/document/d/$id', 'https://docs.google.com.evil.com/document/d/$id', 'https://me@github.com/a/b/blob/main/x.md', 'https://github.com/a/b']) {
        expect(sharedFile(bad), isNull, reason: bad);
      }
      final file = sharedFile('docs.google.com/document/d/$id/edit')!;
      final read = await fetchShared(file, client: MockClient((r) async => http.Response('Sale plan', 200, headers: {'content-type': 'text/plain'})));
      expect(read.text, 'Sale plan');
      final private = MockClient((r) async => http.Response('<html>Sign in</html>', 200, headers: {'content-type': 'text/html'}));
      await expectLater(fetchShared(file, client: private), throwsA(isA<FileProblem>()));
    });

    testWidgets('connections open from the plus button, and a chat can be pinned', (tester) async {
      final world = await open(tester, signIn: true);
      await say(tester, world, 'First chat');
      final first = world.w.current!;
      expect(find.byKey(const Key('askAgain-0')), findsNothing, reason: 'only the words, as on the approved home page');
      await tap(tester, find.byKey(const Key('mine-0')));
      expect(find.byKey(const Key('askAgain-0')), findsOneWidget);
      world.w.newChat();
      await tester.pumpAndSettle();
      await say(tester, world, 'Second chat');
      expect(world.w.search('').first, isNot(first));
      first.pinned = true;
      expect(world.w.search('').first, first);
      expect(Chat.fromJson(first.toJson()).pinned, isTrue);
      await tap(tester, find.byKey(const Key('plus')));
      await tap(tester, find.text('Connections'));
      await tap(tester, find.byKey(const Key('connect-github')));
      expect(find.byKey(const Key('sharedLink')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('sharedLink')), 'https://example.com');
      await tap(tester, find.byKey(const Key('addShared')));
      expect(find.textContaining('could not be read'), findsOneWidget);
      await tap(tester, find.byKey(const Key('closeTool')));
      await close(tester, world);
    });

    test('a copied chat holds the words, sources, pictures, files and finished work', () {
      final picture = Uint8List.fromList([1, 2, 3]);
      final messages = [
        Message(who: 'user', name: 'You', text: 'Look at this', files: [
          Attachment(name: 'shop.png', mime: 'image/png', bytes: picture),
          Attachment(name: 'shop.png', mime: 'image/png', bytes: picture),
          Attachment(name: 'prices.docx', mime: 'x', bytes: Uint8List(0), text: 'Bike 300'),
        ]),
        Message(who: 'chatgpt', name: 'ChatGPT', text: 'A bike shop', sources: [Source('Bikes', 'https://example.com')]),
      ];
      final blocks = blocksFromMessages('Shop: plan', messages, 'You', (m) => m.name);
      final text = blocksToText(blocks);
      expect(text, contains('ChatGPT\nA bike shop'));
      expect(text, contains('https://example.com'));
      final work = Doc(title: '', content: [{'insert': 'Flyer\n'}], chat: 'c');
      final zip = ZipDecoder().decodeBytes(zipChat('Shop: plan', blocks, messages, [work], untitled: 'Untitled'));
      expect([for (final f in zip.files) f.name], [
        'Shop  plan.docx', 'Shop  plan.txt', 'Files/shop.png', 'Files/shop (2).png', 'Files/prices.docx.txt', 'Finished work/Untitled.docx',
      ]);
      expect(zip.files[2].content, picture);
      expect(utf8.decode(zip.files[4].content), 'Bike 300');
      final only = ZipDecoder().decodeBytes(zipPictures(messages, untitled: 'Untitled'));
      expect([for (final f in only.files) f.name], ['shop.png', 'shop (2).png']);
      expect(zipPictures([messages.last], untitled: 'Untitled'), isEmpty);
      expect(sizeWords(999), '1 KB');
      expect(sizeWords(4110000), '4.2 MB');
    });

    testWidgets('a chat can be copied three ways, and its pictures show in the Gallery', (tester) async {
      final world = await open(tester, signIn: true);
      await menu(tester);
      await tap(tester, find.byKey(const Key('gallery')));
      expect(find.byKey(const Key('galleryEmpty')), findsOneWidget);
      await tap(tester, find.byTooltip('Close').last);
      await say(tester, world, 'Look at my shop');
      final c = world.w.current!;
      final dot = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      c.messages.first.files.add(Attachment(name: 'shop.png', mime: 'image/png', bytes: dot));
      world.w.changed();
      expect(galleryPictures([c]).single.name, 'shop.png');
      c.temporary = true;
      expect(galleryPictures([c]), isEmpty);
      c.temporary = false;
      await menu(tester);
      await tap(tester, find.byKey(const Key('gallery')));
      expect(find.byKey(const Key('galleryFull')), findsOneWidget, reason: 'people have to know that pictures add up');
      expect(find.textContaining('store them on a separate device'), findsOneWidget);
      expect(find.byKey(const Key('galleryCopy-shop.png')), findsOneWidget);
      expect(find.byKey(const Key('gallerySave-shop.png')), findsOneWidget);
      // The documents and the files are in the Gallery too, by themselves. Documents and Word forms come down as PDF.
      c.messages.first.files.addAll([
        Attachment(name: 'Order form.docx', mime: 'text/plain', bytes: Uint8List.fromList([1]), text: 'Name'),
        Attachment(name: 'bill.pdf', mime: 'application/pdf', bytes: Uint8List.fromList([1, 2])),
      ]);
      world.w.docs.insert(0, Doc(title: 'Plan for the shop', content: [{'insert': 'Open in March\n'}], chat: c.id));
      world.w.changed();
      await tester.pumpAndSettle();
      // The list of documents and files beside the chat has the same names, so only the Library is looked at.
      Finder here(Finder what) => find.descendant(of: find.byType(Dialog), matching: what);
      await tap(tester, find.byKey(const Key('galleryPart-docs')));
      expect(here(find.text('Plan for the shop')), findsOneWidget);
      expect(here(find.byTooltip('Save as PDF: Plan for the shop')), findsOneWidget);
      await tap(tester, find.byKey(const Key('galleryPart-files')));
      expect(here(find.byTooltip('Save as PDF: Order form.docx')), findsOneWidget);
      expect(here(find.byTooltip('Save: bill.pdf')), findsOneWidget);
      expect(here(find.text('shop.png')), findsNothing, reason: 'a picture is with the pictures');
      await tap(tester, find.byKey(const Key('galleryPart-chats')));
      expect(here(find.text(c.title)), findsWidgets);
      expect(here(find.byKey(const Key('cloud-Dropbox'))), findsOneWidget);
      expect(here(find.textContaining('saved on this device shows here')), findsOneWidget);
      expect(here(find.textContaining('does not pay for your cloud storage')), findsNWidgets(2), reason: 'at the beginning and at the end');
      c.messages.first.files.removeRange(1, 3);
      world.w.docs.removeAt(0);
      world.w.changed();
      await tap(tester, find.byTooltip('Close').last);
      await menu(tester, more: false);
      // The device is played by the test: it takes the words and the files, and the test looks inside.
      final saved = <String, Uint8List>{};
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      saveForTests = (name, bytes) async {
        saved[name] = bytes;
        return true;
      };
      addTearDown(() {
        saveForTests = null;
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      Future<void> choose(Finder what) async {
        await tap(tester, find.byTooltip('Chat options').first);
        await tap(tester, find.byKey(const Key('copyChat')));
        for (final id in ['words', 'pictures', 'all']) {
          expect(find.byKey(Key('copy-$id')), findsOneWidget);
        }
        expect(find.textContaining('takes up about'), findsOneWidget);
        await tap(tester, what);
      }

      // The message at the bottom leaves again before the next try.
      Future<void> messageGone() async {
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
      }

      List<String> inside() => [for (final f in ZipDecoder().decodeBytes(saved.values.single).files) f.name];
      await choose(find.byKey(const Key('copy-words')));
      expect(copied, contains('Look at my shop'));
      expect(find.textContaining('words and sources are copied'), findsOneWidget);
      expect(saved, isEmpty);
      await messageGone();
      await choose(find.byKey(const Key('copy-pictures')));
      expect(saved.keys.single, endsWith('.zip'));
      expect(inside(), ['shop.png']);
      saved.clear();
      await messageGone();
      await choose(find.byKey(const Key('copy-all')));
      expect(inside(), containsAll([endsWith('.docx'), endsWith('.txt'), 'Files/shop.png']));
      saved.clear();
      copied = null;
      await messageGone();
      await choose(find.text('Cancel'));
      expect((saved.length, copied), (0, null));
      await close(tester, world);
    });

    test('an email opens with its words filled in, and nothing is lost', () {
      final app = Uri.parse(mailLink(MailPlace.app, to: ' ann@example.com, bo@example.com ', subject: 'Sale & more', words: 'Hello\n50% off + free tea?'));
      expect(app.scheme, 'mailto');
      expect(app.toString(), startsWith('mailto:ann@example.com,%20bo@example.com?'));
      expect(app.toString(), contains('subject=Sale%20%26%20more&body=Hello%0D%0A50%25%20off%20%2B%20free%20tea%3F'));
      for (final (place, host) in [(MailPlace.gmail, 'mail.google.com'), (MailPlace.outlook, 'outlook.live.com')]) {
        final link = Uri.parse(mailLink(place, to: 'ann@example.com', words: 'a&b=c'));
        expect(link.host, host);
        expect(link.queryParameters['to'], 'ann@example.com');
        expect(link.queryParameters['body'], 'a&b=c');
        expect(mailFits(place, mailLink(place, words: 'x' * 9000)), isFalse);
      }
    });

    for (final size in const [Size(320, 533), Size(1400, 950)]) {
      testWidgets('finished work can be emailed, ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        final doc = world.w.keepAnswer(world.w.current!, 'The sale starts on Saturday');
        await menu(tester, more: false);
        await tap(tester, find.byKey(const Key('workMenu')));
        await tap(tester, find.byKey(Key('download-${doc.id}')));
        await tap(tester, find.byKey(Key('email-${doc.id}')));
        expect(tester.takeException(), isNull);
        expect(tester.widget<TextField>(find.byKey(const Key('emailWords'))).controller!.text, contains('starts on Saturday'));
        await tester.scrollUntilVisible(find.byKey(const Key('mail-outlook')), 100, scrollable: find.descendant(of: find.byKey(const Key('board')), matching: find.byType(Scrollable)).first);
        await tap(tester, find.byKey(const Key('closeTool')));
        await close(tester, world);
      });
    }

    testWidgets('when the microphone is not allowed, Talk ends and says why', (tester) async {
      const device = MethodChannel('collabrater/device');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(device, (call) async => call.method == 'listen' ? throw PlatformException(code: 'not_allowed') : null);
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final world = await open(tester, signIn: true, talk: true);
      world.w.settings.voiceNoticeSeen = true;
      await tap(tester, find.byKey(const Key('talk')));
      expect(find.textContaining('allow the microphone'), findsOneWidget);
      expect(find.byKey(const Key('talkEnd')), findsNothing);
      await close(tester, world);
    });

    testWidgets('a second tap on the microphone keeps what was said', (tester) async {
      const device = MethodChannel('collabrater/device');
      final messenger = tester.binding.defaultBinaryMessenger;
      final hearing = Completer<String?>();
      final asked = <String>[];
      messenger.setMockMethodCallHandler(device, (call) async {
        asked.add(call.method);
        if (call.method == 'finishListening') hearing.complete('Half a sentence');
        return call.method == 'listen' ? await hearing.future : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final world = await open(tester, signIn: true, talk: true);
      world.w.settings.voiceNoticeSeen = true;
      await tester.tap(find.byKey(const Key('mic')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('mic')));
      await tester.pumpAndSettle();
      expect(asked, containsAllInOrder(['listen', 'finishListening']));
      expect(tester.widget<TextField>(find.byKey(const Key('message'))).controller!.text, 'Half a sentence');
      await close(tester, world);
    });

    for (final size in const [Size(320, 533), Size(360, 640), Size(411, 890)]) {
      testWidgets('Talk sends what is heard and listens again, at ${size.width.toInt()} wide', (tester) async {
        final heard = <String?>['Good morning', 'And tomorrow?', null];
        const device = MethodChannel('collabrater/device');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(device, (call) async => call.method == 'listen' ? heard.removeAt(0) : null);
        addTearDown(() => messenger.setMockMethodCallHandler(device, null));
        final world = await open(tester, size: size, signIn: true, talk: true);
        world.w.settings.watchdog = false;
        world.w.settings.voiceNoticeSeen = true;
        expect(find.text('Talk').hitTestable(), findsOneWidget, reason: 'Talk is one tap, not behind the microphone');
        await tester.tap(find.byKey(const Key('talk')));
        for (var i = 0; i < 1000 && (i < 3 || heard.isNotEmpty || world.w.busy); i++) {
          await tester.pump(const Duration(milliseconds: 5));
        }
        await tester.pumpAndSettle();
        final said = world.w.current!.messages;
        expect([for (final m in said) if (m.who == 'user') m.text], ['Good morning', 'And tomorrow?']);
        expect(said.where((m) => m.isAi), isNotEmpty);
        expect(find.byKey(const Key('talkEnd')), findsNothing, reason: 'silence ends the talk');
        expect(tester.takeException(), isNull);
        await close(tester, world);
      });
    }

    for (final size in const [Size(320, 533), Size(411, 890), Size(1400, 950)]) {
      testWidgets('the plus button has every tool, at ${size.width.toInt()} wide', (tester) async {
        final world = await open(tester, size: size, signIn: true);
        final w = world.w..settings.watchdog = false;
        Future<void> plus(String what) async {
          await tap(tester, find.byKey(const Key('plus')));
          await tap(tester, find.byKey(Key('plus-$what')));
        }

        for (final way in ['research', 'think', 'study', 'picture']) {
          await plus(way);
          expect(find.byKey(const Key('way')), findsOneWidget);
        }
        await tester.enterText(find.byKey(const Key('message')), 'A red bike');
        await tester.tap(find.byKey(const Key('send')));
        await tester.pumpAndSettle();
        expect(w.blockedBy, 'picture_key', reason: 'a picture needs a key of the user');
        expect(w.current!.messages, isEmpty);
        await tester.tap(find.descendant(of: find.byKey(const Key('way')), matching: find.byType(Icon)).last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('way')), findsNothing);
        await plus('research');
        await say(tester, world, 'Compare bike locks');
        expect(find.byKey(const Key('way')), findsNothing, reason: 'a tool is for one message');
        expect(w.current!.messages.where((m) => m.isAi), isNotEmpty);
        expect(w.current!.web, isTrue, reason: 'on from the start');
        await plus('web');
        expect(w.current!.web, isFalse);
        await plus('style');
        await tap(tester, find.byKey(const Key('style-friendly')));
        expect(w.settings.style, 'friendly');
        await plus('style');
        await tap(tester, find.byKey(const Key('style-short')));
        expect((w.settings.style, w.settings.length), ('', 'short'));
        await plus('project');
        await tap(tester, find.byType(SimpleDialogOption).first);
        await plus('editor');
        expect(find.byKey(const Key('editor')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await close(tester, world);
      });
    }

    test('downloads go in the right folder and replace nothing', () async {
      expect([
        folderFor('a.png', made: true), folderFor('a.JPG'), folderFor('a.docx'), folderFor('a.wav'), folderFor('a.mp4'), folderFor('a.collabrater'),
      ], ['Pictures/Created', 'Pictures/Added', 'Documents', 'Audio', 'Video', 'Backups']);
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      expect(freeName(folder, 'Plan.pdf').path, endsWith('/Plan.pdf'));
      File('${folder.path}/Plan.pdf').writeAsStringSync('1');
      File('${folder.path}/Plan (2).pdf').writeAsStringSync('2');
      expect(freeName(folder, 'Plan.pdf').path, endsWith('/Plan (3).pdf'));
    });

    test('ChatGPT and Gemini draw with the user’s own key, and a crisis is never drawn', () async {
      final asked = <String>[];
      var refuse = false;
      http.Client client() => MockClient((r) async {
            final google = r.url.host.contains('google');
            if (r.method == 'GET') {
              return http.Response(
                  jsonEncode(google
                      ? {'models': [for (final m in ['gemini-3.8-flash', 'gemini-3.1-flash-image', 'gemini-3.1-flash-lite-image', 'gemini-3-pro-image']) {'name': 'models/$m', 'supportedGenerationMethods': ['generateContent']}]}
                      : {'data': [for (final m in ['gpt-6.3-astra', 'gpt-image-2', 'gpt-image-2.5-flare', 'gpt-image-2.6-flare', 'gpt-image-2.6-sunburst', 'gpt-image-2-2026-04-21']) {'id': m}]}),
                  200);
            }
            if (r.body.contains('You check a chat for safety')) {
              return http.Response('data: {"type":"response.output_text.delta","delta":"{\\"level\\":\\"green\\",\\"category\\":\\"none\\"}"}\n\n', 200);
            }
            asked.add(google ? r.url.path : jsonDecode(r.body)['model'] as String);
            if (refuse) return http.Response('{"error":{"message":"Your organization must be verified to use the model"}}', 403);
            return http.Response(
                jsonEncode(google
                    ? {'candidates': [{'content': {'parts': [{'text': 'Here'}, {'inlineData': {'mimeType': 'image/png', 'data': 'AQID'}}]}}]}
                    : {'data': [{'b64_json': 'AQID'}]}),
                200);
          });
      final gemini = Gemini('k', client);
      expect((await gemini.draw('A bike')).$1, [1, 2, 3]);
      expect(asked.single, contains('gemini-3.1-flash-image:generateContent'));
      asked.clear();
      final w = await workspace(client: client);
      await w.addKey('chatgpt', 'secret-key-1234');
      w.settings.watchdog = false;
      final c = w.current!
        ..seats = [Seat('chatgpt')]
        ..lead = 'chatgpt';
      expect(await w.send('A red bike', way: 'picture'), isTrue);
      expect(asked, ['gpt-image-2.6-flare']);
      final made = c.messages.last.files.single;
      expect((made.made, made.name), (true, 'A red bike.png'));
      expect(made.bytes, [1, 2, 3]);
      expect(Attachment.fromJson(jsonDecode(jsonEncode(made.toJson()))).made, isTrue);
      refuse = true;
      await w.send('A blue bike', way: 'picture');
      expect(c.messages.last.problem, 'picture_verify');
      asked.clear();
      await w.send('test crisis', way: 'picture');
      expect(c.crisis, isTrue);
      expect(asked.where((m) => m.contains('image')), isEmpty);
    });

    testWidgets('Copy and Paste come in every language', (tester) async {
      for (final code in appLanguages.keys) {
        final seen = <String>[];
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(code),
          locale: localeFor(code),
          supportedLocales: appLocales,
          localizationsDelegates: languageDelegates,
          home: Builder(builder: (context) {
            final m = MaterialLocalizations.of(context);
            seen.addAll([m.copyButtonLabel, m.pasteButtonLabel, m.selectAllButtonLabel]);
            return const SizedBox();
          }),
        ));
        await tester.pumpAndSettle();
        expect(seen, isNotEmpty, reason: code);
        if (code != 'en') {
          expect(seen, isNot(contains('Copy')), reason: code);
          expect(seen, isNot(contains('Paste')), reason: code);
          expect(seen, isNot(contains('Select all')), reason: code);
        }
      }
    });

    test('someone else on the same device is asked for the terms too', () async {
      final w = await workspace();
      w.agree(agreementVersion, 'a@example.com');
      expect(w.mustAgree(agreementVersion, 'a@example.com'), isFalse);
      expect(w.mustTell(agreementVersion, 'a@example.com'), isTrue);
      expect(w.mustAgree(agreementVersion, 'b@example.com'), isTrue);
      expect(w.mustTell(agreementVersion, 'b@example.com'), isFalse);
      w.agreementKept();
      expect(w.mustTell(agreementVersion, 'a@example.com'), isFalse);
    });

    testWidgets('the legal notice shows who runs the app and the address', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: T.localizationsDelegates,
        supportedLocales: T.supportedLocales,
        home: Builder(builder: (context) => TextButton(onPressed: () => showLegalNotice(context), child: const Text('open'))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(businessAddress), findsOneWidget);
    });

    testWidgets('the user chooses the font in Settings, and it is kept', (tester) async {
      final world = await open(tester, signIn: true);
      String? font() => Theme.of(tester.element(find.byKey(const Key('message')))).textTheme.bodyMedium?.fontFamily;
      expect(font(), 'Atkinson Hyperlegible Next');
      await menu(tester);
      await tap(tester, find.byKey(const Key('settings')));
      final choice = find.ancestor(of: find.text('Clear and easy to read'), matching: find.byType(DropdownButtonFormField<String>));
      await tap(tester, choice);
      await tap(tester, find.text('Verdana').last);
      expect(font(), 'Verdana');
      expect(await world.store.read('font'), 'Verdana');
      expect(tester.takeException(), isNull);
      await close(tester, world);
    });

    testWidgets('a team job from the first question to finished work, on a phone', (tester) async {
      final world = await open(tester, size: const Size(411, 890), signIn: true);
      world.w.settings.watchdog = false;
      await tap(tester, find.byKey(const Key('teamJob')));
      expect(find.textContaining('What do we create?'), findsOneWidget);
      await say(tester, world, 'A flyer');
      expect(find.textContaining('What do you want to do?'), findsOneWidget);
      await say(tester, world, 'Sell bikes');
      Future<void> settle() async {
        for (var i = 0; i < 600 && (i < 3 || world.w.teamGoing); i++) {
          await tester.pump(const Duration(milliseconds: 5));
        }
        await tester.pump(const Duration(milliseconds: 300));
      }

      await settle();
      await tap(tester, find.byKey(const Key('runTeam')));
      await settle();
      expect(world.w.finished.single.title, 'A flyer');
      expect(find.byKey(const Key('editor')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(const Key('closeEditor')));
      await close(tester, world);
    });

    test('the mixer adds sounds in the right place and at the right loudness', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      Track sound(String name, int value, {int rate = mixRate, int channels = 1, double seconds = 1}) {
        final file = File('${folder.path}/$name')..writeAsBytesSync(Int16List.fromList(List.filled((rate * seconds).round() * channels, value)).buffer.asUint8List());
        return Track(name: name, path: file.path, rate: rate, channels: channels, length: seconds);
      }

      final out = '${folder.path}/out.wav';
      final a = sound('a', 1000), b = sound('b', 2000, rate: 22050, channels: 2)
        ..start = 1.5
        ..side = -1
        ..volume = .5;
      mixDown(([a.toMap(), b.toMap()], out));
      final bytes = File(out).readAsBytesSync();
      expect(ascii.decode(bytes.sublist(0, 4)), 'RIFF');
      final samples = ByteData.sublistView(bytes, 44);
      expect(samples.lengthInBytes, (2.5 * mixRate).round() * 4);
      int at(double second, int side) => samples.getInt16((second * mixRate).round() * 4 + side * 2, Endian.little);
      expect((at(.5, 0), at(.5, 1)), (1000, 1000));
      expect((at(1.2, 0), at(1.2, 1)), (0, 0));
      expect((at(2, 0), at(2, 1)), (1000, 0));
    });
  });

  test('replacing an AI keeps its place, job and lead, and says when history was cut', () async {
    final w = await workspace();
    w.settings.watchdog = false;
    final c = w.current!..seats = [Seat('gpt-oss', job: 'Lead it'), Seat('gemini-flash')];
    await w.send('hello');
    w.region = 'eu';
    w.replaceAi(c, 'gpt-oss', 'mistral-small');
    expect((c.seats.first.ai, c.seats.first.job, c.lead), ('mistral-small', 'Lead it', 'mistral-small'));
    expect(c.messages.reversed.take(2).map((m) => m.problem), ['joined', 'left']);
    c.messages.insert(0, Message(who: 'user', name: '', text: 'x' * 70000));
    await w.send('go on', to: 'mistral-small');
    await w.send('and on', to: 'mistral-small');
    expect(c.messages.where((m) => m.problem == 'partial'), hasLength(1));
  });

  test('a device in a language the app does not have gets English', () {
    expect(basicLocaleListResolution(const [Locale('ko', 'JP')], appLocales), const Locale('en'));
    expect(basicLocaleListResolution(const [Locale('de', 'AT')], appLocales), const Locale('de'));
    expect(appLocales.toSet(), AppLocalizations.supportedLocales.toSet());
  });

  testWidgets('a new person sees the first page in the language of the device, before any email is asked for', (tester) async {
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    for (final code in appLanguages.keys) {
      final device = localeFor(code);
      tester.platformDispatcher.localesTestValue = [device];
      final world = await open(tester);
      final words = await AppLocalizations.delegate.load(device);
      expect(find.text(words.welcomeTitle), findsOneWidget, reason: code);
      expect(find.text(words.create), findsOneWidget, reason: code);
      await close(tester, world);
    }
  });

  // ChatGPT's check, Jan 1, 2027: Next never downloads, whatever became of the voice.
  for (final (how, answer) in <(String, Future<int> Function())>[
    ('is still being put in place', () => Completer<int>().future),
    ('could not be put in place', () async => throw const FileSystemException('full')),
    ('is there', () async => 0),
    ('has to be downloaded', () async => 40),
  ]) {
  testWidgets('Next on the first page works at once and downloads nothing, while the voice $how', (tester) async {
    final before = insideVoice, slow = _SlowVoice(answer);
    insideVoice = slow;
    addTearDown(() => insideVoice = before);
    final store = MemoryStore();
    final session = s.Session(PracticeApi(store), store, practice: true, languageFirst: true);
    final w = Workspace(Vault(null, store), practice: true, practicePause: Duration.zero);
    addTearDown(w.dispose);
    await tester.pumpWidget(CollabRaterApp(key: UniqueKey(), session: session, workspace: w, speech: Speech()));
    await w.open();
    await session.begin();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('firstNext')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('email')), findsOneWidget);
    expect(slow.fetched, isEmpty);
  });
  }

  testWidgets('a new person picks the language first, and is asked only once', (tester) async {
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.platformDispatcher.localesTestValue = [const Locale('de', 'DE')];
    // Each screen test has a clock of its own, and it stops with the test. What the voice began under an earlier test's clock
    // would never end here, and the button waits for it.
    insideVoice = InsideVoice();
    final store = MemoryStore();
    final german = await AppLocalizations.delegate.load(const Locale('de')), greek = await AppLocalizations.delegate.load(const Locale('el'));
    Future<s.Session> start() async {
      final session = s.Session(PracticeApi(store), store, practice: true, languageFirst: true);
      final w = Workspace(Vault(null, store), practice: true, practicePause: Duration.zero);
      addTearDown(w.dispose);
      await tester.pumpWidget(CollabRaterApp(key: UniqueKey(), session: session, workspace: w, speech: Speech()));
      await w.open();
      await session.begin();
      await tester.pumpAndSettle();
      return session;
    }

    await start();
    expect(find.text(german.welcomeTitle), findsNothing);
    expect(find.text('Deutsch'), findsOneWidget, reason: 'the language of the device comes first');
    await tester.tap(find.byKey(const Key('firstLanguage')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ελληνικά').last);
    await tester.tap(find.text('Ελληνικά').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('firstNext'))).onPressed, isNotNull, reason: 'the button is ready');
    await tester.tap(find.byKey(const Key('firstNext')));
    await tester.pumpAndSettle();
    expect(find.text(greek.welcomeTitle), findsOneWidget);
    await start();
    expect(find.text(greek.welcomeTitle), findsOneWidget, reason: 'the next time it does not ask again');
  });

  group('Linux', () {
    test('without password storage, keys stay in a file only this user can open', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => _sweep(folder));
      final place = File('${folder.path}/new/keys.json');
      await Future.wait([KeyFile(place).write('a', '1'), KeyFile(place).write('b', '2')]);
      expect(await KeyFile(place).read('a'), '1');
      expect(await KeyFile(place).read('b'), '2');
      expect(place.statSync().modeString(), 'rw-------');
      await KeyFile(place).write('a', null);
      expect(await KeyFile(place).read('a'), isNull);
      expect(await KeyFile(place).read('b'), '2');
    }, skip: !Platform.isLinux);

    test('the list of voices is read right', () {
      final voices = linuxVoices('''
                      NAME                 LANGUAGE                  VARIANT
                 Afrikaans                       af                     none
         English (America)                    en-US                     none
    English (America)+Adam                    en-US                     none
   English (Great Britain)                    en-GB                     none
''');
      expect(voices.map((v) => v['name']), ['Afrikaans', 'English (America)', 'English (Great Britain)']);
      expect(nearVoices(voices, const Locale('en', 'GB')).first['name'], 'English (Great Britain)');
      expect(nearVoices(voices, const Locale('en', 'GB')), hasLength(2));
    });
  });
}
