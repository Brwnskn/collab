import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'app.dart';
import 'session.dart';
import 'speech.dart';
import 'store.dart';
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
  final session = Session(_practice ? PracticeApi(store) : HttpApi(Uri.parse(_server)), store, practice: _practice);
  final folder = await getApplicationSupportDirectory();
  final workspace = Workspace(
    Vault(File('${folder.path}${Platform.pathSeparator}workspace.collabrater'), store),
    practice: _practice,
    onUnderage: session.blockForAge,
  );
  final speech = Speech();
  runApp(CollabRaterApp(session: session, workspace: workspace, speech: speech, opening: const Duration(seconds: 3)));
  await Future.wait([session.begin(), workspace.open(), speech.begin()]);
}
