// From ChatGPT's repair of Dec 29, 2026, and the second ear.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collabrater/board.dart';
import 'package:collabrater/device.dart';
import 'package:collabrater/gallery.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/packs.dart';
import 'package:collabrater/speech.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/ui.dart' show adultSite;
import 'package:collabrater/vault.dart';
import 'package:collabrater/voice.dart';
import 'package:collabrater/workspace.dart';
import 'package:collabrater/l10n/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Attachment gif(String name) => Attachment(
    name: name, mime: 'image/gif', bytes: base64Decode('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7'));
Message fileMessage(Attachment f) => Message(who: 'user', name: '', files: [f]);

void main() {
  test('a language is only promised when its ear is there', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final without = InsideVoice(folder: folder.path);
    await without.here;
    expect([for (final l in ['en', 'de', 'hi']) without.hears(l)], [false, false, false]);
    for (final p in [...earParts, ...worldParts]) {
      File('${folder.path}/$p').writeAsStringSync('1');
    }
    final withIt = InsideVoice(folder: folder.path);
    await withIt.here;
    expect([for (final l in ['en', 'de', 'et', 'hi', 'ga', 'zh', 'bn', 'ko']) withIt.hears(l)], [true, true, true, true, true, true, false, false]);
    for (final p in bengaliParts) {
      File('${folder.path}/$p').writeAsStringSync('1');
    }
    final all = InsideVoice(folder: folder.path);
    await all.here;
    // Every language the app is in. A new one without an ear must not slip through.
    expect([for (final l in AppLocalizations.supportedLocales) if (!all.hears(l.languageCode)) '$l'], isEmpty);
  });

  test('the second ear is set to Hindi and back, and an unknown ear is left alone', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    File file(String name) => File('${folder.path}/$name');
    file('world-letters-normal.bin').writeAsBytesSync([1, 2, 3, 4]);
    file('world-letters-hindi.bin').writeAsBytesSync([1, 9, 3, 8]);
    final ear = file('world-ear.onnx')..writeAsBytesSync([7, 7, 1, 2, 3, 4, 7]);
    setLetters(folder.path, hindi: true, at: 2);
    expect(ear.readAsBytesSync(), [7, 7, 1, 9, 3, 8, 7]);
    setLetters(folder.path, hindi: false, at: 2);
    expect(ear.readAsBytesSync(), [7, 7, 1, 2, 3, 4, 7]);
    // The app was closed half way through.
    ear.writeAsBytesSync([7, 7, 1, 9, 3, 4, 7]);
    setLetters(folder.path, hindi: false, at: 2);
    expect(ear.readAsBytesSync(), [7, 7, 1, 2, 3, 4, 7]);
    ear.writeAsBytesSync([7, 7, 1, 5, 3, 4, 7]);
    expect(() => setLetters(folder.path, hindi: true, at: 2), throwsStateError);
    expect(ear.readAsBytesSync(), [7, 7, 1, 5, 3, 4, 7]);
    expect(() => setLetters(folder.path, hindi: true, at: 5), throwsStateError);
  });

  test('a pack from Google Play: where it is, how far it is, and that it can not be had', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const device = MethodChannel('collabrater/device');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    Object? answer;
    messenger.setMockMethodCallHandler(device, (call) async {
      expect([call.method, call.arguments], ['pack', {'name': 'ear_world'}]);
      return answer;
    });
    answer = {'got': 91000000, 'all': 365000000};
    expect(await packState('ear_world'), (place: null, got: 91, all: 365));
    answer = {'place': '/packs/ear_world'};
    expect((await packState('ear_world'))!.place, '/packs/ear_world');
    answer = {'failed': true};
    expect(await packState('ear_world'), isNull);
  });

  test('no way to an adult site, and any other link opens, also when nobody answers', () async {
    Future<bool> ask(Future<http.Response> Function(http.Request) answer) => adultSite('example.test', client: () => MockClient(answer));
    late Uri asked;
    expect(await ask((r) async {
      asked = r.url;
      return http.Response('{"Status":0,"Answer":[{"name":"example.test","type":1,"TTL":60,"data":"0.0.0.0"}]}', 200);
    }), isTrue);
    expect((asked.host, asked.queryParameters['name']), ('family.cloudflare-dns.com', 'example.test'));
    expect(await ask((r) async => http.Response('{"Status":0,"Answer":[{"name":"example.test","type":1,"TTL":60,"data":"93.184.215.14"}]}', 200)), isFalse);
    expect(await ask((r) async => http.Response('{"Status":3}', 200)), isFalse);
    expect(await ask((r) async => http.Response('', 500)), isFalse);
    expect(await ask((r) async => throw http.ClientException('no connection')), isFalse);
  });

  group('packs the app fetches itself', () {
    late Directory folder;
    late String list;
    const first = [1, 2, 3, 4], second = [5, 6];
    Future<String> print(List<int> bytes) async =>
        [for (final b in (await Sha256().hash(bytes)).bytes) b.toRadixString(16).padLeft(2, '0')].join();
    setUp(() async {
      folder = await Directory.systemTemp.createTemp();
      list = 'from https://voices.test/2\nvoice_ga/voice-ga.onnx.aaa 4 ${await print(first)}\nvoice_ga/voice-ga.onnx.aab 2 ${await print(second)}\n';
    });
    tearDown(() => folder.delete(recursive: true));
    WebPacks packs(MockClientHandler answer) => WebPacks.read(list, client: () => MockClient(answer), wait: Duration.zero)!;
    http.Response good(http.Request r) => http.Response.bytes(r.url.path.endsWith('.aaa') ? first : second, 200);
    File file() => File('${folder.path}/voice-ga.onnx');

    test('a list from Google Play is none of these, and says how large each pack is, so the app can ask first', () {
      const list = 'ear_world 455\nvoice_ga 64\n';
      expect(WebPacks.read(list), isNull);
      expect(InsideVoice.playSizes(list), {'ear_world': 455, 'voice_ga': 64});
      expect(InsideVoice.playSizes(''), isEmpty);
      // What makes the list writes the size beside each name.
      expect(File('../tools/make_packs.sh').readAsStringSync(), contains(r'echo "$name $(du -sm "$into" | cut -f 1)" >> $voice/packs.txt'));
    });

    test('the pieces are put together in order, from the right address', () async {
      final asked = <String>[], told = <(int, int)>[];
      final p = packs((r) async {
        asked.add('${r.url}');
        return good(r);
      });
      expect([p.names, p.sizeOf('voice_ga')], [{'voice_ga'}, 6]);
      expect(await p.fetch('voice_ga', folder.path, (got, all) => told.add((got, all))), isTrue);
      expect(file().readAsBytesSync(), [...first, ...second]);
      expect(asked, ['https://voices.test/2/voice_ga/voice-ga.onnx.aaa', 'https://voices.test/2/voice_ga/voice-ga.onnx.aab']);
      expect(told.last, (6, 6));
    });

    test('after a broken download it goes on from there, and a half piece is taken off', () async {
      expect(await packs((r) async => r.url.path.endsWith('.aaa') ? good(r) : http.Response('', 503)).fetch('voice_ga', folder.path, (_, __) {}), isFalse);
      file().writeAsBytesSync([9], mode: FileMode.append);
      final asked = <String>[];
      final again = packs((r) async {
        asked.add(r.url.pathSegments.last);
        return good(r);
      });
      expect(await again.fetch('voice_ga', folder.path, (_, __) {}), isTrue);
      expect(asked, ['voice-ga.onnx.aab']);
      expect(file().readAsBytesSync(), [...first, ...second]);
    });

    test('a yes to one language is no yes to another that shares its ear, and it ends when that language is complete', () async {
      final hindi = VoiceYes(folder.path, 'hi'), french = VoiceYes(folder.path, 'fr');
      await hindi.say();
      expect([hindi.said, french.said], [true, false]);
      // The app was closed in the middle and is open again.
      expect(VoiceYes(folder.path, 'hi').said, isTrue);
      await hindi.forget();
      await french.forget();
      expect([hindi.said, french.said], [false, false]);
    });

    test('a file that somebody swapped is refused', () async {
      expect(await packs((r) async => http.Response.bytes([4, 3, 2, 1], 200)).fetch('voice_ga', folder.path, (_, __) {}), isFalse);
      expect(file().existsSync(), isFalse);
    });
  });

  test('a copy with all voices inside never waits for a pack', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final v = InsideVoice(folder: folder.path);
    await v.here;
    expect([for (final l in ['en', 'de', 'hi', 'bn', 'zh']) v.ready(l)], everyElement(isTrue));
  });

  test('Hindi signs join their word, and Chinese is written the way of the place', () {
    expect(tidyHindi('\u092e \u0947\u0930\u0940 \u092e\u0926\u0926'), '\u092e\u0947\u0930\u0940 \u092e\u0926\u0926');
    expect(tidyHindi('\u0915\u0910\u0938\u093e'), '\u0915\u0948\u0938\u093e');
    expect(tidyHindi('\u0917\u090f'), '\u0917\u090f', reason: 'a real word');
    expect([for (final t in ['zh-TW', 'zh_Hant', 'zh-Hant-HK', 'zh-MO', 'zh-CN', 'zh', 'zh-Hans-HK', 'en-HK']) writesTraditional(t)],
        [true, true, true, true, false, false, false, false]);
    final list = traditionalWords(File('../tools/world/traditional.txt').readAsStringSync());
    var longest = 1;
    for (final w in list.keys) {
      if (w.length > longest) longest = w.length;
    }
    expect(toTraditional('今天晚上我要去市场买菜。', list, longest), '今天晚上我要去市場買菜。');
    // One simplified sign, two traditional ones.
    expect(toTraditional('理发 发现', list, longest), '理髮 發現');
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
