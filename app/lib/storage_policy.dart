import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';

import 'store.dart';
import 'vault.dart';

const kTestNamespace = 'collabrater-test';
const kPracticeMode = bool.fromEnvironment('PRACTICE');
const kPersistentStorage = !kDebugMode || !kPracticeMode || bool.fromEnvironment('KEYS', defaultValue: true);
const kInternalFakeAi = kDebugMode && kPracticeMode && kPersistentStorage && bool.fromEnvironment('TEST_FAKE_AI');
const kRequiresAiKeys = kPersistentStorage && !kInternalFakeAi;
const kInternalFixtureId = String.fromEnvironment('CI_TEST_RUN');

/// A single policy for the session store, tester lock, and workspace vault.
/// A person's chats and keys stay exactly where earlier copies put them, so an update never hides them.
/// Only the automatic tests get a place of their own.
class AppStorage {
  AppStorage._(this.store, this.vault, this.file);
  final Store store;
  final Vault vault;
  final File? file;

  static Future<AppStorage> open({
    required bool persistent,
    required bool practice,
    Store? backingStore,
    Directory? support,
    String? fixtureId,
  }) async {
    if (fixtureId != null && (!practice || !persistent ||
        !RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(fixtureId))) {
      throw StateError('Invalid controlled-test namespace.');
    }
    if (!persistent) {
      if (!practice) throw StateError('Ephemeral storage is for practice tests only.');
      final store = MemoryStore();
      return AppStorage._(store, Vault(null, store), null);
    }
    final backing = backingStore ?? SecureStore();
    final store = fixtureId == null ? backing : NamespacedStore(backing, '$kTestNamespace:$fixtureId');
    final folder = support ?? await getApplicationSupportDirectory();
    final base = fixtureId == null ? folder.path : '${folder.path}${Platform.pathSeparator}$kTestNamespace-$fixtureId';
    final file = File('$base${Platform.pathSeparator}workspace.collabrater');
    return AppStorage._(store, Vault(file, store), file);
  }
}
