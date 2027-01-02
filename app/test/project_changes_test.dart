import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collabrater/languages.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/project_archive.dart';
import 'package:collabrater/project_changes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ProjectFiles version(String name, Map<String, String> files) {
  final zip = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    zip.addFile(ArchiveFile.bytes(key, utf8.encode(value)));
  }
  return readProjectZip(name, Uint8List.fromList(ZipEncoder().encodeBytes(zip)));
}

String shown(Iterable<LineChange> lines) => [for (final l in lines) '${l.sign}${l.text}'].join('\n');

void main() {
  test('a changed line goes and comes, and everything else stays', () {
    expect(shown(lineChanges('a\nb\nc\n', 'a\nB\nc\nd\n')), ' a\n-b\n+B\n c\n+d');
    expect(lineChanges('', ''), isEmpty);
    expect(shown(lineChanges('', 'a\nb')), '+a\n+b');
    expect(shown(lineChanges('a\nb', '')), '-a\n-b');
    expect(shown(lineChanges('a\nb\nc\nd', 'b\nc\nx\nd')), '-a\n b\n c\n+x\n d');
  });

  test('both versions can always be put together again, also when there is too much to look at', () {
    final old = [for (var i = 0; i < 400; i++) 'line ${i * 7 % 50}'], now = [for (var i = 0; i < 380; i++) 'line ${i * 11 % 60}'];
    for (final most in [1200, 5]) {
      final all = lineChanges(old.join('\n'), now.join('\n'), most: most);
      expect([for (final l in all) if (l.sign != '+') l.text], old);
      expect([for (final l in all) if (l.sign != '-') l.text], now);
    }
  });

  test('a line break at the end of a file that comes or goes is shown, and so is a Windows line ending', () {
    final gone = lineChanges('a\nb\n', 'a\nb');
    expect([for (final l in gone) (l.sign, l.text, l.shown)], [(' ', 'a', 'a'), ('-', 'b', 'b↵'), ('+', 'b', 'b')]);
    expect([for (final l in lineChanges('a\nb', 'a\nb\n')) (l.sign, l.shown)], [(' ', 'a'), ('-', 'b'), ('+', 'b↵')]);
    expect(lineChanges('a\nb\n', 'a\nb\n').every((l) => l.sign == ' ' && !l.showsEnd), isTrue);
    expect([for (final l in lineChanges('a\r\n', 'a\n')) l.shown], [r'a\r', 'a']);
    expect(changesBetween(version('p.zip', {'a.dart': 'x\n', 'b.dart': 'y'}), version('p.zip', {'a.dart': 'x', 'b.dart': 'y'})).single.lines, hasLength(2));
  });

  test('only what changed is shown, with a little around it', () {
    final old = [for (var i = 0; i < 100; i++) 'line $i'], now = [...old]..[50] = 'new';
    final few = shortened(lineChanges(old.join('\n'), now.join('\n')));
    expect(shown(few), '…\n line 47\n line 48\n line 49\n-line 50\n+new\n line 51\n line 52\n line 53\n…');
  });

  test('files that are new, gone or changed, and a saved answer is compared with its own file only', () {
    final one = version('p.zip', {'lib/a.dart': 'a\n', 'lib/b.dart': 'b\n', 'README.md': 'same\n'});
    final two = version('p.zip', {'lib/a.dart': 'A\n', 'lib/c.dart': 'c\n', 'README.md': 'same\n'});
    expect([for (final c in changesBetween(one, two)) (c.path, c.mark, c.plus, c.minus)], [
      ('lib/a.dart', FileMark.changed, 1, 1), ('lib/b.dart', FileMark.gone, 0, 1), ('lib/c.dart', FileMark.added, 1, 0),
    ]);
    expect(changesBetween(one, one), isEmpty);
    // A ZIP with one file left is the whole project, so the others are gone. That holds for the versions as they are kept, too.
    final small = version('p.zip', {'lib/a.dart': 'a\n'});
    for (final (old, now) in [(one, small), (keptVersion(one.version, packProject(one).bytes), keptVersion(small.version, packProject(small).bytes))]) {
      expect([for (final c in changesBetween(old, now)) (c.path, c.mark)], [('README.md', FileMark.gone), ('lib/b.dart', FileMark.gone)]);
      expect([for (final c in changesBetween(now, old)) (c.path, c.mark)], [('README.md', FileMark.added), ('lib/b.dart', FileMark.added)]);
    }
    final answer = projectAnswer('a.dart', 'a\nmore\n');
    expect(changesBetween(one, keptVersion(answer.version, packProject(answer).bytes)).single.mark, FileMark.changed);
    expect([for (final c in changesBetween(one, projectAnswer('a.dart', 'a\nmore\n'))) (c.path, c.mark, c.plus, c.minus)], [('a.dart', FileMark.changed, 1, 0)]);
    expect([for (final c in changesBetween(one, projectAnswer('other.dart', 'x\n'))) c.mark], [FileMark.added]);
  });

  testWidgets('picking another version while the first ones are still being read shows the picked one', (tester) async {
    final project = Project(name: 'One')
      ..files.addAll([
        for (final word in ['one', 'two', 'three']) packProject(version('p.zip', {'lib/a.dart': '$word\n', 'lib/$word.dart': 'x\n'})),
      ]);
    await tester.pumpWidget(MaterialApp(
      supportedLocales: appLocales,
      localizationsDelegates: languageDelegates,
      locale: const Locale('en'),
      home: Scaffold(body: ProjectChanges(project.files)),
    ));
    await tester.pump();
    // Nothing has been read yet when the other version is picked.
    tester.widget<DropdownButtonFormField<Attachment>>(find.byKey(const Key('changesOld'))).onChanged!(project.files.first);
    await tester.pump();
    final row = find.byKey(const Key('change-lib/one.dart'));
    for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(row, findsOneWidget);
    expect(find.byKey(const Key('change-lib/two.dart')), findsNothing);
    expect(find.byKey(const Key('change-lib/three.dart')), findsOneWidget);
  });

  testWidgets('the changes show on the screen in every language, also on a small phone', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = Project(name: 'One')
      ..files.addAll([
        packProject(version('p.zip', {'lib/a.dart': 'one\ntwo\n'})),
        packProject(version('p.zip', {'lib/a.dart': 'one\n2\n'})),
      ]);
    Future<void> look() => tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    for (final code in appLanguages.keys) {
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(code),
        supportedLocales: appLocales,
        localizationsDelegates: languageDelegates,
        locale: code == 'zh_Hant' ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant') : Locale(code),
        home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => showProjectChanges(context, project), child: const Text('open')))),
      ));
      await tester.pump();
      await tester.tap(find.text('open'));
      await tester.pump();
      final row = find.byKey(const Key('change-lib/a.dart'));
      for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
        await look();
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(row, findsOneWidget, reason: code);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('− two'), findsOneWidget, reason: code);
      expect(find.text('+ 2'), findsOneWidget, reason: code);
      await tester.tap(find.byKey(const Key('changesBack')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: code);
    }
  });
}
