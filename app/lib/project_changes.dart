import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'languages.dart';
import 'models.dart';
import 'project_archive.dart';
import 'ui.dart';

/// What changed between two versions in a project. It is worked out on the device: no AI is asked and nothing leaves it.

enum FileMark { added, gone, changed }

class FileChange {
  const FileChange(this.path, this.mark, this.lines);
  final String path;
  final FileMark mark;
  final List<LineChange> lines;
  int get plus => lines.where((l) => l.sign == '+').length;
  int get minus => lines.where((l) => l.sign == '-').length;
}

/// One line. [sign] is + for a new line, - for one that is gone, a space for one that stayed, and … where lines that stayed are left out.
class LineChange {
  const LineChange(this.sign, this.text, {this.newline = false});
  final String sign, text;

  /// The file ends with a line break after this line, and in the other version it does not.
  final bool newline;

  /// What is on the screen. Two lines that differ only in how they end would look the same, so the ending is shown.
  String get shown {
    final windows = sign != ' ' && text.endsWith('\r');
    return '${windows ? '${text.substring(0, text.length - 1)}\\r' : text}${newline ? '↵' : ''}';
  }

  bool get showsEnd => newline || (sign != ' ' && text.endsWith('\r'));
}

List<String> _linesOf(String text) {
  if (text.isEmpty) return const [];
  final lines = text.split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}

/// The fewest lines that have to go and to come to make [old] into [now]. Where the two have hardly anything in common,
/// it says that all of the old lines are gone and all of the new ones are new, which is true as well and keeps a phone quick.
List<LineChange> lineChanges(String old, String now, {int most = 1200}) {
  final a = _linesOf(old), b = _linesOf(now);
  // A line break at the very end that came or went is a change too. Its line is marked here, so that it differs from the other one.
  if (a.isNotEmpty && b.isNotEmpty && old.endsWith('\n') != now.endsWith('\n')) {
    final ends = old.endsWith('\n') ? a : b;
    ends.last = '${ends.last}\n';
  }
  var start = 0, endA = a.length, endB = b.length;
  while (start < endA && start < endB && a[start] == b[start]) {
    start++;
  }
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final n = endA - start, m = endB - start;
  final middle = <LineChange>[];
  final steps = <Int32List>[];
  var found = false;
  final limit = n + m < most ? n + m : most, zero = limit + 1;
  final v = Int32List(2 * limit + 3);
  search:
  for (var d = 0; d <= limit; d++) {
    // Only the part that this step can have touched is kept, so the memory stays small.
    steps.add(Int32List.fromList(Int32List.sublistView(v, zero - d - 1, zero + d + 2)));
    for (var k = -d; k <= d; k += 2) {
      var x = k == -d || (k != d && v[zero + k - 1] < v[zero + k + 1]) ? v[zero + k + 1] : v[zero + k - 1] + 1;
      var y = x - k;
      while (x < n && y < m && a[start + x] == b[start + y]) {
        x++;
        y++;
      }
      v[zero + k] = x;
      if (x >= n && y >= m) {
        found = true;
        break search;
      }
    }
  }
  if (found) {
    var x = n, y = m;
    for (var d = steps.length - 1; d >= 0; d--) {
      final before = steps[d], mid = d + 1, k = x - y;
      final down = k == -d || (k != d && before[mid + k - 1] < before[mid + k + 1]);
      final fromK = down ? k + 1 : k - 1, fromX = d == 0 ? 0 : before[mid + fromK], fromY = d == 0 ? 0 : fromX - fromK;
      while (x > fromX && y > fromY) {
        middle.add(LineChange(' ', a[start + --x]));
        y--;
      }
      if (d == 0) break;
      if (down) {
        middle.add(LineChange('+', b[start + --y]));
      } else {
        middle.add(LineChange('-', a[start + --x]));
      }
    }
  } else {
    middle
      ..addAll([for (var i = endB - 1; i >= start; i--) LineChange('+', b[i])])
      ..addAll([for (var i = endA - 1; i >= start; i--) LineChange('-', a[i])]);
  }
  return [
    for (var i = 0; i < start; i++) LineChange(' ', a[i]),
    for (final l in middle.reversed) l.text.endsWith('\n') ? LineChange(l.sign, l.text.substring(0, l.text.length - 1), newline: true) : l,
    for (var i = endA; i < a.length; i++) LineChange(' ', a[i]),
  ];
}

