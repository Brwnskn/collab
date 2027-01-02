import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:crypto/crypto.dart' show sha256;

import 'models.dart';

/// Local ZIP import. Nothing is unpacked into the device's folders, no code is started, and nothing goes to an AI by importing.
/// A whole project fits: CollabRater's own has 13 MB of text, and one file of almost 3 MB.
const projectZipLimit = 64 * 1024 * 1024;
const projectTextLimit = 32 * 1024 * 1024;
const projectFileLimit = 8 * 1024 * 1024;
const _maxEntries = 10000;

class ProjectZipError implements Exception {
  /// size, format or empty.
  const ProjectZipError(this.reason);
  final String reason;
}

/// One text or code file, exactly as it is in the ZIP.
class ProjectFile {
  const ProjectFile(this.path, this.text, this.hash);
  final String path, text, hash;
}

/// What is in a ZIP or in a saved answer. [version] is its name with the beginning of its fingerprint.
class ProjectFiles {
  const ProjectFiles(this.version, this.digest, this.files, this.skipped, this.bytes);
  final String version, digest;
  final List<ProjectFile> files;
  final int skipped, bytes;
}

bool _safePath(String path) {
  if (path.isEmpty || path.length > 240 || path.startsWith('/') ||
      path.contains('\\') || path.contains(':') ||
      path.codeUnits.any((c) => c < 32 || c == 127)) return false;
  final pieces = path.split('/');
  if (pieces.last.isEmpty) pieces.removeLast();
  return pieces.isNotEmpty && pieces.every((p) => p.isNotEmpty && p != '.' && p != '..');
}

const _sourceExtensions = {
  'txt', 'md', 'json', 'html', 'htm', 'css', 'js', 'mjs', 'cjs', 'ts', 'tsx', 'jsx',
  'py', 'dart', 'java', 'kt', 'kts', 'c', 'h', 'cpp', 'hpp', 'cs', 'go', 'rs',
  'rb', 'php', 'swift', 'sql', 'xml', 'yaml', 'yml', 'toml', 'sh', 'ps1',
  'gradle', 'cmake', 'properties', 'arb', 'vue', 'svelte', 'patch', 'diff',
};

bool _sourcePath(String path) {
  final pieces = path.toLowerCase().split('/');
  if (pieces.any((p) => p == '.git' || p == '.dart_tool' || p == 'node_modules' ||
      p == 'build' || p == '__macosx' || p.startsWith('.env') ||
      p.contains('secret') || p.contains('credential') ||
      p == '.ssh' || p == '.aws' || p == 'local.properties' ||
      p == 'key.properties' || p == 'google-services.json' ||
      p == 'service-account.json' || p == '.npmrc' || p == '.netrc')) return false;
  final leaf = pieces.last;
  return _sourceExtensions.contains(leaf.split('.').last) ||
      const {'makefile', 'dockerfile', 'readme', 'license'}.contains(leaf);
}

bool _secretText(String value) => RegExp(
  r'-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(?:sk_live_|sk_test_|sk-proj-|ghp_|github_pat_|AKIA)[A-Za-z0-9_-]{12,}',
  caseSensitive: false,
).hasMatch(value);

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc >>> 1) ^ ((crc & 1) == 1 ? 0xedb88320 : 0);
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

class _BoundedBytes implements Sink<List<int>> {
  _BoundedBytes(this.expected);
  final int expected;
  final _buffer = BytesBuilder(copy: true);
  @override
  void add(List<int> data) {
    if (_buffer.length + data.length > expected) throw const ProjectZipError('size');
    _buffer.add(data);
  }
  @override
  void close() {}
  Uint8List take() => _buffer.takeBytes();
}

