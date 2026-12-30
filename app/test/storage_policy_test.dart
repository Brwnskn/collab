import 'dart:io';
import 'package:collabrater/storage_policy.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('KEYS=false cannot persist keys or workspace', () async {
    final folder = await Directory.systemTemp.createTemp('collabrater-ephemeral');
    addTearDown(() => folder.delete(recursive: true));
    final backing = MemoryStore();
    await backing.write('token', 'production');
    final a = await AppStorage.open(persistent: false, practice: true,
        backingStore: backing, support: folder);
    await a.store.write('token', 'ephemeral');
    await a.vault.save({'chats': ['private test']});
    expect(a.file, isNull);
    expect(await backing.read('token'), 'production');
    expect(await folder.list().toList(), isEmpty);
    final b = await AppStorage.open(persistent: false, practice: true,
        backingStore: backing, support: folder);
    expect(await b.store.read('token'), isNull);
    expect(await b.vault.load(), isNull);
    await expectLater(AppStorage.open(persistent: false, practice: false),
        throwsStateError);
  });

  test('an update keeps the chats and keys an earlier copy saved', () async {
    final folder = await Directory.systemTemp.createTemp('collabrater-update');
    addTearDown(() => folder.delete(recursive: true));
    final backing = MemoryStore();
    // The way every copy before this one kept its work.
    await backing.write('token', 'mine');
    await Vault(File('${folder.path}${Platform.pathSeparator}workspace.collabrater'), backing).save({'chats': ['mine']});
    final now = await AppStorage.open(persistent: true, practice: true, backingStore: backing, support: folder);
    expect(await now.store.read('token'), 'mine');
    expect(await now.vault.load(), {'chats': ['mine']});
  });

  test('independent internal fixture runs cannot see one another or normal practice', () async {
    final folder = await Directory.systemTemp.createTemp('collabrater-fixtures');
    addTearDown(() => folder.delete(recursive: true));
    final backing = MemoryStore();
    final first = await AppStorage.open(persistent: true, practice: true,
        backingStore: backing, support: folder, fixtureId: 'run-1');
    final second = await AppStorage.open(persistent: true, practice: true,
        backingStore: backing, support: folder, fixtureId: 'run-2');
    final ordinary = await AppStorage.open(persistent: true, practice: true,
        backingStore: backing, support: folder);
    await first.store.write('token', 'first');
    await first.vault.save({'chats': ['first']});
    expect(await second.store.read('token'), isNull);
    expect(await ordinary.store.read('token'), isNull);
    expect(await second.vault.load(), isNull);
    expect(await ordinary.vault.load(), isNull);
    await expectLater(AppStorage.open(persistent: true, practice: true,
        backingStore: backing, support: folder, fixtureId: '../bad'),
        throwsStateError);
  });
}
