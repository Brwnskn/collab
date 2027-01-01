import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ai.dart';
import 'models.dart';

/// The server's answer before a message goes to the built-in AIs.
class Turn {
  const Turn(this.result, {this.id, this.care = false, this.usage});

  /// ok, hours, messages, hate, harm or underage
  final String result;
  final String? id;

  /// The person may be going through something hard, so help stays in view.
  final bool care;
  final Json? usage;
}

/// Reaches the built-in AIs through CollabRater's own server, which keeps none of the words.
class Relay {
  Relay(this.server, this.token, this._makeClient);
  final Uri server;
  final String? Function() token;
  final ClientMaker _makeClient;

  static int get offset => DateTime.now().timeZoneOffset.inMinutes;

  http.Request _request(String path, Json body) => http.Request('POST', server.resolve(path))
    ..headers.addAll({'content-type': 'application/json', 'authorization': 'Bearer ${token() ?? ''}'})
    ..body = jsonEncode(body);

  static AiProblem _problem(String body) {
    String? name;
    try {
      name = (jsonDecode(body) as Map)['error'] as String?;
    } catch (_) {
      // Not from our server, for example a page from a hotel's sign-in screen.
    }
    return AiProblem(switch (name) {
      'limit' || 'slow_down' => 'limit',
      'not_open' || 'declined' || 'signed_out' || 'safety_failed' => name!,
      'too_large' => 'cannot_read',
      _ => 'failed',
    });
  }

  Future<Json> _call(String path, Json body) async {
    final client = _makeClient();
    try {
      final http.Response response;
      try {
        response = await client.send(_request(path, body)).then(http.Response.fromStream).timeout(const Duration(seconds: 60));
      } catch (_) {
        throw const AiProblem('offline');
      }
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (response.statusCode != 200) throw _problem(text);
      try {
        return (jsonDecode(text) as Map).cast<String, dynamic>();
      } catch (_) {
        throw const AiProblem('failed');
      }
    } finally {
      client.close();
    }
  }

  /// [own] is how many messages went out today with the user's own keys. Only the number, never the words.
  Future<Turn> turn(String text, {int own = 0}) async {
    final j = await _call('/v1/turn', {'text': text, 'offset': offset, 'own': own});
    return Turn('${j['result']}',
        id: j['turn'] as String?, care: j['care'] == true, usage: (j['usage'] as Map?)?.cast<String, dynamic>());
  }

  /// Says the user is still here, and returns how much free time is used.
  Future<Json> active() => _call('/v1/active', {'offset': offset});

  /// Whether an answer breaks the rules. An answer from the server without a clear yes or no is no check.
  Future<bool> shouldRemove(String turn, String text) async =>
      switch ((await _call('/v1/check', {'turn': turn, 'text': text}))['remove']) {
        final bool remove => remove,
        _ => throw const AiProblem('failed'),
      };

  Ai ai(String id, String turn, ClientMaker makeClient) => _RelayAi(this, id, turn, makeClient);
}

class _RelayAi extends Ai {
  _RelayAi(this.relay, this.id, this.turn, this.makeClient);
  final Relay relay;
  final String id;
  final String turn;
  final ClientMaker makeClient;

  @override
  Stream<AiPart> send(AiRequest r) async* {
    // The built-in AIs read words. Pictures and scanned files need an AI on the user's own key.
    if (r.files.any((f) => f.text == null)) throw const AiProblem('cannot_read');
    final client = makeClient();
    try {
      final http.StreamedResponse response;
      try {
        response = await client
            .send(relay._request('/v1/chat', {
              'turn': turn,
              'ai': id,
              'system': r.system,
              'text': KeyedAi.withFiles(r),
              'maxTokens': r.maxTokens,
              if (r.creativity != null) 'creativity': r.creativity,
            }))
            .timeout(const Duration(seconds: 60));
      } catch (_) {
        throw const AiProblem('offline');
      }
      if (response.statusCode != 200) throw Relay._problem(await response.stream.bytesToString());
      final lines =
          response.stream.timeout(const Duration(seconds: 90)).transform(utf8.decoder).transform(const LineSplitter());
      var finished = false;
      try {
        await for (final line in lines) {
          if (!line.startsWith('data:')) continue;
          final e = (jsonDecode(line.substring(5)) as Map).cast<String, dynamic>();
          if (e['error'] != null) throw Relay._problem(jsonEncode(e));
          finished = finished || e['done'] == true;
          yield AiPart(
              text: e['text'] as String? ?? '', inTokens: (e['inTokens'] as num?)?.toInt(), outTokens: (e['outTokens'] as num?)?.toInt());
        }
      } on AiProblem {
        rethrow;
      } catch (_) {
        throw const AiProblem('offline');
      }
      // A cut connection must not look like a complete answer.
      if (!finished) throw const AiProblem('offline');
    } finally {
      client.close();
    }
  }
}
