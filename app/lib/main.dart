import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:http/http.dart' as http;

import 'ai.dart' show ownAis;
import 'api.dart';
import 'app.dart';
import 'device.dart' show wakeAt;
import 'l10n/app_localizations.dart';
import 'local_tutor.dart';
import 'opening.dart';
import 'picture.dart' show boundPictures;
import 'pay.dart';
import 'planner.dart' show awayReport;
import 'relay.dart';
import 'session.dart' as session_steps show Step;
import 'session.dart' hide Step;
import 'speech.dart';
import 'storage_policy.dart';
import 'table_size.dart';
import 'tester.dart';
import 'ui.dart' show openLink;
import 'voice_licenses.dart';
import 'workspace.dart';

// Set when the app is built. A test copy uses PRACTICE and talks to nothing.
const _practice = kPracticeMode;
// Carl, Dec 29, 2026: no practice answers. A finished app can't give any, whatever it was built with. Only the automatic tests can turn this off, because they have no key.
const _needsKeys = kRequiresAiKeys;
const _server = String.fromEnvironment('SERVER_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  boundPictures();
  tellVoiceLicenses();
  final table = await TableSize.read();
  if (!table.canRun) return runApp(const TooSmallApp());
  await _mayOpen();
  final (:session, :workspace, :lock) = await _make(table.seats, screen: true);
  workspace.onPlan = (next) => unawaited(wakeAt(next));
  // Android wakes the app for something scheduled while it is open in the background.
  _away.setMethodCallHandler((call) async => call.method == 'due' ? await _doDue(session, workspace) : null);
  final speech = Speech();
  runApp(CollabRaterApp(session: session, workspace: workspace, speech: speech, opening: openingTime, lock: lock));
  await Future.wait([session.begin(), workspace.open(), speech.begin(), if (lock != null) lock.begin()]);
}

const _away = MethodChannel('collabrater/away');

/// Waits until the copy without a screen has written everything and is gone. Two copies never have the same chats open. See Away.kt.
Future<void> _mayOpen() async {
  if (!Platform.isAndroid) return;
  try {
    await _away.invokeMethod<void>('mayOpen').timeout(const Duration(seconds: 15));
  } catch (_) {
    // Android's side ends the other copy by itself after a while, so nobody waits here for good.
  }
}

/// Android starts this without a screen when something scheduled is due and the app is closed. See Away.kt.
@pragma('vm:entry-point')
Future<void> whileAway() async {
  WidgetsFlutterBinding.ensureInitialized();
  Map<String, Object?>? said;
  Workspace? mine;
  var stop = false;
  // The user opens the app. Then this copy stops asking, writes what it has and goes.
  _away.setMethodCallHandler((call) async {
    if (call.method == 'stop') {
      stop = true;
      mine?.cutShort();
    }
    return null;
  });
  try {
    // Nobody looks at the table now, so the most that an Android device can have is enough.
    final (:session, :workspace, :lock) = await _make(4);
    mine = workspace;
    if (stop) workspace.cutShort();
    await Future.wait([session.begin(), workspace.open(), if (lock != null) lock.begin()]);
    if (session.account?.email case final who?) await workspace.openFor(who);
    // It waits until everything is written. Only then may Android end this copy.
    said = await _doDue(session, workspace, last: true);
  } catch (_) {
    // It is done the next time the app is open. What is there so far is written, and the file from before stays whole if that fails.
    said = const {'state': 'failed'};
    try {
      await mine?.settle();
    } catch (_) {
      // Android hears below that it failed.
    }
  }
  await _away.invokeMethod<void>('done', said);
}

/// Does everything that is due, and says how it ended and when the next one is. With [last], this copy of the app ends afterwards.
Future<Map<String, Object?>> _doDue(Session session, Workspace w, {bool last = false}) async {
  // While somebody is using the app, it waits for a quiet moment.
  final away = WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
  final (:done, :saved) = await w.finishDue(away: away, last: last);
  final wanted = session.locale ?? PlatformDispatcher.instance.locale;
  return awayReport(lookupAppLocalizations(AppLocalizations.delegate.isSupported(wanted) ? wanted : const Locale('en')), w, done, saved: saved);
}

/// The sign-in, the chats and the lock of a test copy, tied together. With a screen or without one.
Future<({Session session, Workspace workspace, TesterLock? lock})> _make(int seats, {bool screen = false}) async {
  if (!_practice && !_server.startsWith('https://')) {
    throw StateError('Build with PRACTICE=true, or with SERVER_URL set to an https address.');
  }
  final storage = await AppStorage.open(persistent: kPersistentStorage, practice: _practice,
      fixtureId: kInternalFakeAi ? kInternalFixtureId : null);
  final store = storage.store;
  final session = Session(_practice ? PracticeApi(store) : HttpApi(Uri.parse(_server)), store,
      practice: _practice, openPage: openLink, languageFirst: true);
  final lock = testEnds.isNotEmpty ? TesterLock(store, ends: testEnds) : testerKey.isEmpty ? null : TesterLock(store);
  final workspace = Workspace(
    storage.vault,
    practice: _practice,
    needsKeys: _needsKeys,
    // Nobody asks the tutor anything while the app is closed.
    starterTutor: _needsKeys && screen ? await DeviceTutor.open(seats: seats) : null,
    recovery: const Duration(seconds: 60),
    onUnderage: session.blockForAge,
    makeClient: lock?.client,
  );
  workspace.seatLimit = seats;
  lock?.ownHost = (host) => ownAis.any((a) => Uri.parse(a.address).host == host);
  // The testers get everything for free, until Carl starts selling.
  if (_practice) workspace.selling = false;
  if (!_practice) {
    workspace.relay = Relay(Uri.parse(_server), () => session.token, lock?.client ?? http.Client.new);
    session.addListener(() => workspace.applyAccount(session.account));
    workspace.pay = Pay(session.api, () => session.token,
        shop: DeviceShop.here ? DeviceShop() : Platform.isWindows ? MicrosoftShop() : null,
        // Google and Apple allow no payment page of our own.
        openPage: DeviceShop.here ? null : openLink, openStore: openLink, onPaid: () => session.refresh(always: true));
    var caughtUp = false;
    session.addListener(() {
      if (caughtUp || session.step != session_steps.Step.account || (session.account?.paid ?? true)) return;
      caughtUp = true;
      unawaited(workspace.pay?.catchUp());
    });
  }
  // A test copy that has ended asks the AIs nothing more, so it can't cost the person anything.
  void mayRun() => workspace.mayRun = session.step == session_steps.Step.account && (lock == null || lock.step == TesterStep.open);
  lock?.addListener(() {
    mayRun();
    if (lock.step == TesterStep.ended) workspace.stop();
  });
  if (lock != null) watchTester(lock);
  // Another person on the same device never sees the chats of the one before.
  session.addListener(() {
    mayRun();
    if (session.account?.email case final who?) unawaited(workspace.openFor(who));
  });
  return (session: session, workspace: workspace, lock: lock);
}
