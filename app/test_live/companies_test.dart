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
    final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true);
    addTearDown(w.dispose);
    final heard = <String, String>{};
    final own = [...keyPages.keys.where((a) => a != 'ollama')];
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
      print('$id says: ${heard[id]}');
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
  }, timeout: const Timeout(Duration(minutes: 20)));
}
