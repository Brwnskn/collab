import 'dart:io';
import 'package:collabrater/storage_policy.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('compiled key mode enforces the storage and key policy', (tester) async {
    const requested = bool.fromEnvironment('KEYS', defaultValue: true);
    expect(kPracticeMode, isTrue);
    expect(kPersistentStorage, requested);
    expect(kInternalFakeAi, isFalse);
    expect(kRequiresAiKeys, requested);
    final folder = await Directory.systemTemp.createTemp('collabrater-mode');
    final backing = MemoryStore();
    try {
      final a = await AppStorage.open(persistent: kPersistentStorage,
          practice: kPracticeMode, support: folder, backingStore: backing);
      await a.store.write('token', 'fake');
      await a.vault.save({'chats': ['fake']});
      final b = await AppStorage.open(persistent: kPersistentStorage,
          practice: kPracticeMode, support: folder, backingStore: backing);
      if (requested) {
        expect(a.file, isNotNull);
        expect(await a.file!.exists(), isTrue);
        expect(await b.store.read('token'), 'fake');
        expect(await b.vault.load(), {'chats': ['fake']});
        final workspace = Workspace(a.vault, practice: kPracticeMode, needsKeys: kRequiresAiKeys);
        try {
          expect(workspace.builtIn, isEmpty);
        } finally {
          workspace.dispose();
        }
      } else {
        expect(a.file, isNull);
        expect(await folder.list().toList(), isEmpty);
        expect(await b.store.read('token'), isNull);
      }
    } finally {
      await folder.delete(recursive: true);
    }
  });
}
