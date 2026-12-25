import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'app.dart';
import 'relay.dart';
import 'session.dart';
import 'speech.dart';
import 'store.dart';
import 'tester.dart';
import 'ui.dart' show openLink;
import 'vault.dart';
import 'workspace.dart';

// Set when the app is built. A test copy uses PRACTICE and talks to nothing.
const _practice = bool.fromEnvironment('PRACTICE');
const _server = String.fromEnvironment('SERVER_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
    onUnderage: session.blockForAge,
  );
  if (!_practice) {
    workspace.relay = Relay(Uri.parse(_server), () => session.token, http.Client.new);
    session.addListener(() => workspace.applyAccount(session.account));
  }
  final speech = Speech();
  final app = CollabRaterApp(session: session, workspace: workspace, speech: speech, opening: const Duration(seconds: 3));
  if (testerKey.isEmpty) {
    runApp(app);
  } else {
    final lock = TesterLock(store);
    runApp(TesterGate(lock: lock, child: app));
    await lock.begin();
  }
  await Future.wait([session.begin(), workspace.open(), speech.begin()]);
}
