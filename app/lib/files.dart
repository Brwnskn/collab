import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'models.dart';

const fileLimit = 10 * 1024 * 1024;
const _textTypes = {
  'txt', 'md', 'csv', 'tsv', 'json', 'html', 'htm', 'css', 'js', 'ts', 'tsx', 'jsx', 'py', 'dart', 'java', 'kt', 'c', 'h',
  'cpp', 'cs', 'go', 'rs', 'rb', 'php', 'swift', 'sql', 'xml', 'yaml', 'yml', 'toml', 'sh', 'ps1', 'log', 'r',
};
const _pictures = {'png': 'image/png', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'webp': 'image/webp', 'gif': 'image/gif'};
const _videos = {'mp4': 'video/mp4', 'm4v': 'video/mp4', 'mov': 'video/quicktime', 'webm': 'video/webm', '3gp': 'video/3gpp'};

/// An AI company takes only this much in one message.
const videoLimit = 14 * 1024 * 1024;
bool isVideo(String name) => _videos.containsKey(name.split('.').last.toLowerCase());
final fileTypes = [..._textTypes, ..._pictures.keys, ..._videos.keys, 'pdf', 'docx', 'xlsx'];

/// names: too_big, video_too_big, unknown_type, damaged
class FileProblem implements Exception {
  const FileProblem(this.name);
  final String name;
}

Attachment readFile(String name, Uint8List bytes) {
  final type = name.split('.').last.toLowerCase();
  if (_videos[type] case final mime?) {
    if (bytes.length > videoLimit) throw const FileProblem('video_too_big');
    return Attachment(name: name, mime: mime, bytes: bytes);
  }
  if (bytes.length > fileLimit) throw const FileProblem('too_big');
  try {
    if (_textTypes.contains(type)) {
      return Attachment(name: name, mime: 'text/plain', bytes: bytes, text: utf8.decode(bytes, allowMalformed: true));
    }
    if (_pictures[type] case final mime?) return Attachment(name: name, mime: mime, bytes: bytes);
    if (type == 'pdf') return Attachment(name: name, mime: 'application/pdf', bytes: bytes);
    if (type == 'docx') return Attachment(name: name, mime: 'text/plain', bytes: bytes, text: _word(bytes));
    if (type == 'xlsx') return Attachment(name: name, mime: 'text/plain', bytes: bytes, text: _sheet(bytes));
  } on FileProblem {
    rethrow;
  } catch (_) {
    throw const FileProblem('damaged');
  }
  throw const FileProblem('unknown_type');
}

XmlDocument? _part(Archive zip, String name) {
  final file = zip.findFile(name);
  if (file == null) return null;
  // A tiny file can unpack to a huge one, so check first.
  if (file.size > 50 * 1024 * 1024) throw const FileProblem('too_big');
  return XmlDocument.parse(utf8.decode(file.readBytes()!));
}

String _word(Uint8List bytes) {
  final doc = _part(ZipDecoder().decodeBytes(bytes), 'word/document.xml');
  if (doc == null) throw const FileProblem('damaged');
  return [
    for (final p in doc.descendantElements.where((e) => e.name.local == 'p'))
      [
        for (final e in p.descendantElements)
          if (e.name.local == 't') e.innerText else if (e.name.local == 'tab') '\t' else if (e.name.local == 'br') '\n',
      ].join(),
  ].join('\n');
}

String _sheet(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  Iterable<XmlElement> named(XmlNode n, String name) => n.descendantElements.where((e) => e.name.local == name);
  final shared = [
    for (final s in _part(zip, 'xl/sharedStrings.xml')?.rootElement.childElements ?? const <XmlElement>[])
      named(s, 't').map((t) => t.innerText).join(),
  ];
  final out = StringBuffer();
  for (var n = 1; n <= 50; n++) {
    final sheet = _part(zip, 'xl/worksheets/sheet$n.xml');
    if (sheet == null) break;
    out.writeln('Sheet $n');
    for (final row in named(sheet, 'row')) {
      out.writeln([
        for (final c in named(row, 'c'))
          '${c.getAttribute('r')}: ${switch (c.getAttribute('t')) {
            's' => shared[int.parse(named(c, 'v').first.innerText)],
            'inlineStr' => named(c, 't').map((t) => t.innerText).join(),
            _ => named(c, 'v').firstOrNull?.innerText ?? '',
          }}',
      ].join(' | '));
    }
  }
  if (out.isEmpty) throw const FileProblem('damaged');
  return out.toString();
}