/// A normal single-disk ZIP with stored or deflated members. ZIP64 and
/// encrypted members are intentionally unsupported. Bounds are checked
/// before allocation, and actual inflation is bounded and CRC-checked.
/// With [only], the other files stay packed, which saves memory.
ProjectFiles readProjectZip(String name, Uint8List bytes, {Set<String>? only}) {
  if (bytes.length > projectZipLimit) throw const ProjectZipError('size');
  if (bytes.length < 22 || !_safePath(name) || name.contains('/')) throw const ProjectZipError('format');
  final d = ByteData.sublistView(bytes);
  int u16(int i) => d.getUint16(i, Endian.little);
  int u32(int i) => d.getUint32(i, Endian.little);
  Never bad() => throw const ProjectZipError('format');
  var end = -1;
  for (var i = bytes.length - 22; i >= 0 && i >= bytes.length - 65557; i--) {
    if (u32(i) == 0x06054b50 && i + 22 + u16(i + 20) == bytes.length) {
      end = i;
      break;
    }
  }
  if (end < 0 || u16(end + 4) != 0 || u16(end + 6) != 0) bad();
  final count = u16(end + 10), central = u32(end + 16), centralSize = u32(end + 12);
  if (count != u16(end + 8) || count > _maxEntries || central + centralSize != end) bad();
  final digest = sha256.convert(bytes).toString();
  final seen = <String>{}, files = <ProjectFile>[];
  var at = central, skipped = 0, total = 0;
  for (var n = 0; n < count; n++) {
    if (at + 46 > end || u32(at) != 0x02014b50) bad();
    final flags = u16(at + 8), method = u16(at + 10), crc = u32(at + 16);
    final packed = u32(at + 20), unpacked = u32(at + 24);
    final nameLen = u16(at + 28), extra = u16(at + 30), comment = u16(at + 32);
    final disk = u16(at + 34), attributes = u32(at + 38), local = u32(at + 42);
    final next = at + 46 + nameLen + extra + comment;
    if (nameLen == 0 || next > end || disk != 0) bad();
    final rawName = Uint8List.sublistView(bytes, at + 46, at + 46 + nameLen);
    final path = utf8.decode(rawName);
    at = next;
    if (!_safePath(path) || !seen.add(path.toLowerCase())) bad();
    if (path.endsWith('/') || (only != null && !only.contains(path))) continue;
    // Unix links are not files; never follow them. Skip unsupported types.
    if (((attributes >>> 16) & 0xf000) == 0xa000 || !_sourcePath(path)) {
      skipped++;
      continue;
    }
    if ((flags & 0x2041) != 0 || (method != 0 && method != 8)) bad();
    // One very large file is left out, and the rest still comes in.
    if (unpacked > projectFileLimit) {
      skipped++;
      continue;
    }
    if (total + unpacked > projectTextLimit) throw const ProjectZipError('size');
    if (local + 30 > central || u32(local) != 0x04034b50 ||
        u16(local + 6) != flags || u16(local + 8) != method ||
        u16(local + 26) != nameLen) bad();
    final begin = local + 30 + nameLen + u16(local + 28);
    if (begin > central || packed > central - begin) bad();
    for (var j = 0; j < nameLen; j++) {
      if (bytes[local + 30 + j] != rawName[j]) bad();
    }
    Uint8List plain;
    if (method == 0) {
      if (packed != unpacked) bad();
      plain = Uint8List.sublistView(bytes, begin, begin + packed);
    } else {
      final sink = _BoundedBytes(unpacked);
      final decoder = ZLibDecoder(raw: true).startChunkedConversion(sink);
      for (var pos = begin; pos < begin + packed;) {
        final stop = pos + 1024 < begin + packed ? pos + 1024 : begin + packed;
        decoder.add(Uint8List.sublistView(bytes, pos, stop));
        pos = stop;
      }
      decoder.close();
      plain = sink.take();
    }
    if (plain.length != unpacked || _crc32(plain) != crc) bad();
    total += unpacked;
    String code;
    try {
      code = utf8.decode(plain);
    } on FormatException {
      skipped++;
      continue;
    }
    if (code.contains('\u0000') || _secretText(code)) {
      skipped++;
      continue;
    }
    files.add(ProjectFile(path, code, sha256.convert(plain).toString()));
  }
  if (at != end) bad();
  if (files.isEmpty) throw const ProjectZipError('empty');
  files.sort((a, b) => a.path.compareTo(b.path));
  return ProjectFiles(_version(name, digest), digest, files, skipped, total);
}

String _version(String name, String digest) {
  final base = name.toLowerCase().endsWith('.zip') ? name.substring(0, name.length - 4) : name;
  return '${base.length > 80 ? base.substring(0, 80) : base}@${digest.substring(0, 16)}.zip';
}

/// One file for the project, which the device keeps locked by itself, like a photo. So the chats don't get larger with it.
/// Only what may be shown to an AI is in it: pictures, secrets and everything else that was left out is not kept.
Attachment packProject(ProjectFiles all) {
  final zip = Archive();
  for (final f in all.files) {
    zip.addFile(ArchiveFile.bytes(f.path, utf8.encode(f.text)));
  }
  return Attachment(name: all.version, mime: 'application/zip', bytes: ZipEncoder().encodeBytes(zip), projectSource: true);
}

