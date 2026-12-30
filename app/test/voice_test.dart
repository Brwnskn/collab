import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collabrater/speech.dart';
import 'package:collabrater/voice.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the engine for this computer is among the packages.
String? _engine() {
  final packages = (jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map)['packages'] as List;
  for (final p in packages.cast<Map>()) {
    if (p['name'] != 'sherpa_onnx_linux') continue;
    final root = Directory.fromUri(Uri.parse('${p['rootUri']}/'));
    for (final f in root.listSync(recursive: true)) {
      if (f.path.endsWith('/x64/libsherpa-onnx-c-api.so')) return f.parent.path;
    }
  }
  return null;
}

/// Like Ear.kt, which hands over 16,000 numbers a second.
Uint8List _asRecorded(Uint8List wav) {
  final rate = ByteData.sublistView(wav).getUint32(24, Endian.little), from = soundOf(wav);
  final n = from.length * 16000 ~/ rate;
  return wavOf(Float32List.fromList([for (var i = 0; i < n; i++) from[i * rate ~/ 16000]]), 16000);
}

void main() {
  test('a sound stays the same on its way through a wav file', () {
    final back = soundOf(wavOf(Float32List.fromList([0, .5, -.5, 1, -1]), 16000));
    for (final (i, x) in [0, .5, -.5, 1, -1].indexed) {
      expect(back[i], closeTo(x, .001));
    }
  });

  test('the first sentence is spoken on its own, so it comes sooner, and no word is lost', () {
    const text = 'Tomorrow will be sunny. Take a hat with you. It gets up to 60 degrees.';
    expect(Speech.pieces(text).first, 'Tomorrow will be sunny.');
    expect(Speech.pieces(text).join(' '), text);
    expect(Speech.pieces('Sure. I can do that.'), ['Sure. I can do that.'], reason: 'one short word is no piece');
    expect(Speech.pieces('Yes'), ['Yes']);
    expect(Speech.pieces(''), isEmpty);
  });

  test('the clock counts from the moment the user stopped speaking', () async {
    final t = TalkTimes()..stopped(const Duration(milliseconds: 900));
    t.gotAnswer();
    expect(t.answer, isNull, reason: 'an answer without words belongs to something else');
    t
      ..gotWords()
      ..gotAnswer()
      ..gotSound();
    expect(t.words!.inMilliseconds, greaterThanOrEqualTo(900));
    expect(t.sound! >= t.answer!, isTrue);
  });

  test('a copy without the parts says so and does not wait for ever', () async {
    final v = InsideVoice(folder: '/nowhere', library: '/nowhere');
    expect(await v.words(wavOf(Float32List(16000), 16000)).timeout(const Duration(seconds: 20)), isNull);
    v.close();
  });

  final parts = Platform.environment['VOICE'];
  test('the real voice speaks and the real ear hears the same words', () async {
    final engine = _engine();
    expect(engine, isNotNull);
    final v = InsideVoice(folder: parts, library: engine);
    addTearDown(v.close);
    String plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), '').trim();
    final clock = Stopwatch()..start();
    v.wake('en', voice: true);
    for (final (who, said) in const [
      'What will the weather be like in Nashville tomorrow afternoon?',
      'Help me plan a Saturday sale for a bike shop.',
      'How many miles is it from Nashville to Atlanta?',
    ].indexed) {
      clock.reset();
      final wav = await v.say(said, 'en', who);
      final spoke = clock.elapsedMilliseconds;
      expect(wav, isNotNull);
      clock.reset();
      final heard = await v.words(_asRecorded(wav!));
      // ignore: avoid_print
      print('spoke in $spoke ms, heard in ${clock.elapsedMilliseconds} ms: $heard');
      expect(plain(heard!), plain(said));
    }
    expect(await v.words(wavOf(Float32List(16000), 16000)), isEmpty, reason: 'silence is no word');
    // Every language it promises makes a sound, and an unknown sign breaks nothing.
    for (final language in speaksInside) {
      final wav = await v.say('CollabRater 2027. ☺', language, 3);
      expect(wav?.length ?? 0, greaterThan(20000), reason: language);
    }
    // The languages with a voice of their own.
    for (final (language, said) in const [
      ('bn', 'আগামীকাল আবহাওয়া কেমন থাকবে? আমি বাগানে কাজ করতে চাই।'),
      ('ga', 'Conas a bheidh an aimsir amárach? Ba mhaith liom obair sa ghairdín.'),
      ('mt', 'Kif se jkun it-temp għada? Irrid naħdem fil-ġnien.'),
      ('zh', '明天天气怎么样？我想在花园里工作。'),
      ('zh', '明天天氣怎麼樣？我想在花園裡工作。'),
    ]) {
      expect(v.speaks(language), isTrue, reason: language);
      expect((await v.say(said, language, 2))?.length ?? 0, greaterThan(60000), reason: said);
    }
    // Two at the table do not sound the same.
    expect(await v.say('Hello there.', 'en', 0), isNot(await v.say('Hello there.', 'en', 5)));
  }, skip: parts == null ? 'needs the big parts, see tools/get_voice.sh' : false, timeout: const Timeout(Duration(minutes: 5)));
}
