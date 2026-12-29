// A real call through the app's own window: the real buttons, the real video engine and our real server.
// Only the camera is missing on a test computer, so its own screen is sent instead, and a tone for the voice.
import 'dart:convert';
import 'dart:io';

import 'package:calls/calls.dart';
import 'package:collabrater/api.dart';
import 'package:collabrater/languages.dart';
import 'package:collabrater/media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';

Future<MediaStream?> screenAndTone() async {
  final screens = await desktopCapturer.getSources(types: [SourceType.Screen]);
  final picture = await navigator.mediaDevices.getDisplayMedia({'video': {'deviceId': {'exact': screens.first.id}, 'mandatory': {'frameRate': 15.0}}});
  final own = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
  await own.addTrack(picture.getVideoTracks().first);
  return own;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('one starts a call, another pastes the invitation, and they see and hear each other', (t) async {
    final got = jsonDecode(File(const String.fromEnvironment('CALL_FILE')).readAsStringSync()) as Map<String, dynamic>;
    final api = HttpApi(Uri.parse(got['server'] as String)), tokens = (got['tokens'] as List).cast<String>();
    final people = [
      for (final token in tokens.take(2)) OwnCall(server: () => api.callServer, token: () => token, invite: () => api.newCall(token), openDevices: screenAndTone),
    ];
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: languageDelegates,
      supportedLocales: appLocales,
      home: Scaffold(body: Row(children: [for (final p in people) Expanded(child: OwnCallTool(p, onClose: () {}))])),
    ));
    Future<void> until(String what, Future<bool> Function() ok) async {
      final watch = Stopwatch()..start();
      while (!await ok()) {
        if (watch.elapsed > const Duration(seconds: 40)) fail('Waited 40 seconds for: $what (${people.map((p) => '${p.stage} ${p.trouble} ${p.connected}').join(', ')})');
        await t.pump(const Duration(milliseconds: 100));
      }
      debugPrint('PROOF $what after ${watch.elapsedMilliseconds} ms');
    }

    Future<(int, double)> arrived(OwnCall p) async {
      var frames = 0, sound = 0.0;
      for (final r in await p.call!.links.connection(p.others.keys.single)!.getStats()) {
        if (r.type != 'inbound-rtp') continue;
        if (r.values['kind'] == 'video') frames = (r.values['framesDecoded'] as num? ?? 0).toInt();
        if (r.values['kind'] == 'audio') sound = (r.values['totalAudioEnergy'] as num? ?? 0).toDouble();
      }
      return (frames.toInt(), sound);
    }

    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('ownStart')).first);
    await until('the first person is in', () async => people[0].connected);
    await t.enterText(find.byKey(const Key('ownInvitation')), 'Join me: ${people[0].invitation}');
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('ownJoin')));
    await until('both see the other in the window', () async => people.every((p) => p.others.length == 1 && p.others.values.single != null));
    for (final (i, p) in people.indexed) {
      await until('person ${i + 1} gets moving picture and sound', () async {
        final now = await arrived(p);
        return now.$1 > 20 && now.$2 > 0;
      });
    }
    expect(find.byType(RTCVideoView), findsNWidgets(4));
    await t.pump(const Duration(seconds: 2));
    await Process.run('import', ['-window', 'root', '/tmp/call.png']);

    // Turning the microphone off really stops the sound at the other end.
    await t.tap(find.byKey(const Key('callMic')).first);
    await t.pump(const Duration(seconds: 2));
    final quiet = (await arrived(people[1])).$2;
    await t.pump(const Duration(seconds: 2));
    expect((await arrived(people[1])).$2 - quiet, lessThan(0.0001));
    debugPrint('PROOF the microphone button really silences it');

    await t.tap(find.byKey(const Key('callHangUp')).first);
    await until('the other notices who left', () async => people[1].others.isEmpty);
    expect(people[0].stage, CallStage.out);
    await people[1].hangUp();
    await t.pump(const Duration(seconds: 1));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
