import 'dart:convert';
import 'dart:io';

import 'package:collabrater/ai.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Asks the real AI companies, for free, with a made-up key. The right answer is that the key is wrong.
/// Not part of the ordinary tests: those never leave the computer they run on.
void main() {
  test('every real AI company answers', () async {
    final raw = _Raw();
    final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, makeClient: () => raw);
    addTearDown(w.dispose);
    final heard = <String, String>{};
    // Gemini Flash only exists in the practice copy, and nobody can give a key for it. Google is asked as 'gemini'.
    final own = [...keyPages.keys.where((a) => !const {'ollama', 'gemini-flash'}.contains(a))];
    for (final id in {...own, for (final a in fieldAis) a.id}) {
      try {
        await w.addKey(id, 'not-a-real-key', trial: true).timeout(const Duration(seconds: 40));
        heard[id] = 'accepted';
      } on AiProblem catch (e) {
        heard[id] = e.name;
      } catch (e) {
        heard[id] = e.runtimeType.toString();
      }
      // ignore: avoid_print
      print('$id says: ${heard[id]}${heard[id] == 'bad_key' ? '' : ' · ${raw.last}'}');
    }
    // OpenRouter shows its models to everyone, so there it can also be seen whether an AI is still offered.
    for (final a in fieldAis.where((a) => a.from == 'openrouter')) {
      try {
        heard[a.id] = '${heard[a.id]}, offers ${(await keyedAi(a.id, 'not-a-real-key', http.Client.new).models()).take(2).join(' ')}';
      } catch (e) {
        heard[a.id] = '${heard[a.id]}, NOTHING OFFERED';
      }
    }
    // What each one said is kept, so a dead address can't hide.
    File('/tmp/heard.json').writeAsStringSync(jsonEncode(heard));
    expect({for (final id in own) if (id != 'sea-lion' && heard[id] != 'bad_key') id: heard[id]}, isEmpty);
    // One that its company has closed has to leave the list for everybody.
    expect([for (final e in heard.entries) if (e.value.startsWith('gone')) e.key], isEmpty);
  }, timeout: const Timeout(Duration(minutes: 20)));
}

/// Keeps the beginning of the last answer, so an answer that the app can't read can be looked at. The key is made up, so there is nothing to hide.
class _Raw extends http.BaseClient {
  String last = '';
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final client = http.Client();
    try {
      final answer = await client.send(request);
      final bytes = await answer.stream.toBytes();
      final text = utf8.decode(bytes, allowMalformed: true).replaceAll(RegExp(r'\s+'), ' ');
      last = '${request.method} ${request.url.path} ${answer.statusCode} ${text.length > 300 ? text.substring(0, 300) : text}';
      return http.StreamedResponse(Stream.value(bytes), answer.statusCode, headers: answer.headers, reasonPhrase: answer.reasonPhrase, request: answer.request);
    } finally {
      client.close();
    }
  }
}
