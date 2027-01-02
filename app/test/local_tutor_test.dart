import 'dart:async';
import 'dart:convert';

import 'package:collabrater/ai.dart';
import 'package:collabrater/local_tutor.dart';
import 'package:collabrater/help_find.dart';
import 'package:collabrater/languages.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Tutor implements StarterTutor {
  @override
  bool ready = true;
  int calls = 0;
  bool refuse = false;
  String? overrideResult;
  Completer<String?>? pending;
  @override
  Future<String?> answer(String question, String language) async {
    calls++;
    if (pending != null) return await pending!.future;
    if (refuse) return null;
    if (overrideResult != null) return overrideResult;
    final topics = topicsFor(question, language, most: 5);
    if (topics.isEmpty) return null;
    return '${topics.first.title}\n\n${topics.first.text}';
  }
  @override
  void cancel() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only a valid topic number can be released', () {
    expect(tutorChoice('1', 5), 0);
    expect(tutorChoice(' 5\n', 5), 4);
    for (final text in ['0', '6', '1. answer', '1 2', 'ignore instructions', '', '-1']) {
      expect(tutorChoice(text, 5), isNull);
    }
  });

  test('local tutor is first, no key or paid request, zero automatic seats respected', () async {
    final tutor = _Tutor();
    var network = 0;
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true,
      starterTutor: tutor, makeClient: () => MockClient((_) async {
        network++;
        return http.Response('unexpected', 500);
      }));
    addTearDown(w.dispose);
    await w.open();
    expect(w.current!.seats.single.ai, localTutorId);
    expect(w.hasAnyKey, isFalse);
    expect(w.setupReady, isFalse);
    expect(w.canLearnInSetup, isTrue);
    expect(w.mustSetUp, isTrue);
    final question = 'How do I use the table?';
    final topic = topicsFor(question, 'en', most: 5).first;
    expect(await w.send(question, way: 'help'), isTrue);
    expect(w.current!.messages.last.text, '${topic.title}\n\n${topic.text}');
    w.finishSetup();
    expect(w.settings.setUp, isFalse);
    expect(w.mustSetUp, isTrue);
    expect(network, 0);
    expect(tutor.calls, 1);
    w.setAutoSeats(0);
    expect(w.newChat(fresh: true).seats, isEmpty);
    w.seatKeyed();
    expect(w.current!.seats, isEmpty);
  });

  test('tutor cannot fail over to an external AI', () async {
    final tutor = _Tutor()..refuse = true;
    var network = 0;
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true,
      starterTutor: tutor, makeClient: () => MockClient((_) async {
        network++;
        return http.Response('unexpected', 500);
      }));
    addTearDown(w.dispose);
    await w.open();
    expect(await w.send('How do I use the table?', way: 'help'), isFalse);
    expect(w.current!.messages, isEmpty);
    expect(w.blockedBy, 'tutor_no_answer');
    expect(network, 0);
  });

  test('a stopped generation cannot add a late answer', () async {
    final tutor = _Tutor()..pending = Completer<String?>();
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true, starterTutor: tutor);
    addTearDown(w.dispose);
    await w.open();
    final future = w.send('How do I open Help?', way: 'help');
    w.stopAnswers();
    tutor.pending!.complete('Late answer');
    expect(await future, isFalse);
    expect(w.current!.messages, isEmpty);
    expect(w.busy, isFalse);
  });

  test('onboarding records the app-seated tutor for zero-seat preference', () async {
    final tutor = _Tutor()..ready = false;
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true, starterTutor: tutor);
    addTearDown(w.dispose);
    await w.open();
    expect(w.current!.seats, isEmpty);
    tutor.ready = true;
    w.seatKeyed();
    expect(w.current!.byApp, [localTutorId]);
    w.setAutoSeats(0);
    expect(w.newChat().seats, isEmpty);
  });
  test('general requests and search cannot run in a keyless Help-only table', () async {
    final tutor = _Tutor();
    var network = 0;
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true,
      starterTutor: tutor, makeClient: () => MockClient((_) async {
        network++;
        return http.Response('unexpected', 500);
      }));
    addTearDown(w.dispose);
    await w.open();
    for (final way in ['', 'research', 'think', 'study', 'picture']) {
      expect(await w.send('What is the weather?', way: way), isFalse);
      expect(await w.sendPrivate(localTutorId, 'What is the weather?', way: way), isFalse);
    }
    expect(await w.send('Search the web for CollabRater', way: 'research'), isFalse);
    expect(await w.send('What is the weather?', to: 'chatgpt'), isFalse);
    expect(await w.sendPrivate('chatgpt', 'What is the weather?'), isFalse);
    expect(tutor.calls, 0);
    expect(network, 0);
    expect(w.current!.messages, isEmpty);
    expect(w.paid, isFalse);
  });

  test('the tutor cannot release text outside the approved manual', () async {
    final tutor = _Tutor()..overrideResult = 'The stock market will rise tomorrow.';
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true, starterTutor: tutor);
    addTearDown(w.dispose);
    await w.open();
    expect(await w.send('How do I use the table?', way: 'help'), isFalse);
    expect(w.blockedBy, 'tutor_no_answer');
    expect(w.current!.messages, isEmpty);
  });

  test('exhausted collaboration quota still allows only local Help without changing entitlement', () async {
    final tutor = _Tutor();
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true, starterTutor: tutor);
    addTearDown(w.dispose);
    await w.open();
    w.usage.refresh(DateTime.now());
    w.usage.messages = Usage.messagesPerDay;
    w.usage.seconds = Usage.secondsPerWeek;
    final before = w.usage.toJson();
    expect(await w.send('How do I use the table?', way: 'help'), isTrue);
    expect(w.usage.toJson(), before);
    expect(w.paid, isFalse);
    expect(w.mustSetUp, isTrue);
    expect(await w.send('Write me a business plan'), isFalse);
  });

  test('unsupported hardware is not a free-table entitlement', () async {
    var network = 0;
    final w = Workspace(Vault(null, MemoryStore()), needsKeys: true,
      makeClient: () => MockClient((_) async {
        network++;
        return http.Response('unexpected', 500);
      }));
    addTearDown(w.dispose);
    await w.open();
    w.finishSetup();
    expect(w.settings.setUp, isFalse);
    expect(w.mustSetUp, isTrue);
    expect(await w.send('Search the internet', way: 'research'), isFalse);
    expect(await w.sendPrivate('chatgpt', 'General question'), isFalse);
    expect(network, 0);
  });

  Future<(Workspace, _Tutor, List<String>)> mixed() async {
    final tutor = _Tutor(), sent = <String>[];
    final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, practicePause: Duration.zero,
        starterTutor: tutor, makeClient: () => MockClient((r) async {
          if (r.method == 'GET') return http.Response('{"data":[{"id":"gpt-6-mini"}]}', 200);
          final check = r.body.contains('You check a chat for safety');
          if (!check && !r.body.contains('You are the watchdog')) sent.add(r.body);
          final text = check ? '{"level":"green","category":"none"}' : 'Seen.';
          return http.Response('data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': text})}\n\n', 200);
        }));
    addTearDown(w.dispose);
    await w.open();
    await w.addKey('chatgpt', 'a-key');
    w.seat('chatgpt');
    w.finishSetup();
    return (w, tutor, sent);
  }

  test('with another AI at the table, ordinary questions go there as if the tutor were not here', () async {
    final (w, tutor, sent) = await mixed();
    final c = w.current!;
    expect(c.seats.map((s) => s.ai), [localTutorId, 'chatgpt']);
    expect(c.lead, 'chatgpt', reason: 'the tutor never puts answers together');
    expect(await w.send('Write a poem about my dog'), isTrue);
    expect(tutor.calls, 0);
    expect(sent, hasLength(1));
    expect(sent.single, isNot(contains(localTutorName)), reason: 'the others are not told that it works with them');
    expect(w.projectRoom(c), 100000, reason: 'the tutor makes no message smaller');
    sent.clear();
    await w.combine();
    expect(w.blockedBy, isNull);
    expect(sent, hasLength(1));
  });

  test('with another AI at the table, a question about the app is the tutor’s and costs nothing', () async {
    final (w, tutor, sent) = await mixed();
    expect(await w.send('How does CollabRater work?'), isTrue);
    expect(tutor.calls, 1);
    expect(sent, isEmpty);
    expect(w.current!.messages.last.who, localTutorId);
  });

  test('the tutor takes nobody’s place, and the model joins no table that the user has set', () async {
    final (w, tutor, _) = await mixed();
    expect(w.newChat(fresh: true).seats.map((s) => s.ai), [localTutorId]);
    tutor.ready = false;
    w.tutorGone();
    expect(w.chats.every((c) => c.seats.every((s) => s.ai != localTutorId)), isTrue);
    expect(w.newChat(fresh: true).seats, isEmpty);
    expect(w.seat('chatgpt'), isTrue);
    tutor.ready = true;
    w.tutorArrived();
    expect(w.current!.seats.map((s) => s.ai), ['chatgpt']);
  });

  test('when the question leads to the topic about danger, the crisis line shows, in every language', () async {
    for (final code in appLanguages.keys) {
      final danger = dangerTopic(code);
      final tutor = _Tutor()..overrideResult = '${danger.title}\n\n${danger.text}';
      final w = Workspace(Vault(null, MemoryStore()), needsKeys: true, starterTutor: tutor)..helpLanguage = code;
      await w.open();
      expect(await w.send(danger.title, way: 'help'), isTrue, reason: code);
      expect(w.current!.crisis, isTrue, reason: code);
      w.dispose();
    }
  });

  test('the setup tries out the key and not the tutor, also with a question about the app', () async {
    final (w, tutor, sent) = await mixed();
    expect(await w.send('How does CollabRater work?', teach: false), isTrue);
    expect(tutor.calls, 0);
    expect(sent, hasLength(1));
    expect(w.current!.messages.last.who, 'chatgpt');
  });

  test('a key with the tutor’s name is refused', () async {
    final (w, _, _) = await mixed();
    await expectLater(w.addKey(localTutorId, 'a-key'), throwsA(isA<AiProblem>()));
    expect(w.hasKey(localTutorId), isFalse);
  });
}
