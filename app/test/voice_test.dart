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

  test('the first sound counts from when it is heard, not from when the player is asked', () async {
    expect(lengthOf(wavOf(Float32List(16000), 16000)), const Duration(seconds: 1));
    expect(lengthOf(Uint8List(100)), isNull, reason: 'a sound in another form');
    final t = TalkTimes()
      ..stopped()
      ..gotWords()
      ..gotAnswer()
      ..askedToPlay();
    // The player needs 200 ms to begin, and then plays for 100 ms.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    t.gotSound(const Duration(milliseconds: 100));
    expect(t.sound!.inMilliseconds, inInclusiveRange(190, 290));
    // A length that can't be right never puts it before the player was asked.
    final odd = TalkTimes()
      ..stopped()
      ..gotWords()
      ..askedToPlay()
      ..gotSound(const Duration(hours: 1));
    expect(odd.sound!.isNegative, isFalse);
  });

  test('a copy without the parts says so and does not wait for ever', () async {
    final v = InsideVoice(folder: '/nowhere', library: '/nowhere');
    expect(await v.words(wavOf(Float32List(16000), 16000)).timeout(const Duration(seconds: 20)), isNull);
    v.close();
  });

  final parts = Platform.environment['VOICE'];
  // Each of these stands alone, so one that fails hides none of the others.
  group('the real voice', skip: parts == null ? 'needs the big parts, see tools/get_voice.sh' : false, () {
    late final InsideVoice v;
    // Loading a voice takes a while. A group can't have this, only each test.
    const patience = Timeout(Duration(minutes: 3));
    setUpAll(() {
      final engine = _engine();
      expect(engine, isNotNull);
      v = InsideVoice(folder: parts, library: engine)..wake('en', voice: true);
    });
    tearDownAll(() => v.close());
    String plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), '').trim();

    for (final (who, said) in const [
      'What will the weather be like in Nashville tomorrow afternoon?',
      'Help me plan a Saturday sale for a bike shop.',
      'How many miles is it from Nashville to Atlanta?',
    ].indexed) {
      test('the ear hears every word: $said', () async {
        final clock = Stopwatch()..start();
        final wav = await v.say(said, 'en', who);
        final spoke = clock.elapsedMilliseconds;
        expect(wav, isNotNull);
        clock.reset();
        final heard = await v.words(_asRecorded(wav!));
        // ignore: avoid_print
        print('spoke in $spoke ms, heard in ${clock.elapsedMilliseconds} ms: $heard');
        expect(plain(heard!), plain(said));
      }, timeout: patience);
    }

    test('silence is no word', () async {
      expect(await v.words(wavOf(Float32List(16000), 16000)), isEmpty);
    }, timeout: patience);

    // Every language it promises makes a sound, and an unknown sign breaks nothing.
    for (final language in speaksInside) {
      test('speaks $language', () async {
        final wav = await v.say('CollabRater 2027. ☺', language, 3);
        expect(wav?.length ?? 0, greaterThan(20000));
      }, timeout: patience);
    }

    // The languages with a voice of their own.
    for (final (name, language, said) in const [
      ('Bengali', 'bn', 'আগামীকাল আবহাওয়া কেমন থাকবে? আমি বাগানে কাজ করতে চাই।'),
      ('Irish', 'ga', 'Conas a bheidh an aimsir amárach? Ba mhaith liom obair sa ghairdín.'),
      ('Maltese', 'mt', 'Kif se jkun it-temp għada? Irrid naħdem fil-ġnien.'),
      ('Simplified Chinese', 'zh', '明天天气怎么样？我想在花园里工作。'),
      ('Traditional Chinese', 'zh', '明天天氣怎麼樣？我想在花園裡工作。'),
    ]) {
      test('speaks $name', () async {
        // The first question also finds out which voices are in this copy.
        final wav = await v.say(said, language, 2);
        expect(v.speaks(language), isTrue);
        expect(wav?.length ?? 0, greaterThan(60000));
      }, timeout: patience);
    }

    // Every other language is understood without a key too. The app uses this ear on Android only, so item 83 is not done yet. The number is how many of 100 letters have to be right.
    // It is a little under what we measured, and low for Irish, where the ear is weak.
    for (final (tag, said, least) in const [
      ('de', 'Wie wird das Wetter morgen? Ich möchte im Garten arbeiten.', 80),
      ('fr', 'Quel temps fera-t-il demain ? Je veux travailler dans le jardin.', 80),
      ('es', '¿Qué tiempo hará mañana? Quiero trabajar en el jardín.', 80),
      ('it', 'Che tempo farà domani? Voglio lavorare in giardino.', 80),
      ('pt', 'Como vai estar o tempo amanhã? Quero trabalhar no jardim.', 80),
      ('nl', 'Wat voor weer wordt het morgen? Ik wil in de tuin werken.', 80),
      ('pl', 'Jaka będzie jutro pogoda? Chcę pracować w ogrodzie.', 80),
      ('cs', 'Jaké bude zítra počasí? Chci pracovat na zahradě.', 80),
      ('sk', 'Aké bude zajtra počasie? Chcem pracovať v záhrade.', 80),
      ('sl', 'Kakšno bo jutri vreme? Rad bi delal na vrtu.', 80),
      ('hr', 'Kakvo će biti vrijeme sutra? Želim raditi u vrtu.', 80),
      ('bg', 'Какво ще бъде времето утре? Искам да работя в градината.', 80),
      ('ru', 'Какая завтра будет погода? Я хочу поработать в саду.', 80),
      ('uk', 'Яка завтра буде погода? Я хочу попрацювати в саду.', 80),
      ('ro', 'Cum va fi vremea mâine? Vreau să lucrez în grădină.', 80),
      ('hu', 'Milyen idő lesz holnap? A kertben szeretnék dolgozni.', 80),
      ('fi', 'Millainen sää on huomenna? Haluan työskennellä puutarhassa.', 80),
      ('et', 'Milline ilm on homme? Ma tahan aias töötada.', 70),
      ('lv', 'Kāds rīt būs laiks? Es gribu strādāt dārzā.', 80),
      ('lt', 'Koks rytoj bus oras? Noriu dirbti sode.', 80),
      ('da', 'Hvordan bliver vejret i morgen? Jeg vil arbejde i haven.', 80),
      ('sv', 'Hur blir vädret i morgon? Jag vill arbeta i trädgården.', 80),
      ('el', 'Τι καιρό θα κάνει αύριο; Θέλω να δουλέψω στον κήπο.', 80),
      ('tr', 'Yarın hava nasıl olacak? Bahçede çalışmak istiyorum.', 80),
      ('ar', 'كيف سيكون الطقس غدا؟ أريد أن أعمل في الحديقة.', 80),
      ('hi', 'कल मौसम कैसा रहेगा? मैं बगीचे में काम करना चाहता हूँ।', 80),
      ('ja', '明日の天気はどうですか。庭で仕事をしたいです。', 80),
      ('bn', 'আগামীকাল আবহাওয়া কেমন থাকবে? আমি বাগানে কাজ করতে চাই।', 85),
      ('ga', 'Conas a bheidh an aimsir amárach? Ba mhaith liom obair sa ghairdín.', 45),
      ('mt', 'Kif se jkun it-temp għada? Irrid naħdem fil-ġnien.', 75),
      ('zh', '明天天气怎么样？我想在花园里工作。', 80),
      ('zh-TW', '明天天氣怎麼樣？我想在花園裡工作。', 80),
    ]) {
      test('understands $tag without a key', () async {
        final code = tag.split('-').first;
        final wav = await v.say(said, code, 1);
        final heard = await v.words(_asRecorded(wav!), language: tag);
        // ignore: avoid_print
        print('$tag ${_right(said, heard ?? '')} of 100: $heard');
        expect(_right(said, heard ?? ''), greaterThanOrEqualTo(least));
      }, timeout: patience);
    }

    // Keep the original Bengali weather test and its unchanged 85% threshold.
    // Exercise both regional tags and ordinary vocabulary (pani/jol can occur
    // in either country). The bundled voice is the same for both; these are
    // synthetic regressions, not evidence of authentic regional accents.
    for (final (tag, said, speed) in const [
      ('bn-BD', 'আজ খুব গরম। আমি একটু পানি খেতে চাই।', .95),
      ('bn-IN', 'আজ খুব গরম। আমি একটু জল খেতে চাই।', 1.05),
    ]) {
      test('Bengali $tag conversation and local commands use the ear', () async {
        final wav = await v.say(said, 'bn', 1, speed: speed);
        expect(wav, isNotNull);
        final samples = _asRecorded(wav!);
        final clock = Stopwatch()..start();
        final heard = await v.words(samples, language: tag);
        // ignore: avoid_print
        print('$tag normal ${_right(said, heard ?? '')} of 100, ${clock.elapsedMilliseconds} ms: $heard');
        expect(_right(said, heard ?? ''), greaterThanOrEqualTo(85));
        clock.reset();
        final local = await v.wordsLocal(samples, language: tag);
        // ignore: avoid_print
        print('$tag local ${_right(said, local ?? '')} of 100, ${clock.elapsedMilliseconds} ms: $local');
        expect(_right(said, local ?? ''), greaterThanOrEqualTo(85));
      }, timeout: patience);
    }

    test('faster and slower change how long it speaks', () async {
      const said = 'Help me plan a Saturday sale for a bike shop.';
      final slow = await v.say(said, 'en', 1, speed: .75), fast = await v.say(said, 'en', 1, speed: 1.3);
      expect(slow!.length, greaterThan(fast!.length * 1.4));
    }, timeout: patience);

    test('two at the table do not sound the same', () async {
      expect(await v.say('Hello there.', 'en', 0), isNot(await v.say('Hello there.', 'en', 5)));
    }, timeout: patience);
  });
}

/// How many of 100 letters are right. Signs between words and capitals don't count.
int _right(String said, String heard) {
  List<int> letters(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '').runes.toList();
  final a = letters(said), b = letters(heard);
  var row = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final next = [i];
    for (var j = 1; j <= b.length; j++) {
      next.add([row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)].reduce((x, y) => x < y ? x : y));
    }
    row = next;
  }
  return a.isEmpty ? 0 : (100 * (1 - row.last / a.length)).round().clamp(0, 100);
}