/// Only what changed, with [around] lines before and after it.
List<LineChange> shortened(List<LineChange> all, {int around = 3}) {
  final keep = List.filled(all.length, false);
  for (final (i, l) in all.indexed) {
    if (l.sign == ' ') continue;
    for (var j = i - around < 0 ? 0 : i - around; j <= i + around && j < all.length; j++) {
      keep[j] = true;
    }
  }
  final out = <LineChange>[];
  for (final (i, l) in all.indexed) {
    if (keep[i]) {
      out.add(l);
    } else if (out.isEmpty || out.last.sign != '…') {
      out.add(const LineChange('…', ''));
    }
  }
  return out;
}

String _baseOf(String path) => path.split('/').last;

/// A saved answer carries the fingerprint of its one file in its name. A ZIP carries the one of the ZIP, also when only one file is in it.
bool _isAnswer(ProjectFiles all) => all.files.length == 1 && all.version.endsWith('@${all.files.single.hash.substring(0, 16)}.zip');

/// Every file that is new, gone or changed. A saved answer is only compared with the file of that name, so the rest of the project does not
/// look as if it were gone. A ZIP always counts as the whole project: what is not in it any more is gone.
List<FileChange> changesBetween(ProjectFiles old, ProjectFiles now) {
  var before = old.files, after = now.files;
  List<ProjectFile> like(ProjectFile one, List<ProjectFile> all) {
    final same = [for (final f in all) if (f.path == one.path) f];
    if (same.isNotEmpty) return same;
    final named = [for (final f in all) if (_baseOf(f.path) == _baseOf(one.path)) f];
    return named.length == 1 ? [ProjectFile(one.path, named.single.text, named.single.hash)] : const [];
  }

  if (_isAnswer(now)) {
    before = like(after.single, before);
  } else if (_isAnswer(old)) {
    after = like(before.single, after);
  }
  final was = {for (final f in before) f.path: f}, is_ = {for (final f in after) f.path: f};
  final paths = {...was.keys, ...is_.keys}.toList()..sort();
  return [
    for (final path in paths)
      if (was[path]?.hash != is_[path]?.hash)
        FileChange(
          path,
          was[path] == null ? FileMark.added : is_[path] == null ? FileMark.gone : FileMark.changed,
          shortened(lineChanges(was[path]?.text ?? '', is_[path]?.text ?? '')),
        ),
  ];
}

/// A version as it is kept, under the name that it got when it came in.
ProjectFiles keptVersion(String name, Uint8List bytes) {
  final all = readProjectZip(name, bytes);
  return ProjectFiles(name, all.digest, all.files, all.skipped, all.bytes);
}

List<FileChange> _compare((String, Uint8List, String, Uint8List) two) => changesBetween(keptVersion(two.$1, two.$2), keptVersion(two.$3, two.$4));

/// Shows what changed between two versions of this project. The user picks both.
Future<void> showProjectChanges(BuildContext context, Project project) =>
    showDialog<void>(context: context, builder: (context) => ProjectChanges([...project.files.where((f) => f.projectSource)]));

class ProjectChanges extends StatefulWidget {
  const ProjectChanges(this.versions, {super.key});

  /// Two at least, the oldest first.
  final List<Attachment> versions;
  @override
  State<ProjectChanges> createState() => _ProjectChangesState();
}

