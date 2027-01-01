// The call window in every language and at every size. The real engine and a real call are in integration_test/own_call_test.dart.
import 'package:calls/calls.dart';
import 'package:collabrater/l10n/app_localizations.dart';
import 'package:collabrater/languages.dart';
import 'package:collabrater/media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class _Track implements MediaStreamTrack {
  _Track(this.kind);
  @override
  final String kind;
  @override
  bool enabled = true;
  bool stopped = false;
  @override
  Future<void> stop() async => stopped = true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Stream implements MediaStream {
  final all = <MediaStreamTrack>[_Track('audio'), _Track('video')];
  @override
  List<MediaStreamTrack> getTracks() => all;
  @override
  List<MediaStreamTrack> getAudioTracks() => [all[0]];
  @override
  List<MediaStreamTrack> getVideoTracks() => [all[1]];
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _ticket = '0123456789abcdef0123456789abcdef.1798609057249.0123456789abcdef0123456789abcdef';

/// Three others are already in.
class _Full extends OwnCall {
  _Full({MediaStream? own, this.more = 0}) : super(server: () => Uri.parse('https://x'), token: () => 't', invite: () async => _ticket) {
    stage = CallStage.inside;
    connected = true;
    invitation = _ticket;
    mine = own;
    devicesRefused = own == null;
  }

  /// Even more others.
  final int more;
  @override
  Map<String, MediaStream?> get others => {'a': _Stream(), 'b': _Stream(), 'c': null, for (var i = 0; i < more; i++) 'd$i': _Stream()};
}

void main() {
  Future<void> show(WidgetTester t, OwnCall c, Locale l, Size size) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      locale: l,
      localizationsDelegates: languageDelegates,
      supportedLocales: appLocales,
      home: OwnCallTool(c, onClose: () {}, show: (_, {required own}) => const SizedBox.expand()),
    ));
    await t.pump();
  }

  for (final size in const [Size(320, 2400), Size(700, 2000)]) {
    testWidgets('the call fits in every language at ${size.width.toInt()} wide', (t) async {
      for (final l in appLocales) {
        final words = await AppLocalizations.delegate.load(l);
        await show(t, _Full(), l, size);
        expect(find.text(words.callHangUp), findsOneWidget, reason: '$l');
        expect(find.text(words.callNoDevice), findsOneWidget, reason: '$l');
        for (final trouble in CallTrouble.values) {
          final c = OwnCall(server: () => null, token: () => null, invite: () async => _ticket)..trouble = trouble;
          await show(t, c, l, size);
          expect(find.text(words.callNotYet), findsOneWidget, reason: '$l');
        }
        expect(t.takeException(), isNull, reason: '$l');
      }
    });
  }

  for (final (wide, beside) in const [(360.0, 2), (700.0, 2), (1200.0, 3)]) {
    testWidgets('eight people fit, $beside beside each other at ${wide.toInt()} wide', (t) async {
      await show(t, _Full(own: _Stream(), more: 4), const Locale('en'), Size(wide, 3000));
      expect(t.takeException(), isNull);
      expect(find.byType(AspectRatio), findsNWidgets(8));
      final top = t.getTopLeft(find.byType(AspectRatio).first).dy;
      expect([for (var i = 0; i < 8; i++) if (t.getTopLeft(find.byType(AspectRatio).at(i)).dy == top) i], hasLength(beside));
    });
  }

  testWidgets('without a server the call says so, and its buttons do nothing', (t) async {
    await show(t, OwnCall(server: () => null, token: () => 't', invite: () async => _ticket), const Locale('en'), const Size(400, 1200));
    expect(t.widget<FilledButton>(find.byKey(const Key('ownStart'))).onPressed, isNull);
    expect(t.widget<OutlinedButton>(find.byKey(const Key('ownJoin'))).onPressed, isNull);
  });

  testWidgets('the buttons really turn the microphone and the camera off', (t) async {
    final own = _Stream(), c = _Full(own: own);
    await show(t, c, const Locale('en'), const Size(400, 2400));
    await t.tap(find.byKey(const Key('callMic')));
    await t.tap(find.byKey(const Key('callCamera')));
    await t.pump();
    expect(own.all.map((x) => x.enabled), [false, false]);
    await t.tap(find.byKey(const Key('callHangUp')));
    await t.pump();
    expect(own.all.map((x) => (x as _Track).stopped), [true, true], reason: 'the camera goes off');
    expect(find.byKey(const Key('ownStart')), findsOneWidget);
  });

  test('an invitation is found between other words, and nothing else counts as one', () {
    expect(OwnCall.invitationIn('Join me: $_ticket thanks'), _ticket);
    expect(OwnCall.invitationIn('https://meet.google.com/abc'), isNull);
  });
}
