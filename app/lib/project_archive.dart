import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import 'models.dart';

/// Local ZIP import. No files are extracted onto the filesystem, no code is
/// executed, and nothing is sent to a provider by importing a ZIP.
const projectZipLimit = 32 * 1024 * 1024;
const projectTextLimit = 8 * 1024 * 1024;
const projectFileLimit = 1024 * 1024;
const projectPromptLimit = 8000;
const _partLimit = 6000;
const _maxEntries = 2048;
const _maxParts = 2048;

class ProjectZipError implements Exception {
  const ProjectZipError(this.reason);
  final String reason;
}

class ProjectSnapshot {
  const ProjectSnapshot(this.name, this.digest, this.files, this.included, this.skipped, this.bytes);
  final String name, digest;
  final List<Attachment> files;
  final int included, skipped, bytes;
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
ProjectSnapshot readProjectZip(String name, Uint8List bytes) {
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
  final prefix = '$name@${digest.substring(0, 16)}';
  final seen = <String>{}, files = <Attachment>[], manifest = <String>[];
  var at = central, accepted = 0, skipped = 0, total = 0;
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
    if (path.endsWith('/')) continue;
    // Unix links are not files; never follow them. Skip unsupported types.
    if (((attributes >>> 16) & 0xf000) == 0xa000 || !_sourcePath(path)) {
      skipped++;
      continue;
    }
    if ((flags & 0x2041) != 0 || (method != 0 && method != 8) ||
        unpacked > projectFileLimit || total + unpacked > projectTextLimit) {
      throw const ProjectZipError('size_or_unsupported');
    }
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
    final hash = sha256.convert(plain).toString();
    manifest.add('$hash  $path');
    accepted++;
    // Keep the original code exactly, including newline and surrogate pairs.
    final parts = <String>[];
    for (var pos = 0; pos < code.length;) {
      var stop = pos + _partLimit < code.length ? pos + _partLimit : code.length;
      if (stop < code.length && code.codeUnitAt(stop - 1) >= 0xd800 &&
          code.codeUnitAt(stop - 1) <= 0xdbff) stop--;
      parts.add(code.substring(pos, stop));
      pos = stop;
    }
    if (parts.isEmpty) parts.add('');
    if (files.length + parts.length + 1 > _maxParts) throw const ProjectZipError('size');
    for (var i = 0; i < parts.length; i++) {
      files.add(Attachment(
        name: '$prefix/$path${parts.length == 1 ? '' : ' [${i + 1}/${parts.length}]'}',
        mime: 'text/plain', bytes: Uint8List(0), text: parts[i], projectSource: true,
      ));
    }
  }
  if (at != end) bad();
  if (accepted == 0) throw const ProjectZipError('empty');
  final index = 'ZIP SHA-256: $digest\nSource files: $accepted\nSkipped non-source or sensitive files: $skipped\n${manifest.join('\n')}';
  // The index is also split to keep each selectable item within the budget.
  final lines = const LineSplitter().convert(index);
  var current = StringBuffer();
  final indexes = <Attachment>[];
  void flush() {
    if (current.isEmpty) return;
    if (files.length + indexes.length >= _maxParts) throw const ProjectZipError('size');
    indexes.add(Attachment(
      name: '$prefix/SHA-256 [${indexes.length + 1}]',
      mime: 'text/plain', bytes: Uint8List(0), text: current.toString(), projectSource: true,
    ));
    current = StringBuffer();
  }
  for (final line in lines) {
    if (current.length + line.length + 1 > _partLimit) flush();
    current.writeln(line);
  }
  flush();
  return ProjectSnapshot(name, digest, [...indexes, ...files], accepted, skipped, total);
}

/// A conservative limit on selected project text (including filenames).
int projectPromptSize(Iterable<Attachment> files) =>
    files.where((f) => f.projectSource).fold(0, (sum, f) => sum + f.name.length + (f.text?.length ?? 0) + 40);

/// Saves an already visible AI answer as immutable text, not an executable
/// edit. The user can select this version in another AI's next message.
ProjectSnapshot projectAnswerSnapshot(String name, String text) {
  if (!_safePath(name) || name.contains('/') || !_sourcePath(name) ||
      _secretText(text) || text.contains('\u0000') || text.trim().isEmpty) {
    throw const ProjectZipError('format');
  }
  final bytes = utf8.encode(text);
  if (bytes.length > projectFileLimit) throw const ProjectZipError('size');
  final digest = sha256.convert(bytes).toString();
  final prefix = '$name@${digest.substring(0, 16)}';
  final pieces = <String>[];
  for (var pos = 0; pos < text.length;) {
    var end = pos + _partLimit < text.length ? pos + _partLimit : text.length;
    if (end < text.length && text.codeUnitAt(end - 1) >= 0xd800 &&
        text.codeUnitAt(end - 1) <= 0xdbff) end--;
    pieces.add(text.substring(pos, end));
    pos = end;
  }
  return ProjectSnapshot(name, digest, [
    Attachment(name: '$prefix/SHA-256 [1]', mime: 'text/plain', bytes: Uint8List(0),
        text: '$digest  $name', projectSource: true),
    for (var i = 0; i < pieces.length; i++)
      Attachment(name: '$prefix/$name${pieces.length == 1 ? '' : ' [${i + 1}/${pieces.length}]'}',
          mime: 'text/plain', bytes: Uint8List(0), text: pieces[i], projectSource: true),
  ], 1, 0, bytes.length);
}
