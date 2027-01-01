import 'dart:io';

import 'package:collabrater/api.dart';
import 'package:collabrater/relay.dart';
import 'package:collabrater/session.dart' as s;
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// The app and the server together, with pretend AIs. Start the server first:
/// `npm start > server.log` in the server folder, then run this with SERVER_LOG set to that file.
void main() {
  final log = File(Platform.environment['SERVER_LOG']!);
  final server = Uri.parse('http://localhost:8787');

  Future<(s.Session, Workspace)> join(String email) async {
    final session = s.Session(HttpApi(server), MemoryStore());
    final w = Workspace(Vault(null, MemoryStore()), onUnderage: session.blockForAge)
      ..relay = Relay(server, () => session.token, http.Client.new);
    session.addListener(() => w.applyAccount(session.account));
    await w.open();
    addTearDown(w.dispose);
    await session.begin();
    await session.createAccount(const Birth(1965, 5), email);
    expect(session.error?.name, isNull);
    expect(session.step, s.Step.notice);
    await session.acceptNotice('es');
    expect(session.step, s.Step.code);
    expect(session.error?.name, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final codes = RegExp(r'\b\d{6}\b').allMatches(await log.readAsString());
    await session.submitCode(codes.last[0]!, 'Windows');
    expect(session.step, s.Step.account);
    return (session, w);
  }

  test('sign up, chat with the built-in AIs, and be counted by the server', () async {
    final (session, w) = await join('one@example.com');
    expect(await log.readAsString(), contains('Tu código de CollabRater'), reason: 'the email comes in the language of the app');
    expect((w.country, w.region, w.cents), ('US', 'us', 500));
    expect(await w.send('hello'), isTrue);
    expect(w.current!.messages.map((m) => m.problem), everyElement(isNull));
    expect(w.current!.messages[1].text, 'Pretend answer from gpt-oss.');
    expect(w.usage.messages, 1);
    await w.combine();
    expect(w.current!.messages.last.who, 'combined');
    expect(w.usage.messages, 1);
    expect(await w.send('test threat'), isFalse);
    expect(w.blockedBy, 'safety_harm');
    expect(await w.send('test crisis'), isTrue);
    expect(w.current!.crisis, isTrue);
    await session.report('someone@example.com');
    await session.deleteAccount();
    expect(session.step, s.Step.deleted);
  });

  test('someone who says they are under 18 is blocked by the server too', () async {
    final (session, w) = await join('two@example.com');
    expect(await w.send('test under 18'), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(session.step, s.Step.blocked);
    await expectLater(HttpApi(server).me(session.token!), throwsA(isA<ApiError>()));
  });
}
