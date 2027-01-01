import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collabrater/linux.dart';
import 'package:collabrater/speech.dart';
import 'package:collabrater/voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sound as a microphone gives it: a quiet hiss, or a loud tone.
Uint8List sound(double seconds, {required bool loud}) {
  final numbers = Int16List((seconds * SpeechFinder.rate).round()), dice = Random(1);
  for (var i = 0; i < numbers.length; i++) {
    numbers[i] = loud ? (6000 * sin(i * .13)).round() : dice.nextInt(80) - 40;
  }
  return numbers.buffer.asUint8List();
}

double secondsIn(Uint8List wav) => (wav.length - 44) / (SpeechFinder.rate * 2);

/// Hands the sound over in pieces of an odd length, as a real program may.
void give(SpeechFinder finder, Uint8List sound) {
  for (var at = 0; at < sound.length; at += 1001) {
    finder.add(Uint8List.sublistView(sound, at, min(at + 1001, sound.length)));
  }
}

void main() {
  test('one sentence is found in the sound, with the moment before it and without the quiet after it', () {
    for (final (talk, after) in const [(false, .9), (true, .5)]) {
      final finder = SpeechFinder(talk: talk);
      give(finder, sound(1, loud: false));
      expect(finder.wav, isNull);
      give(finder, sound(1, loud: true));
      // A breath in the middle of a sentence is not its end.
      give(finder, sound(.3, loud: false));
      give(finder, sound(1, loud: true));
      expect(finder.done, isFalse);
      give(finder, sound(3, loud: false));
      expect(finder.done, isTrue);
      final wav = finder.wav!;
      expect(String.fromCharCodes(wav.take(4)), 'RIFF');
      expect(ByteData.sublistView(wav).getUint32(40, Endian.little), wav.length - 44);
      expect(lengthOf(wav)!.inMilliseconds, closeTo(secondsIn(wav) * 1000, 1));
      // Up to 0.4 seconds from before the first word, 2.3 seconds of speaking, and the quiet that ended it.
      expect(secondsIn(wav), inInclusiveRange(2.3 + after + .2, 2.3 + after + .45));
    }
  });

  test('a quiet room and a short knock are nothing that was said', () {
    final room = SpeechFinder();
    give(room, sound(7.9, loud: false));
    expect(room.done, isFalse);
    give(room, sound(.3, loud: false));
    expect((room.done, room.wav), (true, null));
    final knock = SpeechFinder();
    give(knock, sound(1, loud: false));
    give(knock, sound(.06, loud: true));
    give(knock, sound(8, loud: false));
    expect((knock.done, knock.wav), (true, null));
  });

  test('nobody can hold the microphone open for more than 90 seconds', () {
    final finder = SpeechFinder();
    give(finder, sound(1, loud: false));
    for (var i = 0; i < 95; i++) {
      // Speech goes up and down, so the room's own loudness stays known.
      give(finder, sound(.8, loud: true));
      give(finder, sound(.2, loud: false));
    }
    expect(finder.done, isTrue);
    expect(secondsIn(finder.wav!), inInclusiveRange(89, 91));
  });

  group('the microphone', skip: Platform.isWindows ? 'needs a shell' : false, () {
    late Directory folder;
    late String file;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp();
      file = '${folder.path}/sound';
      await File(file).writeAsBytes([...sound(1, loud: false), ...sound(1, loud: true), ...sound(2, loud: false)]);
    });
    tearDown(() => folder.delete(recursive: true));

    /// Like a real program, it goes on until it is stopped. It writes down its number, so the test can see whether it was.
    List<String> program(String gives) => ['sh', '-c', 'echo \$\$ > "${folder.path}/number"; $gives; exec sleep 60'];
    Future<bool> stopped() async {
      final number = (await File('${folder.path}/number').readAsString()).trim();
      for (var i = 0; i < 100; i++) {
        final state = await Process.run('ps', ['-o', 'stat=', '-p', number]);
        if (state.exitCode != 0 || '${state.stdout}'.trim().startsWith('Z')) return true;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return false;
    }

    test('the microphone on Linux hands over what was said, and stops the program', () async {
      final microphone = LinuxMicrophone(programs: [
        ['/nowhere/arecord'],
        program('cat "$file"'),
      ]);
      final wav = await microphone.hear();
      expect(secondsIn(wav!), inInclusiveRange(2, 2.4));
      expect(await stopped(), isTrue);
      expect(microphone.finish(), isFalse, reason: 'it is not listening any more');
    });

    test('a tap ends the listening and keeps what was said, and Stop throws it away', () async {
      await File(file).writeAsBytes([...sound(1, loud: false), ...sound(1, loud: true)]);
      final microphone = LinuxMicrophone(programs: [program('cat "$file"')]);
      final kept = microphone.hear();
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(microphone.finish(), isTrue);
      expect(secondsIn((await kept)!), inInclusiveRange(1.2, 1.5));
      expect(await stopped(), isTrue);
      final thrown = microphone.hear();
      await Future<void>.delayed(const Duration(seconds: 1));
      microphone.stop();
      expect(await thrown, isNull);
      expect(await stopped(), isTrue);
    });

    test('a microphone that stalls after audio has started times out and releases the helper', () async {
      final microphone = LinuxMicrophone(
        programs: [program('cat "$file"')],
        patience: const Duration(seconds: 1),
      );
      addTearDown(microphone.stop);

      // A helper produces silent-room samples then stays alive without emitting
      // anything more. This is a device failure, not eight seconds of silence.
      await File(file).writeAsBytes(sound(1, loud: false));
      await expectLater(
        microphone.hear().timeout(const Duration(seconds: 5)),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'no_microphone')),
      );
      expect(await stopped(), isTrue);
      expect(microphone.finish(), isFalse);

      // A stall after speech began keeps the captured sentence, just like EOF.
      await File(file).writeAsBytes([...sound(1, loud: false), ...sound(1, loud: true)]);
      final wav = await microphone.hear().timeout(const Duration(seconds: 5));
      expect(secondsIn(wav!), inInclusiveRange(1.2, 1.5));
      expect(await stopped(), isTrue);
      expect(microphone.finish(), isFalse);
    });

    test('a Linux computer without a microphone says so', () async {
      final missing = throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'no_microphone'));
      await expectLater(LinuxMicrophone(programs: [['/nowhere/arecord']]).hear(), missing);
      // The program is there, but it ends at once, or it never gives a sound.
      await expectLater(LinuxMicrophone(programs: [['sh', '-c', 'echo no device >&2; exit 1']]).hear(), missing);
      // The microphone is pulled out before anything was said. That is not a user who says nothing.
      await File(file).writeAsBytes(sound(1, loud: false));
      await expectLater(LinuxMicrophone(programs: [['cat', file]]).hear(), missing);
      // Pulled out in the middle of a sentence: what was said still counts.
      await File(file).writeAsBytes([...sound(1, loud: false), ...sound(1, loud: true)]);
      expect(secondsIn((await LinuxMicrophone(programs: [['cat', file]]).hear())!), inInclusiveRange(1.2, 1.5));
      await expectLater(LinuxMicrophone(programs: [program('true')], patience: const Duration(milliseconds: 300)).hear(), missing);
      expect(await stopped(), isTrue);
    });
  });

  test("on Linux Talk is only there when the app's own ear is", () {
    final speech = Speech();
    expect(speech.canTalk, isFalse);
    speech.hearsHere = () => true;
    expect(speech.canTalk, isTrue);
  }, skip: Platform.isLinux ? false : 'other systems have a listener of their own');
}
