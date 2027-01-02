import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/project_archive.dart';
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';

Uint8List zipped(Map<String, String> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, utf8.encode(entry.value)));
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ZIP source is exact, fingerprinted, skips secrets and binary paths', () {
    final bytes = zipped({
      'lib/main.dart': 'void main() { print("hello"); }\n',
      '.env': 'SECRET=not-for-an-ai',
      'assets/photo.png': 'not source',
      'key.properties': 'do not send',
    });
    final result = readProjectZip('project.zip', bytes);
    expect(result.digest, sha256.convert(bytes).toString());
    expect(result.included, 1);
    expect(result.skipped, 3);
    final file = result.files.singleWhere((f) => f.name.endsWith('/lib/main.dart'));
    expect(file.text, 'void main() { print("hello"); }\n');
    expect(file.projectSource, isTrue);
    expect(Attachment.fromJson(file.toJson()).projectSource, isTrue);
    expect(result.files.first.text, contains(sha256.convert(utf8.encode(file.text!)).toString()));
    expect(result.files.any((f) => f.text!.contains('not-for-an-ai')), isFalse);
  });

  test('large source is divided into exact bounded chunks, including emoji', () {
    final source = 'a' * 5999 + '😀' + 'b' * 6500;
    final result = readProjectZip('project.zip', zipped({'source.dart': source}));
    final chunks = result.files.where((f) => f.name.contains('/source.dart'));
    expect(chunks.length, greaterThan(1));
    expect(chunks.map((f) => f.text!).join(), source);
    expect(chunks.every((f) => projectPromptSize([f]) <= projectPromptLimit), isTrue);
    expect(projectPromptSize(chunks), greaterThan(projectPromptLimit));
  });

  test('different revision keeps exact content and different snapshot identity', () {
    final old = readProjectZip('project.zip', zipped({'src/main.dart': 'old'}));
    final next = readProjectZip('project.zip', zipped({'src/main.dart': 'new'}));
    expect(old.digest, isNot(next.digest));
    expect(old.files.last.name, isNot(next.files.last.name));
    expect(old.files.last.text, 'old');
    expect(next.files.last.text, 'new');
  });

  test('invalid or unsafe archive is rejected; no partial import', () {
    expect(() => readProjectZip('x.zip', Uint8List(22)), throwsA(isA<ProjectZipError>()));
    expect(() => readProjectZip('x.zip', zipped({'../secret.dart': 'bad'})), throwsA(isA<ProjectZipError>()));
    expect(() => readProjectZip('x.zip', zipped({'.env': 'nothing to import'})), throwsA(isA<ProjectZipError>()));
  });

  test('large declared size and corrupt CRC rejected before accepting source', () {
    final bytes = zipped({'main.dart': 'final value = 42;'});
    final data = ByteData.sublistView(bytes);
    final central = data.getUint32(bytes.length - 22 + 16, Endian.little);
    final wrong = Uint8List.fromList(bytes);
    ByteData.sublistView(wrong).setUint32(central + 24, projectFileLimit + 1, Endian.little);
    expect(() => readProjectZip('x.zip', wrong), throwsA(isA<ProjectZipError>()));
    final corrupt = Uint8List.fromList(bytes);
    ByteData.sublistView(corrupt).setUint32(central + 16, 0, Endian.little);
    expect(() => readProjectZip('x.zip', corrupt), throwsA(isA<ProjectZipError>()));
  });

  test('AI answer is stored as unmodified text, not an automatic source edit', () {
    const answer = 'Here is the correction:\n```dart\nfinal answer = 42;\n```';
    final snapshot = projectAnswerSnapshot('answer.md', answer);
    expect(snapshot.files.last.text, answer);
    expect(snapshot.digest, sha256.convert(utf8.encode(answer)).toString());
    expect(() => projectAnswerSnapshot('../answer.md', answer), throwsA(isA<ProjectZipError>()));
  });

  test('snapshot is same-account, same-project, append-only and not resent automatically', () async {
    final workspace = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: Duration.zero);
    addTearDown(workspace.dispose);
    await workspace.open();
    final project = Project(name: 'One');
    workspace.projects.add(project);
    final chat = workspace.newChat(project: project.id);
    final snapshot = projectAnswerSnapshot('answer.md', 'copy of provider answer');
    expect(await workspace.addProjectSnapshot(project, snapshot, workspace.visit - 1), isFalse);
    expect(project.files, isEmpty);
    final visit = workspace.visit;
    expect(await workspace.addProjectSnapshot(project, snapshot, visit), isTrue);
    expect(await workspace.addProjectSnapshot(project, snapshot, visit), isTrue);
    expect(project.files.length, snapshot.files.length);
    expect(workspace.projectSourcesAllowed(chat, snapshot.files), isTrue);
    final previous = Message(who: 'user', name: '', files: snapshot.files);
    final next = Message(who: 'user', name: '', text: 'new question');
    expect(workspace.earlierFiles([previous, next], next, chat.seats.first.ai), isEmpty);
    final other = workspace.newChat(fresh: true);
    expect(workspace.projectSourcesAllowed(other, snapshot.files), isFalse);
    expect(await workspace.send('do not send', files: snapshot.files), isFalse);
  });
}
