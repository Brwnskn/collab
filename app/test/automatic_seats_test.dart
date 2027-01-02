import 'dart:io';

import 'package:collabrater/models.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('old settings migrate to one; zero persists and malformed values are safe', () {
    expect(Settings.fromJson({}).autoSeats, 1);
    expect(Settings.fromJson({'autoSeats': -4}).autoSeats, 0);
    expect(Settings.fromJson({'autoSeats': '3'}).autoSeats, 1);
    expect(Settings.fromJson((Settings()..autoSeats = 0).toJson()).autoSeats, 0);
  });

  test('one by default, zero and the device cap; saved conversations stay intact', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true);
    addTearDown(w.dispose);
    await w.open();
    expect(w.current!.seats.map((s) => s.ai), ['gpt-oss']);
    final old = w.current!..title = 'Saved';
    w.setAutoSeats(0);
    final empty = w.newChat();
    expect(empty.seats, isEmpty);
    expect(empty.lead, isEmpty);
    expect(old.seats.map((s) => s.ai), ['gpt-oss']);
    expect(await w.send('Do not send'), isFalse);
    expect(w.blockedBy, 'no_ai');
    expect(empty.messages, isEmpty);
    expect(w.busy, isFalse);
    await w.combine();
    expect(w.busy, isFalse);
    w.startTeam();
    expect(empty.team, isNull);
    expect(w.seat('gpt-oss'), isTrue);
    w.toggleAi(empty, 'gpt-oss');
    expect(empty.seats, isEmpty);
    expect(empty.lead, isEmpty);
    w.seatLimit = 3;
    w.setAutoSeats(100);
    expect(w.settings.autoSeats, 3);
    expect(w.newChat().seats, hasLength(3));
  });

  test('a paid-only key is never seated automatically but can be chosen manually', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true,
        makeClient: () => MockClient((r) async => http.Response(
          r.url.host.contains('groq')
            ? '{"data":[{"id":"openai/gpt-oss-20b"}]}'
            : '{"data":[{"id":"gpt-6-mini"}]}', 200)));
    addTearDown(w.dispose);
    await w.open();
    await w.addKey('chatgpt', 'synthetic-key');
    w.settings.team = ['chatgpt'];
    w.seatKeyed();
    expect(w.current!.seats, isEmpty);
    expect(w.seat('chatgpt'), isTrue);
    expect(w.current!.seats.single.ai, 'chatgpt');
    await w.addKey('gpt-oss', 'synthetic-key');
    w.setAutoSeats(w.seatLimit);
    expect(w.newChat(fresh: true).seats.map((s) => s.ai), ['gpt-oss']);
    w.setAutoSeats(0);
    expect(w.newChat(fresh: true).seats, isEmpty);
    w.seatKeyed();
    expect(w.current!.seats, isEmpty);
  });

  test('a second tap on New chat keeps the AIs that the user put at the empty table', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true);
    addTearDown(w.dispose);
    await w.open();
    final chat = w.newChat();
    expect(w.seat('mistral-small'), isTrue);
    expect(w.newChat(), same(chat));
    expect(chat.seats.map((s) => s.ai), ['gpt-oss', 'mistral-small']);
    // Nobody is left, so the next new chat begins as usual.
    w
      ..toggleAi(chat, 'gpt-oss')
      ..toggleAi(chat, 'mistral-small');
    expect(w.newChat().seats, hasLength(1));
  });

  test('after a restart the app still knows who seated the AIs at an empty table', () async {
    for (final chosen in [false, true]) {
      final store = MemoryStore(), folder = await Directory.systemTemp.createTemp();
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/work');
      final w = Workspace(Vault(file, store), practice: true);
      addTearDown(w.dispose);
      await w.open();
      if (chosen) expect(w.seat('mistral-small'), isTrue);
      w.changed(now: true);
      expect(await w.settle(), isTrue);
      final again = Workspace(Vault(file, store), practice: true);
      addTearDown(again.dispose);
      await again.open();
      expect(again.current!.seats, hasLength(chosen ? 2 : 1));
      again.setAutoSeats(0);
      expect(again.newChat().seats.map((s) => s.ai), chosen ? ['gpt-oss', 'mistral-small'] : isEmpty);
    }
  });

  test('scheduled work for the whole table leaves no empty chat behind when nobody is seated by itself', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: Duration.zero);
    addTearDown(w.dispose);
    await w.open();
    w.setAutoSeats(0);
    final before = w.chats.length, job = Scheduled(text: 'Morning news', at: DateTime.now().add(const Duration(days: 1)));
    w.schedule(job);
    expect(await w.runDue(only: job), isTrue);
    expect(job.ok, isFalse);
    expect(w.chats, hasLength(before));
  });

  test('selected zero survives a local save and reopen', () async {
    final store = MemoryStore(), folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/work');
    final w = Workspace(Vault(file, store), practice: true);
    addTearDown(w.dispose);
    await w.open();
    w.setAutoSeats(0);
    w.newChat();
    expect(await w.settle(), isTrue);
    final reopened = Workspace(Vault(file, store), practice: true);
    addTearDown(reopened.dispose);
    await reopened.open();
    expect(reopened.settings.autoSeats, 0);
    expect(reopened.current!.seats, isEmpty);
  });
}
