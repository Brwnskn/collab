import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collabrater/device.dart';
import 'package:collabrater/export.dart';
import 'package:collabrater/sound.dart';
import 'package:collabrater/speech.dart';
import 'package:collabrater/storage_policy.dart';
import 'package:collabrater/tester.dart';
import 'package:collabrater/ui.dart';
import 'package:collabrater/voice.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'helpers.dart';
import 'small_video.dart';

/// The real app on a real Android system. tools/android_check.py helps from outside.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a new person signs up and uses the app on Android', (tester) async {
    await firstUse(tester);

    // What was written is really on the device, locked, and opens again.
    final storage = await AppStorage.open(persistent: true, practice: true,
        fixtureId: const String.fromEnvironment('CI_TEST_RUN'));
    final file = storage.file!;
    expect(utf8.decode(await file.readAsBytes(), allowMalformed: true), isNot(contains('bike shop')));
    final again = Workspace(storage.vault, practice: true);
    await again.open();
    expect(again.damaged, isFalse);
    expect(again.chats.first.messages.first.text, 'Plan a sale for a bike shop');
    expect(again.chats.first.plan, isNotEmpty);
    again.dispose();

    // A person in crisis sees the help line, also on a small screen.
    await press(tester, find.byKey(const Key('closeEditor')));
    await tester.pump(const Duration(seconds: 1));
    await say(tester, 'test crisis');
    await waitFor(tester, find.textContaining('988'));
    await waitFor(tester, find.byKey(const Key('send')));
    await picture(tester, '7-crisis');
  });

  testWidgets('files are saved where the user chooses', (tester) async {
    final pdf = await toPdf(const [
      Block([Run('Verkauf für Παύλος, Жана and مرحبا')], heading: 1),
      Block([Run('Bold', bold: true), Run(' and '), Run('italic', italic: true)]),
    ]);
    expect(utf8.decode(pdf, allowMalformed: true), startsWith('%PDF'));
    // The helper outside presses Android's own Save button. If Android's window gets stuck, it goes back,
    // and a second try must work.
    if (!await saveFile('Test plan.pdf', pdf)) {
      // ignore: avoid_print
      print('The first save was cancelled, trying again.');
      expect(await saveFile('Test plan.pdf', pdf), isTrue);
    }
    // The helper looks every few seconds. Let it see that the window is gone before the next test.
    await tester.pump(const Duration(seconds: 8));
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('the tester lock knows this phone', (tester) async {
    final id = await phoneId();
    expect(id, isNotEmpty);
    expect(await phoneId(), id);
    expect(await TesterLock.numberFor(id), matches(r'^[2-9A-Z]{4}-[2-9A-Z]{4}$'));
  });

  testWidgets('sounds are opened, mixed and played, and a video is cut', (tester) async {
    final folder = (await getTemporaryDirectory()).path;
    final video = File('$folder/small.mp4')..writeAsBytesSync(base64Decode(smallVideo));
    final how = await decodeSound(video.path, '$folder/small.pcm');
    final length = File('$folder/small.pcm').lengthSync() / (2 * how.channels * how.rate);
    expect(length, closeTo(3, .3));
    final track = Track(name: 'tone', path: '$folder/small.pcm', rate: how.rate, channels: how.channels, length: length)
      ..from = 1
      ..start = 1;
    mixDown(([track.toMap()], '$folder/mix.wav'));
    expect(await mediaLength('$folder/mix.wav'), closeTo(3000, 350));
    expect(await playMedia('$folder/mix.wav'), isTrue);
    await stopPlaying();
    expect(await mediaLength(video.path), closeTo(3000, 350));
    expect((await videoFrame(video.path, 1000))!.length, greaterThan(100));
    await cutVideo(video.path, '$folder/cut.mp4', 1000, 2000, sound: true);
    expect(await mediaLength('$folder/cut.mp4'), closeTo(1050, 350));
    expect((await videoFrame('$folder/cut.mp4', 0))!.length, greaterThan(100));
    await cutVideo(video.path, '$folder/quiet.mp4', 1000, 2000, sound: false);
    await expectLater(decodeSound('$folder/quiet.mp4', '$folder/none.pcm'), throwsA(isA<PlatformException>()));
  });

  testWidgets('voices and the microphone never break the app', (tester) async {
    final speech = Speech();
    await speech.begin().timeout(const Duration(seconds: 30));
    // ignore: avoid_print
    print('Voices on this device: ${speech.voiceNames.length}');
    await finishedSound();
    expect(await rootBundle.loadString('platform/android/fonts/LICENSES.txt'), contains('OPEN FONT LICENSE'));
  });

  testWidgets('the ear and the voice inside the app really work on Android', (tester) async {
    await tester.runAsync(() async {
      final v = InsideVoice();
      expect(await v.here.timeout(const Duration(minutes: 3)), isTrue, reason: 'this copy has the parts in it');
      String plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), '').trim();
      final clock = Stopwatch();
      for (final (who, said) in const ['Help me plan a Saturday sale for a bike shop.', 'How many miles is it from Nashville to Atlanta?'].indexed) {
        clock
          ..reset()
          ..start();
        final wav = await v.say(said, 'en', who).timeout(const Duration(minutes: 3));
        final spoke = clock.elapsedMilliseconds;
        expect(wav, isNotNull);
        // The way Ear.kt hands over what the microphone heard: 16,000 numbers a second.
        final rate = ByteData.sublistView(wav!).getUint32(24, Endian.little), from = soundOf(wav), n = from.length * 16000 ~/ rate;
        clock.reset();
        final heard = await v.words(wavOf(Float32List.fromList([for (var i = 0; i < n; i++) from[i * rate ~/ 16000]]), 16000)).timeout(const Duration(minutes: 3));
        // ignore: avoid_print
        print('EAR AND VOICE: spoke in $spoke ms, heard in ${clock.elapsedMilliseconds} ms: $heard');
        expect(plain(heard!), plain(said));
        expect(await playMedia(await _kept(wav)), isTrue);
        await stopPlaying();
      }
      v.close();
    });
  }, timeout: const Timeout(Duration(minutes: 10)));
}

Future<String> _kept(Uint8List wav) async {
  final file = File('${(await getTemporaryDirectory()).path}/said.wav');
  await file.writeAsBytes(wav);
  return file.path;
}
