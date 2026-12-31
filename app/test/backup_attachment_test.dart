import 'dart:convert';
import 'dart:typed_data';

import 'package:collabrater/models.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('same-length attachment edits trigger automatic backups in every chat and project', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true);
    await w.open();
    addTearDown(w.dispose);

    Attachment binary() => Attachment(name: 'photo.bin', mime: 'application/octet-stream', bytes: Uint8List.fromList([1, 2, 3]));
    Attachment words(String text) => Attachment(name: 'note.txt', mime: 'text/plain', bytes: Uint8List.fromList(utf8.encode(text)), text: text);

    final projectFile = binary(), groupFile = binary(), privateFile = binary();
    final project = Project(name: 'Project', files: [projectFile, words('ABC')]);
    w.projects.add(project);
    final chat = w.current!;
    chat.messages.add(Message(who: 'user', name: 'User', files: [groupFile]));
    chat.privates['claude'] = [Message(who: 'user', name: 'User', files: [privateFile])];
    w.lockBackups(false);
    w.backedUp(null);

    final kept = <String>[];
    Future<bool> keep(String _, String backup) async {
      kept.add(backup);
      return true;
    }
    Future<void> expectBackup(int count) async {
      expect(await w.backUpItself(keep), isTrue);
      expect(kept, hasLength(count));
      expect(await w.backUpItself(keep), isTrue);
      expect(kept, hasLength(count), reason: 'unchanged content must not be saved again');
    }

    await expectBackup(1);
    projectFile.bytes[1] = 9;
    await expectBackup(2);
    groupFile.bytes[1] = 8;
    await expectBackup(3);
    privateFile.bytes[1] = 7;
    await expectBackup(4);
    project.files[1] = words('XYZ');
    await expectBackup(5);

    final data = await Vault.openWithPassword(kept.last, '') as Map;
    final savedProject = Project.fromJson((data['projects'] as List).single as Map<String, dynamic>);
    final savedChat = Chat.fromJson((data['chats'] as List).singleWhere((c) => c['id'] == chat.id) as Map<String, dynamic>);
    expect(savedProject.files.first.bytes, [1, 9, 3]);
    expect(savedProject.files.last.text, 'XYZ');
    expect(savedChat.messages.last.files.single.bytes, [1, 8, 3]);
    expect(savedChat.privates['claude']!.single.files.single.bytes, [1, 7, 3]);
  });

  test('a same-size edit triggers the next daily reminder and old size markers migrate safely', () async {
    var now = DateTime(2026, 12, 31, 12);
    final w = Workspace(Vault(null, MemoryStore()), practice: true, clock: () => now);
    await w.open();
    addTearDown(w.dispose);
    final file = Attachment(name: 'data.bin', mime: 'application/octet-stream', bytes: Uint8List.fromList([1, 2]));
    w.projects.add(Project(name: 'Project', files: [file]));
    w.lockBackups(false);
    w.backedUp(null);
    now = now.add(const Duration(days: 1));
    expect(w.remindOfBackup(), isFalse);
    file.bytes[0] = 3;
    expect(w.remindOfBackup(), isTrue);
    expect(w.remindOfBackup(), isFalse);
    final old = Settings.fromJson({'backupSize': 12345, 'autoSize': 67890});
    expect(old.backupFingerprint, isEmpty);
    expect(old.autoFingerprint, isEmpty);
    final saved = Settings.fromJson(w.settings.toJson());
    expect(saved.backupFingerprint, w.settings.backupFingerprint);
  });

  test('a project file with the same name and size but other content comes back, and nothing comes twice', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true), other = Workspace(Vault(null, MemoryStore()), practice: true);
    for (final x in [w, other]) {
      await x.open();
      addTearDown(x.dispose);
    }
    Attachment file(List<int> bytes) => Attachment(name: 'photo.bin', mime: 'application/octet-stream', bytes: Uint8List.fromList(bytes));
    Attachment note() => Attachment(name: 'note.txt', mime: 'text/plain', bytes: Uint8List.fromList(utf8.encode('ABC')), text: 'ABC');
    w.projects.add(Project(id: 'p', name: 'Project', files: [file([1, 2, 3]), note()]));
    other.projects.add(Project(id: 'p', name: 'Project', files: [file([1, 9, 3]), note()]));
    final backup = await w.backup(null);
    expect(await other.restoreBackup(backup, ''), greaterThan(0));
    expect([for (final f in other.projects.single.files) (f.name, f.text ?? f.bytes.join(' '))], [('photo.bin', '1 9 3'), ('note.txt', 'ABC'), ('photo.bin', '1 2 3')]);
    expect(await other.restoreBackup(backup, ''), 0);
  });

  test('when everything was deleted, the last automatic backup stays', () async {
    var now = DateTime(2026, 12, 31, 12);
    final w = Workspace(Vault(null, MemoryStore()), practice: true, clock: () => now);
    await w.open();
    addTearDown(w.dispose);
    final kept = <String>[];
    Future<bool> keep(String _, String backup) async {
      kept.add(backup);
      return true;
    }

    w.projects.add(Project(name: 'Project', files: []));
    w.lockBackups(false);
    w.backedUp(null);
    await w.backUpItself(keep);
    expect(kept, hasLength(1));
    w.projects.clear();
    await w.backUpItself(keep);
    expect(kept, hasLength(1), reason: 'an empty backup must not replace a full one');
    now = now.add(const Duration(days: 1));
    expect(w.remindOfBackup(), isFalse);
  });

  test('accepting an answer and giving an AI a job are something new too', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true);
    await w.open();
    addTearDown(w.dispose);
    final answer = Message(who: 'gpt-oss', name: 'GPT-OSS', text: 'Yes');
    w.current!.messages.add(answer);
    w.lockBackups(false);
    w.backedUp(null);
    var kept = 0;
    Future<bool> keep(String _, String __) async {
      kept++;
      return true;
    }

    await w.backUpItself(keep);
    answer.accepted = true;
    await w.backUpItself(keep);
    expect(kept, 2);
    w.current!.seats.first.job = 'Checks the numbers';
    await w.backUpItself(keep);
    expect(kept, 3);
  });

  test('a job and another AI at the table count before the first message, and an untouched new chat does not', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true);
    await w.open();
    addTearDown(w.dispose);
    w.projects.add(Project(name: 'Project', files: []));
    w.lockBackups(false);
    w.backedUp(null);
    final kept = <String>[];
    Future<bool> keep(String _, String backup) async {
      kept.add(backup);
      return true;
    }

    Future<void> expectBackup(int count, String why) async {
      await w.backUpItself(keep);
      expect(kept, hasLength(count), reason: why);
    }

    await expectBackup(1, 'the first one');
    expect(w.current!.messages, isEmpty);
    w.newChat(project: w.projects.single.id);
    await expectBackup(1, 'nobody touched the new chat');
    w.current!.seats.first.job = 'Checks the numbers';
    await expectBackup(2, 'a job');
    w.settings.team = [...w.settings.team.reversed];
    await expectBackup(3, 'other AIs at the table');

    // A job alone is worth a backup, and it comes back.
    w.projects.clear();
    await expectBackup(4, 'only the job is left');
    final data = await Vault.openWithPassword(kept.last, '') as Map;
    expect(jsonEncode(data['chats']), contains('Checks the numbers'));
  });

  test('the same file twice in a backup comes back once', () async {
    final w = Workspace(Vault(null, MemoryStore()), practice: true), other = Workspace(Vault(null, MemoryStore()), practice: true);
    for (final x in [w, other]) {
      await x.open();
      addTearDown(x.dispose);
    }
    Attachment file() => Attachment(name: 'photo.bin', mime: 'application/octet-stream', bytes: Uint8List.fromList([1, 2, 3]));
    w.projects.add(Project(id: 'p', name: 'Project', files: [file(), file()]));
    other.projects.add(Project(id: 'p', name: 'Project', files: []));
    final backup = await w.backup(null);
    await other.restoreBackup(backup, '');
    expect(other.projects.single.files, hasLength(1));
    expect(await other.restoreBackup(backup, ''), 0);
  });

  test('a new project restores each distinct attachment once without losing changed contents', () async {
    final source = Workspace(Vault(null, MemoryStore()), practice: true);
    final destination = Workspace(Vault(null, MemoryStore()), practice: true);
    for (final w in [source, destination]) {
      await w.open();
      addTearDown(w.dispose);
    }

    Attachment file(int middle) => Attachment(
          name: 'photo.bin',
          mime: 'application/octet-stream',
          bytes: Uint8List.fromList([1, middle, 3]),
        );
    source.projects.add(Project(
      id: 'new-project',
      name: 'Project',
      files: [file(2), file(2), file(9), file(9)],
    ));
    expect(destination.projects, isEmpty);
    final backup = await source.backup(null);

    expect(await destination.restoreBackup(backup, ''), greaterThan(0));
    final project = destination.projects.single;
    expect(project.id, 'new-project');
    expect(project.name, 'Project');
    expect([for (final f in project.files) f.bytes.toList()], [
      [1, 2, 3],
      [1, 9, 3],
    ]);
    expect(await destination.restoreBackup(backup, ''), 0);
    expect(project.files, hasLength(2));
    expect(source.projects.single.files, hasLength(4));
  });
}
