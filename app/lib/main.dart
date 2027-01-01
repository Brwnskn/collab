import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'app.dart';
import 'opening.dart';
import 'pay.dart';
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
  tellVoiceLicenses();
  final table = await TableSize.read();
  if (!table.canRun) return runApp(const TooSmallApp());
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
    recovery: const Duration(seconds: 60),
    onUnderage: session.blockForAge,
    makeClient: lock?.client,
  );
  workspace.seatLimit = table.seats;
  lock?.ownHost = (host) => workspace.ownAis.any((a) => Uri.parse(a.address).host == host);
  // The testers get everything for free, until Carl starts selling.
  if (_practice) workspace.selling = false;
  if (!_practice) {
    workspace.relay = Relay(Uri.parse(_server), () => session.token, lock?.client ?? http.Client.new);
    session.addListener(() => workspace.applyAccount(session.account));
    workspace.pay = Pay(session.api, () => session.token,
        shop: DeviceShop.here ? DeviceShop() : Platform.isWindows ? MicrosoftShop() : null,
        // Google and Apple allow no payment page of our own.
        openPage: DeviceShop.here ? null : openLink, onPaid: () => session.refresh(always: true));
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
  if (lock != null) AppLifecycleListener(onResume: () => unawaited(lock.look()));
  // Another person on the same device never sees the chats of the one before.
  session.addListener(() {
    mayRun();
    if (session.account?.email case final who?) unawaited(workspace.openFor(who));
  });
  final speech = Speech();
  runApp(CollabRaterApp(session: session, workspace: workspace, speech: speech, opening: openingTime, lock: lock));
  await Future.wait([session.begin(), workspace.open(), speech.begin(), if (lock != null) lock.begin()]);
}