/// Where a long file is cut, so that each part fits into one message: at the end of a line where there is one, and never inside a sign.
List<(int, int)> partsOf(Uint8List plain, int room) {
  final parts = <(int, int)>[];
  for (var from = 0; from < plain.length;) {
    var to = from + room < plain.length ? from + room : plain.length;
    if (to < plain.length) {
      var line = to;
      while (line > from + room ~/ 2 && plain[line - 1] != 0x0a) {
        line--;
      }
      if (plain[line - 1] == 0x0a) {
        to = line;
      } else {
        while ((plain[to] & 0xc0) == 0x80) {
          to--;
        }
      }
    }
    parts.add((from, to));
    from = to;
  }
  return parts.isEmpty ? [(0, 0)] : parts;
}

/// A file, or a part of a long one, that the user can tick. It holds no words, so a list of thousands stays small.
class ProjectPick {
  const ProjectPick(this.version, this.path, this.from, this.to, this.number, this.of, this.hash);
  final String version, path, hash;
  final int from, to, number, of;
  String get label => '$path${of == 1 ? '' : ' [$number/$of]'}';
  String get name => '$version/$label';
  int get size => to - from;

  /// What it takes up in a message.
  int get cost => name.length + size + 40;
}

/// Everything in one version, each long file in parts that fit into a message with this much [room].
List<ProjectPick> indexProject(String version, Uint8List bytes, int room) {
  // The name of a file takes up room too, and no name is longer than this.
  final most = max(1000, room - 600), out = <ProjectPick>[];
  for (final f in readProjectZip(version, bytes).files) {
    final parts = partsOf(utf8.encode(f.text), most);
    for (final (i, part) in parts.indexed) {
      out.add(ProjectPick(version, f.path, part.$1, part.$2, i + 1, parts.length, f.hash));
    }
  }
  return out;
}

/// The ticked files themselves. Only they are unpacked.
List<Attachment> readPicks(String version, Uint8List bytes, List<ProjectPick> picks) {
  final files = {for (final f in readProjectZip(version, bytes, only: {for (final p in picks) p.path}).files) f.path: (f.hash, utf8.encode(f.text))};
  return [
    for (final p in picks)
      switch (files[p.path]) {
        // Kept as a file of its own, like a photo, so the chats don't get larger with it.
        (final hash, final plain) when hash == p.hash =>
          Attachment(name: p.name, mime: 'text/plain', bytes: Uint8List.fromList(Uint8List.sublistView(plain, p.from, p.to)), projectSource: true),
        _ => throw const ProjectZipError('format'),
      },
  ];
}

/// Puts the ticked files into as few messages as they need. The same file from two versions stays together, so an AI can compare them.
List<List<ProjectPick>> batchesOf(Iterable<ProjectPick> picks, int room) {
  final all = [...picks]..sort((a, b) {
      final path = a.path.compareTo(b.path);
      if (path != 0) return path;
      return a.number != b.number ? a.number - b.number : a.version.compareTo(b.version);
    });
  final out = <List<ProjectPick>>[];
  var left = 0;
  for (final p in all) {
    if (out.isEmpty || p.cost > left) {
      out.add([]);
      left = room;
    }
    out.last.add(p);
    left -= p.cost;
  }
  return out;
}

/// What an AI gets: the words of a project file. The file itself has to be in the memory then.
Attachment asWords(Attachment f) => !f.projectSource || f.text != null
    ? f
    : Attachment(id: f.id, name: f.name, mime: f.mime, bytes: Uint8List(0), text: utf8.decode(f.bytes), projectSource: true);

/// How much of a message the project files take up, with their names.
int projectPromptSize(Iterable<Attachment> files) =>
    files.where((f) => f.projectSource).fold(0, (sum, f) => sum + f.name.length + (f.text?.length ?? f.size) + 40);

/// An AI's answer as a version of its own. It changes no file, and another AI can check it in the next message.
ProjectFiles projectAnswer(String name, String text) {
  if (!_safePath(name) || name.contains('/') || !_sourcePath(name) || _secretText(text) || text.contains('\u0000') || text.trim().isEmpty) {
    throw const ProjectZipError('format');
  }
  final bytes = utf8.encode(text);
  if (bytes.length > projectFileLimit) throw const ProjectZipError('size');
  final digest = sha256.convert(bytes).toString();
  return ProjectFiles(_version(name, digest), digest, [ProjectFile(name, text, digest)], 0, bytes.length);
}
