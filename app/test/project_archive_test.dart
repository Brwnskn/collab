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

  test('ZIP source is exact and fingerprinted; secrets and pictures are left out, and are not kept either', () {
    final bytes = zipped({
      'lib/main.dart': 'void main() { print("hello"); }\n',
      '.env': 'SECRET=not-for-an-ai',
      'assets/photo.png': 'not source',
      'key.properties': 'do not send',
    });
    final result = readProjectZip('project.zip', bytes);
    expect(result.digest, sha256.convert(bytes).toString());
    expect(result.version, 'project@${result.digest.substring(0, 16)}.zip');
    expect(result.files.single.path, 'lib/main.dart');
    expect(result.files.single.text, 'void main() { print("hello"); }\n');
    expect(result.files.single.hash, sha256.convert(utf8.encode(result.files.single.text)).toString());
    expect(result.skipped, 3);
    final kept = packProject(result);
    expect(kept.projectSource, isTrue);
    expect(kept.text, isNull, reason: 'so it is a file of its own, and the chats do not get larger');
    final again = unpackProject(kept.name, kept.bytes);
    expect(again.version, result.version);
    expect([for (final f in again.files) (f.path, f.text, f.hash)], [for (final f in result.files) (f.path, f.text, f.hash)]);
    expect(latin1.decode(kept.bytes), isNot(contains('.env')));
  });

  test('a project as large as CollabRater itself comes in, and one file that is too large does not stop the rest', () {
    final line = 'final words = "a line of code";\n';
    final large = line * (3 * 1024 * 1024 ~/ line.length), tooLarge = line * (9 * 1024 * 1024 ~/ line.length);
    final result = readProjectZip('project.zip', zipped({
      for (var i = 0; i < 5; i++) 'lib/words$i.dart': large,
      'lib/generated.dart': tooLarge,
      'lib/main.dart': 'void main() {}',
    }));
    expect(result.files.length, 6);
    expect(result.bytes, greaterThan(14 * 1024 * 1024));
    expect(result.skipped, 1);
  });

  test('a long file is cut at the ends of lines, into parts that fit, and nothing is lost', () {
    final text = [for (var i = 0; i < 3000; i++) 'line $i 😀'].join('\n');
    for (final room in [1000, 7400, 99400]) {
      final parts = partsOf(text, room);
      expect(parts.map((p) => text.substring(p.$1, p.$2)).join(), text);
      expect(parts.every((p) => p.$2 - p.$1 <= room), isTrue);
      expect(parts.take(parts.length - 1).every((p) => text[p.$2 - 1] == '\n'), isTrue);
    }
    // One line without an end: no sign is cut in two.
    final one = '${'a' * 999}😀${'b' * 1500}', cut = partsOf(one, 1000);
    expect(cut.first.$2, 999);
    expect(cut.map((p) => one.substring(p.$1, p.$2)).join(), one);
    expect(partsOf('', 1000), [(0, 0)]);
    final file = ProjectFile('lib/a.dart', one, 'hash'), part = projectPart('p@1.zip', file, cut[1], 2, cut.length);
    expect(part.name, 'p@1.zip/lib/a.dart [2/${cut.length}]');
    expect(part.text, one.substring(cut[1].$1, cut[1].$2));
  });

  test('another revision is another version with its own fingerprints', () {
    final old = readProjectZip('project.zip', zipped({'src/main.dart': 'old', 'src/same.dart': 'same'}));
    final next = readProjectZip('project.zip', zipped({'src/main.dart': 'new', 'src/same.dart': 'same'}));
    expect(old.version, isNot(next.version));
    expect(old.files.first.hash, isNot(next.files.first.hash));
    expect(old.files.last.hash, next.files.last.hash);
  });

  test('a broken, unsafe, empty or changed ZIP is refused, and each says why', () {
    Matcher why(String reason) => throwsA(isA<ProjectZipError>().having((e) => e.reason, 'reason', reason));
    expect(() => readProjectZip('x.zip', Uint8List(22)), why('format'));
    expect(() => readProjectZip('x.zip', zipped({'../secret.dart': 'bad'})), why('format'));
    expect(() => readProjectZip('x.zip', zipped({'.env': 'nothing to import'})), why('empty'));
    final bytes = zipped({'main.dart': 'final value = 42;'});
    final central = ByteData.sublistView(bytes).getUint32(bytes.length - 22 + 16, Endian.little);
    final changed = Uint8List.fromList(bytes);
    ByteData.sublistView(changed).setUint32(central + 16, 0, Endian.little);
    expect(() => readProjectZip('x.zip', changed), why('format'));
  });

  test('an answer is kept as it was written, and one with a secret key is not', () {
    const answer = 'Here is the correction:\n```dart\nfinal answer = 42;\n```';
    final kept = projectAnswer('answer.md', answer);
    expect(kept.files.single.text, answer);
    expect(kept.digest, sha256.convert(utf8.encode(answer)).toString());
    expect(unpackProject(kept.version, packProject(kept).bytes).files.single.text, answer);
    expect(() => projectAnswer('../answer.md', answer), throwsA(isA<ProjectZipError>()));
    expect(() => projectAnswer('answer', answer), throwsA(isA<ProjectZipError>()), reason: 'a name needs an ending');
    expect(() => projectAnswer('answer.md', 'key: ghp_${'a' * 30}'), throwsA(isA<ProjectZipError>()));
  });

  test('files stay with one person and one project, are kept once, can be removed, and are not sent again by themselves', () async {
    final workspace = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: Duration.zero);
    addTearDown(workspace.dispose);
    await workspace.open();
    final project = Project(name: 'One');
    workspace.projects.add(project);
    final chat = workspace.newChat(project: project.id);
    final answer = projectAnswer('answer.md', 'copy of an answer'), version = packProject(answer);
    expect(await workspace.addProjectVersion(project, version, workspace.visit - 1), isFalse);
    expect(project.files, isEmpty);
    expect(await workspace.addProjectVersion(project, version, workspace.visit), isTrue);
    expect(await workspace.addProjectVersion(project, packProject(answer), workspace.visit), isTrue);
    expect(project.files, [version]);
    final part = projectPart(answer.version, answer.files.single, (0, 17), 1, 1);
    expect(workspace.projectSourcesAllowed(chat, [part]), isTrue);
    expect(workspace.projectSourcesAllowed(chat, [version]), isFalse, reason: 'the whole ZIP never goes to an AI');
    final previous = Message(who: 'user', name: '', files: [part]), next = Message(who: 'user', name: '', text: 'new question');
    expect(workspace.earlierFiles([previous, next], next, chat.seats.first.ai), isEmpty);
    // The AI that takes the least decides how much fits.
    final room = workspace.projectRoom(chat);
    expect(room, greaterThanOrEqualTo(8000));
    final tooMuch = Attachment(name: '${version.name}/a.dart', mime: 'text/plain', bytes: Uint8List(0), text: 'a' * room, projectSource: true);
    expect(await workspace.send('too much', files: [tooMuch]), isFalse);
    final other = workspace.newChat(fresh: true);
    expect(workspace.projectSourcesAllowed(other, [part]), isFalse);
    expect(await workspace.send('do not send', files: [part]), isFalse);
    workspace.newChat(project: project.id);
    expect(await workspace.removeProjectVersion(project, version, workspace.visit - 1), isFalse);
    expect(project.files, [version]);
    expect(await workspace.removeProjectVersion(project, version, workspace.visit), isTrue);
    expect(project.files, isEmpty);
    expect(await workspace.removeProjectVersion(project, version, workspace.visit), isFalse);
    expect(workspace.projectSourcesAllowed(workspace.current!, [part]), isFalse);
  });
}