class _ProjectChangesState extends State<ProjectChanges> {
  late Attachment _old = widget.versions[widget.versions.length - 2], _now = widget.versions.last;
  late Future<List<FileChange>> _changes = _read();
  FileChange? _open;

  /// The two are taken down before the wait. When the user picks others meanwhile, this still reads the ones that it opened,
  /// and the screen only waits for the newest.
  Future<List<FileChange>> _read() {
    final old = _old, now = _now;
    return Attachment.open([old, now], () => compute(_compare, (old.name, old.bytes, now.name, now.bytes)));
  }

  void _pick({Attachment? old, Attachment? now}) => setState(() {
        _old = old ?? _old;
        _now = now ?? _now;
        _open = null;
        _changes = _read();
      });

  Widget _choice(String label, String key, Attachment at, ValueChanged<Attachment> then) => DropdownButtonFormField<Attachment>(
        key: Key(key),
        isExpanded: true,
        initialValue: at,
        decoration: InputDecoration(labelText: label),
        items: [for (final v in widget.versions) DropdownMenuItem(value: v, child: Text(v.name, overflow: TextOverflow.ellipsis))],
        onChanged: (v) {
          if (v != null && v != at) then(v);
        },
      );

  @override
  Widget build(BuildContext context) {
    final t = T.of(context), open = _open;
    return AlertDialog(
      key: const Key('projectChanges'),
      title: Text(open?.path ?? t.projectChanges),
      content: SizedBox(
        width: 720,
        height: 520,
        child: open == null
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _choice(t.projectOld, 'changesOld', _old, (v) => _pick(old: v)),
                _choice(t.projectNew, 'changesNew', _now, (v) => _pick(now: v)),
                const SizedBox(height: 8),
                Expanded(
                  child: FutureBuilder(
                    future: _changes,
                    builder: (context, got) {
                      if (got.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                      if (got.hasError) return Text(t.projectBroken);
                      final all = got.data!;
                      if (all.isEmpty) return Text(t.projectSame, key: const Key('changesNone'));
                      return ListView.builder(
                        itemCount: all.length,
                        itemBuilder: (context, i) {
                          final c = all[i];
                          final count = '+${c.plus}  −${c.minus}';
                          return ListTile(
                            key: Key('change-${c.path}'),
                            dense: true,
                            leading: Icon(switch (c.mark) { FileMark.added => Icons.add, FileMark.gone => Icons.remove, FileMark.changed => Icons.edit_outlined }),
                            title: Text(c.path),
                            subtitle: Text(switch (c.mark) { FileMark.added => '${t.projectFileNew} · $count', FileMark.gone => '${t.projectFileGone} · $count', FileMark.changed => count }),
                            onTap: () => setState(() => _open = c),
                          );
                        },
                      );
                    },
                  ),
                ),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(open.lines.any((l) => l.showsEnd) ? '${t.projectLegend}\n${t.projectLineEnd}' : t.projectLegend, style: soft(context)),
                const SizedBox(height: 8),
                // Code is read from left to right in every language.
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: ListView.builder(
                      key: const Key('changedLines'),
                      itemCount: open.lines.length,
                      itemBuilder: (context, i) {
                        final l = open.lines[i];
                        // Light backgrounds with black words, and a sign as well, so nobody has to tell the colors apart.
                        final fill = switch (l.sign) { '+' => const Color(0xFFD5F5DC), '-' => const Color(0xFFFFDCDC), _ => Colors.white };
                        return Container(
                          color: fill,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          child: Text('${l.sign == '-' ? '−' : l.sign} ${l.shown}',
                              style: const TextStyle(color: Colors.black, fontFamily: 'monospace', fontFamilyFallback: ['Courier New', 'Menlo'], fontSize: 13)),
                        );
                      },
                    ),
                  ),
                ),
              ]),
      ),
      actions: [
        if (open != null) TextButton(key: const Key('changesBack'), onPressed: () => setState(() => _open = null), child: Text(t.back)),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.close)),
      ],
    );
  }
}
