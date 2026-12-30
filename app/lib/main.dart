import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'app.dart';
import 'opening.dart';
import 'pay.dart';
import 'relay.dart';
import 'session.dart' as session_steps show Step;
import 'session.dart' hide Step;
import 'speech.dart';
import 'store.dart';
import 'tester.dart';
import 'ui.dart' show openLink;
import 'vault.dart';
import 'voice_licenses.dart';
import 'workspace.dart';

// Set when the app is built. A test copy uses PRACTICE and talks to nothing.
const _practice = bool.fromEnvironment('PRACTICE');
// Carl, Dec 29, 2026: no practice answers. A finished app can't give any, whatever it was built with. Only the automatic tests can turn this off, because they have no key.
const _needsKeys = kReleaseMode || bool.fromEnvironment('KEYS', defaultValue: true);
const _server = String.fromEnvironment('SERVER_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tellVoiceLicenses();
  if (!_practice && !_server.startsWith('https://')) {
    throw StateError('Build with PRACTICE=true, or with SERVER_URL set to an https address.');
  }
  final store = SecureStore();
  final session = Session(_practice ? PracticeApi(store) : HttpApi(Uri.parse(_server)), store,
      practice: _practice, openPage: openLink);
  final folder = await getApplicationSupportDirectory();
  final workspace = Workspace(
    Vault(File('${folder.path}${Platform.pathSeparator}workspace.collabrater'), store),
    practice: _practice,
    needsKeys: _needsKeys,
    recovery: const Duration(seconds: 60),
    onUnderage: session.blockForAge,
  );
  // The testers get everything for free, until Carl starts selling.
  if (_practice) workspace.selling = false;
  if (!_practice) {
    workspace.relay = Relay(Uri.parse(_server), () => session.token, http.Client.new);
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
  // Another person on the same device never sees the chats of the one before.
  session.addListener(() {
    workspace.mayRun = session.step == session_steps.Step.account;
    if (session.account?.email case final who?) unawaited(workspace.openFor(who));
  });
  final speech = Speech();
  final lock = testerKey.isEmpty ? null : TesterLock(store);
  runApp(CollabRaterApp(session: session, workspace: workspace, speech: speech, opening: openingTime, lock: lock));
  await Future.wait([session.begin(), workspace.open(), speech.begin(), if (lock != null) lock.begin()]);
}
