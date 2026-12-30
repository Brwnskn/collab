// From ChatGPT's repair of Dec 29, 2026, and the second ear.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collabrater/board.dart';
import 'package:collabrater/gallery.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/speech.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/voice.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';

Attachment gif(String name) => Attachment(
    name: name, mime: 'image/gif', bytes: base64Decode('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7'));
Message fileMessage(Attachment f) => Message(who: 'user', name: '', files: [f]);

void main() {
  test('a language is only promised when its ear is there', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final without = InsideVoice(folder: folder.path);
    await without.here;
    expect([for (final l in ['en', 'de', 'hi']) without.hears(l)], [true, false, false]);
    for (final p in worldParts) {
      File('${folder.path}/$p').writeAsStringSync('1');
    }
    final withIt = InsideVoice(folder: folder.path);
    await withIt.here;
    expect([for (final l in ['en', 'de', 'et', 'hi', 'ga', 'zh']) withIt.hears(l)], [true, true, false, false, false, false]);
  });

  test('common board and public GIF search never include private attachments', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true);
    await w.open();
    addTearDown(w.dispose);
    final c = w.current!;
    final public = gif('Happy-cat.gif'), secret = gif('Private-cat.gif');
    c.messages.add(fileMessage(public));
    c.privates['chatgpt'] = [fileMessage(secret)];
    expect(sourceFiles(w), contains(public));
    expect(sourceFiles(w), isNot(contains(secret)));
    expect(galleryPictures([c], includePrivate: false), [public]);
    expect(matchingGifs([c], 'CAT'), [public]);
    expect(matchingGifs([c], 'private'), isEmpty);
    expect(matchingGifs([c], 'cat', privateAi: 'chatgpt'), [secret]);
    expect(matchingGifs([c], 'cat', privateAi: 'claude'), isEmpty);
    c.temporary = true;
    expect(matchingGifs([c], ''), isEmpty);
    final invalid = Attachment(name: 'wrong.gif', mime: 'image/gif', bytes: Uint8List.fromList([1, 2, 3]));
    expect(isGif(invalid), isFalse);
  });

  test('stopping while voice synthesis is pending prevents delayed playback', () async {
    final pending = Completer<Uint8List?>();
    final started = Completer<void>();
    var played = 0;
    final speech = Speech();
    speech.own = (
      make: (text, who) {
        if (!started.isCompleted) started.complete();
        return pending.future;
      },
      play: (sound, speed) async { played++; return true; },
      stop: () async {},
    );
    final reading = speech.read([(ai: 'chatgpt', text: 'This is the first answer.')],
        team: ['chatgpt'], chosen: {}, speed: 1);
    await started.future.timeout(const Duration(seconds: 2));
    await speech.stop();
    pending.complete(Uint8List.fromList([1, 2, 3]));
    await reading.timeout(const Duration(seconds: 2));
    expect(played, 0);
    expect(speech.speaking.value, isNull);
  });

  test('stop during native shutdown prevents stale read from starting', () async {
    final pending = Completer<void>();
    var stops = 0, syntheses = 0;
    final speech = Speech();
    speech.own = (
      make: (text, who) async { syntheses++; return null; },
      play: (sound, speed) async => true,
      stop: () { stops++; return stops == 1 ? pending.future : Future<void>.value(); },
    );
    final reading = speech.read([(ai: 'chatgpt', text: 'An interrupted answer.')],
        team: ['chatgpt'], chosen: {}, speed: 1);
    await speech.stop();
    pending.complete();
    await reading.timeout(const Duration(seconds: 2));
    expect(syntheses, 0);
  });
}
