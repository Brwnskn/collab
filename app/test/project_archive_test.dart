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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A device that is full from one moment on.
class _FullVault extends Vault {
  _FullVault() : super(null, MemoryStore());
  bool full = false;
  @override
  Future<void> save(Map<String, dynamic> data) => full ? Future.error(StateError('full')) : super.save(data);
}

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
    expect(kept.name, result.version);
    final again = readProjectZip(kept.name, kept.bytes);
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
    String cut(Uint8List plain, (int, int) p) => utf8.decode(Uint8List.sublistView(plain, p.$1, p.$2));
    final text = [for (var i = 0; i < 3000; i++) 'line $i 😀 Ж 中'].join('\n'), plain = Uint8List.fromList(utf8.encode(text));
    for (final room in [1000, 7400, 99400]) {
      final parts = partsOf(plain, room);
      expect(parts.map((p) => cut(plain, p)).join(), text);
      expect(parts.every((p) => p.$2 - p.$1 <= room), isTrue);
      expect(parts.take(parts.length - 1).every((p) => plain[p.$2 - 1] == 0x0a), isTrue);
    }
    // One line without an end: no sign is cut in two.
    final one = '${'a' * 998}😀${'中' * 1500}', long = Uint8List.fromList(utf8.encode(one));
    expect(partsOf(long, 1000).first.$2, 998);
    expect(partsOf(long, 1000).map((p) => cut(long, p)).join(), one);
    expect(partsOf(Uint8List(0), 1000), [(0, 0)]);
  });

  test('the list holds no words, ticked files come back exactly, and two versions of a file stay together', () {
    final text = 'final line = 1;\n' * 2000;
    final old = packProject(readProjectZip('p.zip', zipped({'lib/a.dart': text, 'lib/b.dart': 'old'})));
    final next = packProject(readProjectZip('p.zip', zipped({'lib/a.dart': text, 'lib/b.dart': 'new'})));
    final list = indexProject(old.name, old.bytes, 8000);
    expect(list.map((p) => p.label).first, 'lib/a.dart [1/${list.length - 1}]');
    expect(list.every((p) => p.cost <= 8000), isTrue);
    final parts = readPicks(old.name, old.bytes, list);
    expect(parts.take(list.length - 1).map((f) => asWords(f).text).join(), text);
    expect(parts.every((f) => f.text == null), isTrue, reason: 'each is a file of its own, so the chats do not get larger');
    expect(projectPromptSize(parts), list.fold<int>(0, (sum, p) => sum + p.cost));
    final both = batchesOf([...list, ...indexProject(next.name, next.bytes, 8000)], 8000);
    expect(both.every((b) => b.fold<int>(0, (sum, p) => sum + p.cost) <= 8000), isTrue);
    expect(both.expand((b) => b).length, list.length * 2);
    expect(both.last.map((p) => p.label).toList().reversed.take(2), ['lib/b.dart', 'lib/b.dart']);
    expect(() => readPicks(next.name, next.bytes, [list.last]), throwsA(isA<ProjectZipError>()), reason: 'another version has other words');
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
    expect(readProjectZip(kept.version, packProject(kept).bytes).files.single.text, answer);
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
    final part = (await workspace.projectParts(project, indexProject(version.name, version.bytes, 8000))).single;
    expect(asWords(part).text, 'copy of an answer');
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

  test('a version that could not be taken out of the saved work is still there', () async {
    final store = _FullVault(), workspace = Workspace(store, practice: true, practicePause: Duration.zero);
    addTearDown(workspace.dispose);
    await workspace.open();
    final project = Project(name: 'One');
    workspace.projects.add(project);
    final version = packProject(projectAnswer('answer.md', 'words'));
    expect(await workspace.addProjectVersion(project, version, workspace.visit), isTrue);
    store.full = true;
    expect(await workspace.removeProjectVersion(project, version, workspace.visit), isFalse);
    expect(project.files, [version]);
    store.full = false;
  });

  test('more than one message holds goes out in several by itself, and then the AIs are asked for one answer', () async {
    final workspace = Workspace(Vault(null, MemoryStore()), practice: true, practicePause: Duration.zero);
    addTearDown(workspace.dispose);
    await workspace.open();
    final project = Project(name: 'One');
    workspace.projects.add(project);
    final chat = workspace.newChat(project: project.id);
    final version = packProject(readProjectZip('p.zip', zipped({'lib/a.dart': 'final line = 1;\n' * 1300})));
    await workspace.addProjectVersion(project, version, workspace.visit);
    final room = workspace.projectRoom(chat), batches = batchesOf(indexProject(version.name, version.bytes, room), room);
    expect(batches.length, 3);
    final told = <(int, int)?>{};
    workspace.addListener(() => told.add(workspace.review));
    expect(await workspace.reviewProject(chat, 'Find the mistakes', batches, last: 'Now all together.'), 4);
    final mine = [for (final m in chat.messages) if (m.who == 'user') m];
    expect([for (final m in mine) m.text], ['Find the mistakes (1/3)', 'Find the mistakes (2/3)', 'Find the mistakes (3/3)', 'Find the mistakes\nNow all together.']);
    expect([for (final m in mine) m.files.length], [1, 1, 1, 0]);
    expect(told, containsAll([(1, 3), (2, 3), (3, 3), null]));
    expect(workspace.review, isNull);
    // Stop ends all of it.
    workspace.addListener(() {
      if (workspace.review == (2, 3) && workspace.busy) workspace.stop();
    });
    expect(await workspace.reviewProject(chat, 'Again', batches, last: 'Now all together.'), lessThan(3));
    expect(chat.messages.where((m) => m.text == 'Again\nNow all together.'), isEmpty);
    // An AI that comes to the table on the way was not in the question, so no more files go out.
    var joined = false;
    void join() {
      if (joined || workspace.review != (2, 3) || workspace.busy) return;
      joined = true;
      chat.seats.add(Seat(['claude', 'grok', 'chatgpt', 'gemini'].firstWhere((a) => !chat.seats.any((s) => s.ai == a))));
    }

    workspace.addListener(join);
    expect(await workspace.reviewProject(chat, 'Somebody new', batches, last: 'Now all together.'), 1);
    expect(joined, isTrue);
    expect(chat.messages.where((m) => m.text == 'Somebody new (2/3)'), isEmpty);
    workspace.removeListener(join);
    chat.seats.removeLast();
    // A version that is gone sends nothing.
    await workspace.removeProjectVersion(project, version, workspace.visit);
    final before = chat.messages.length;
    await expectLater(workspace.reviewProject(chat, 'Once more', batches, last: 'x'), throwsA(isA<ProjectZipError>()));
    expect(chat.messages.length, before);
    expect(workspace.review, isNull);
  });

  test('project files and the conversation share the room that an AI has', () async {
    final sent = <String>[];
    final w = Workspace(Vault(null, MemoryStore()), practice: true, needsKeys: true, practicePause: Duration.zero, makeClient: () => MockClient((r) async {
          if (r.method == 'GET') return http.Response('{"data":[{"id":"gpt-6-mini"}]}', 200);
          final check = r.body.contains('You check a chat for safety');
          // The watchdog looks at the answers afterwards, and gets no files.
          if (!check && !r.body.contains('You are the watchdog')) sent.add(r.body);
          final text = check ? '{"level":"green","category":"none"}' : 'Seen.';
          return http.Response('data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': text})}\n\n', 200);
        }));
    addTearDown(w.dispose);
    await w.open();
    await w.addKey('chatgpt', 'a-key');
    expect(w.seat('chatgpt'), isTrue);
    w
      ..seatKeyed()
      ..finishSetup();
    final project = Project(name: 'One'), chat = w.current!;
    w.projects.add(project);
    chat.project = project.id;
    final version = packProject(readProjectZip('p.zip', zipped({'lib/a.dart': 'final line = 1;\n' * 6000})));
    expect(await w.addProjectVersion(project, version, w.visit), isTrue);
    chat.messages.addAll([for (var i = 0; i < 300; i++) Message(who: 'user', name: '', text: 'old words ' * 100)]);
    await w.send('Without a file');
    final without = sent.last.length;
    final room = w.projectRoom(chat), picks = indexProject(version.name, version.bytes, room);
    expect(picks, hasLength(1));
    await w.send('With a file', files: await w.projectParts(project, picks));
    expect(sent.last, contains('final line = 1;'));
    // A new line takes two signs in what is sent, and the file has 6000 of them.
    expect(sent.last.length, lessThan(without + 10000), reason: 'the conversation makes room for the file');
  });
}
