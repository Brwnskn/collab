import 'package:flutter/material.dart';

import 'api.dart';
import 'app.dart';
import 'session.dart';
import 'store.dart';

// Set when the app is built. A test copy uses PRACTICE and talks to nothing.
const _practice = bool.fromEnvironment('PRACTICE');
const _server = String.fromEnvironment('SERVER_URL');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!_practice && !_server.startsWith('https://')) {
    throw StateError('Build with PRACTICE=true, or with SERVER_URL set to an https address.');
  }
  final session = _practice
      ? Session(PracticeApi(), MemoryStore(), practice: true)
      : Session(HttpApi(Uri.parse(_server)), SecureStore());
  runApp(CollabRaterApp(session: session));
  session.begin();
}
