// Real calls: the real video engine, the real server, and real picture and sound. Nothing here is made up,
// except that the picture is the computer's own screen, because a test computer has no camera.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:calls/calls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';

Future<void> until(String what, FutureOr<bool> Function() ok) async {
  final watch = Stopwatch()..start();
  while (!await ok()) {
    if (watch.elapsed > const Duration(seconds: 40)) fail('Waited 40 seconds for: $what');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  debugPrint('PROOF $what after ${watch.elapsedMilliseconds} ms');
}

/// How much picture and sound really came in from [who], unpacked and ready to show.
Future<(int, double, String)> arrived(Call c, String who) async {
  var frames = 0, size = '';
  var sound = 0.0;
  for (final r in await c.links.connection(who)!.getStats()) {
    if (r.type != 'inbound-rtp') continue;
    final kind = r.values['kind'];
    if (kind == 'video') {
      frames = (r.values['framesDecoded'] as num? ?? 0).toInt();
      size = '${r.values['frameWidth']}x${r.values['frameHeight']}';
    }
    if (kind == 'audio') sound = (r.values['totalAudioEnergy'] as num? ?? 0).toDouble();
  }
  return (frames, sound, size);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('three people see and hear each other, straight and over the relay', (t) async {
    await t.runAsync(() async {
      runApp(const MaterialApp(home: ColoredBox(color: Colors.teal, child: Center(child: CircularProgressIndicator()))));
      final got = jsonDecode(File(const String.fromEnvironment('CALL_FILE')).readAsStringSync()) as Map<String, dynamic>;
      final server = Uri.parse(got['server'] as String), tokens = (got['tokens'] as List).cast<String>();

      final screens = await desktopCapturer.getSources(types: [SourceType.Screen]);
      final picture = await navigator.mediaDevices.getDisplayMedia({'video': {'deviceId': {'exact': screens.first.id}, 'mandatory': {'frameRate': 15.0}}});
      final own = await navigator.mediaDevices.getUserMedia({'audio': {'echoCancellation': false, 'noiseSuppression': false, 'autoGainControl': false}, 'video': false});
      await own.addTrack(picture.getVideoTracks().first);
      expect(own.getTracks().map((t) => t.kind).toSet(), {'audio', 'video'});

      final people = [Call.create(mine: own), Call.create(mine: own), Call.create()];
      final problems = <Object>[];
      for (final (i, c) in people.indexed) {
        c.handler.events.listen((e) {
          if (e is SignalingErrorEvent) problems.add(e.error);
        });
        await c.join(server, token: tokens[i], call: got['call'] as String);
        await until('person ${i + 1} is in and connected to $i others', () async {
          for (final p in people.take(i + 1)) {
            if (p.links.people.length != i) return false;
            for (final who in p.links.people) {
              if (p.links.connection(who)?.connectionState != RTCPeerConnectionState.RTCPeerConnectionStateConnected) return false;
            }
          }
          return true;
        });
      }
      Future<void> hears(String how) async {
        for (final (i, c) in people.indexed) {
          var full = 0;
          for (final who in c.links.people.toList()) {
            final before = await arrived(c, who);
            // The third person has no camera, so nothing can come from there.
            if (i < 2 && who == lastIn) continue;
            await until('person ${i + 1} gets moving picture (${before.$3}) and sound $how', () async {
              final now = await arrived(c, who);
              return now.$1 > before.$1 + 10 && now.$2 > before.$2;
            });
            full++;
          }
          expect(full, i < 2 ? 1 : 2);
        }
      }

      lastIn = people[0].links.people.last;
      await hears('straight from device to device');
      final straight = await people[2].links.pathTo(people[2].links.people.first);
      debugPrint('PROOF the path was: $straight');
      expect(straight, isNot('relay'));

      // The same call moves to the relay without hanging up.
      for (final c in people) {
        await c.handler.transitionMode(TransportMode.turnRelay, reason: 'test');
      }
      await until('everyone who called goes over the relay', () async {
        for (final c in people.skip(1)) {
          for (final who in c.links.people) {
            if (await c.links.pathTo(who) != 'relay') return false;
          }
        }
        return true;
      });
      await hears('over the relay');

      // One hangs up; the others go on.
      await people[1].hangUp();
      await until('the others notice who left', () => people[0].links.people.length == 1 && people[2].links.people.length == 1);
      expect(problems, isEmpty);
      await people[0].hangUp();
      await people[2].hangUp();
      await own.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 6)));
}

/// The number of the person without a camera, as the first person sees it.
String lastIn = '';
