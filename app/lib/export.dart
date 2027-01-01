import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' as paint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';

import 'models.dart';

class Run {
  const Run(this.text, {this.bold = false, this.italic = false, this.underline = false, this.font, this.size});
  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final String? font;
  final double? size;
}

/// One paragraph, heading or list item, ready for Word or PDF.
class Block {
  const Block(this.runs, {this.heading = 0, this.list = '', this.fill});
  final List<Run> runs;
  final int heading;
  final String list; // '', bullet, ordered

  /// The color behind the words, as 0xRRGGBB. In a downloaded chat, each AI keeps its own.
  final int? fill;
}

/// Android refuses to copy much more than this in one go.
const mostToCopy = 200000;

/// The same words without any styling, for copying.
String blocksToText(List<Block> blocks) => [
      for (final b in blocks) '${b.list.isEmpty ? '' : '- '}${b.runs.map((r) => r.text).join()}',
    ].join('\n').trim();

/// A whole chat in one file: the words with their sources as Word and as plain text, every picture and file, and the finished work.
Uint8List zipChat(String title, List<Block> blocks, List<Message> messages, List<Doc> work, {required String untitled, List<Block> cover = const []}) {
  final zip = _Zip(untitled);
  _addChat(zip, '', title, blocks, messages, work, untitled: untitled, cover: cover);
  return zip.done();
}

void _addChat(_Zip zip, String folder, String title, List<Block> blocks, List<Message> messages, List<Doc> work, {required String untitled, required List<Block> cover}) {
  void add(String inside, String name, List<int> bytes) => zip.add('$folder$inside', name, bytes);
  add('', '$title.docx', toWord([...blocks, ...cover]));
  add('', '$title.txt', utf8.encode(blocksToText([...blocks, ...cover])));
  for (final m in messages) {
    for (final f in m.files) {
      if (f.bytes.isNotEmpty) {
        add(f.made ? 'Pictures made here/' : 'Files/', f.name, f.bytes);
      } else if (f.text case final words?) {
        // After a restart the app has only the words of a file like this, so they are saved as text.
        add('Files/', f.name.toLowerCase().endsWith('.txt') ? f.name : '${f.name}.txt', utf8.encode(words));
      }
    }
  }
  for (final d in work) {
    add('Finished work/', '${d.title.isEmpty ? untitled : d.title}.docx', toWord([...blocksFromDoc(d.content), ...cover]));
  }
}

/// Everything a person made, as files that other programs open: a folder for each chat, the documents as Word, and the files of the projects.
Uint8List zipWork(List<({String title, List<Block> blocks, List<Message> messages, List<Doc> work})> chats, List<Doc> docs, List<Project> projects,
    {required String untitled, List<Block> cover = const []}) {
  final zip = _Zip(untitled);
  for (final c in chats) {
    _addChat(zip, zip.folder(c.title), c.title, c.blocks, c.messages, c.work, untitled: untitled, cover: cover);
  }
  for (final d in docs) {
    zip.add('Documents/', '${d.title.isEmpty ? untitled : d.title}.docx', toWord([...blocksFromDoc(d.content), ...cover]));
  }
  for (final p in projects) {
    if (p.files.isEmpty) continue;
    final folder = zip.folder(p.name);
    for (final f in p.files) {
      if (f.bytes.isNotEmpty) {
        zip.add(folder, f.name, f.bytes);
      } else if (f.text case final words?) {
        zip.add(folder, f.name.toLowerCase().endsWith('.txt') ? f.name : '${f.name}.txt', utf8.encode(words));
      }
    }
  }
  return zip.done();
}

/// A Word file, such as a form, comes down as PDF: on its own and in the file of a month. Null for every other file.
List<Block>? formBlocks(Attachment f) =>
    f.text == null || !f.name.toLowerCase().endsWith('.docx') ? null : [for (final line in f.text!.split('\n')) Block([Run(line)])];
String formName(Attachment f) => f.name.substring(0, f.name.length - 5);

/// A part of the Library in one file, for another disk or another device. The documents are PDFs.
Future<Uint8List> zipLibrary(List<Attachment> files, List<Doc> docs, {required String untitled, List<Block> cover = const []}) async {
  final zip = _Zip(untitled);
  for (final f in files) {
    final folder = f.mime.startsWith('image/') ? 'Pictures/' : 'Files/';
    if (formBlocks(f) case final form?) {
      zip.add(folder, '${formName(f)}.pdf', await toPdf([...form, ...cover]));
    } else if (f.bytes.isNotEmpty) {
      zip.add(folder, f.name, f.bytes);
    } else if (f.text case final words?) {
      zip.add(folder, f.name.toLowerCase().endsWith('.txt') ? f.name : '${f.name}.txt', utf8.encode(words));
    }
  }
  for (final d in docs) {
    zip.add('Documents/', '${d.title.trim().isEmpty ? untitled : d.title}.pdf', await toPdf([...blocksFromDoc(d.content), ...cover]));
  }
  return zip.done();
}

/// Only the pictures and diagrams of a chat, with nothing else around them. Empty when there are none.
Uint8List zipPictures(List<Message> messages, {required String untitled}) {
  final found = [for (final m in messages) for (final f in m.files) if (f.mime.startsWith('image/') && f.bytes.isNotEmpty) f];
  if (found.isEmpty) return Uint8List(0);
  final zip = _Zip(untitled);
  for (final f in found) {
    zip.add('', f.name, f.bytes);
  }
  return zip.done();
}

/// A ZIP file in which no two names are the same.
class _Zip {
  _Zip(this.untitled);
  final String untitled;
  final _zip = Archive();
  final _taken = <String>{'documents/'};
  String _clean(String name) {
    final clean = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ').trim();
    return clean.isEmpty ? untitled : clean;
  }

  /// A folder of its own, also when two chats have the same name. Windows takes no folder that ends with a full stop.
  String folder(String name) {
    final clean = _clean(_clean(name).replaceAll(RegExp(r'[. ]+$'), ''));
    var path = '$clean/';
    for (var n = 2; !_taken.add(path.toLowerCase()); n++) {
      path = '$clean ($n)/';
    }
    return path;
  }

  void add(String folder, String name, List<int> bytes) {
    final clean = _clean(name);
    final dot = clean.lastIndexOf('.');
    final (start, end) = dot <= 0 ? (clean, '') : (clean.substring(0, dot), clean.substring(dot));
    var path = '$folder$clean';
    for (var n = 2; !_taken.add(path.toLowerCase()); n++) {
      path = '$folder$start ($n)$end';
    }
    _zip.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  Uint8List done() => ZipEncoder().encodeBytes(_zip);
}

/// How big a file is, for people: 35 KB, 4.2 MB. Never less than it really is.
String sizeWords(int bytes) =>
    bytes < 1000000 ? '${(bytes / 1000).ceil()} KB' : '${((bytes / 100000).ceil() / 10).toStringAsFixed(1)} MB';

/// [font] is used for words without a font of their own.
List<Block> blocksFromDoc(List<dynamic> content, {String font = ''}) {
  final blocks = <Block>[];
  var runs = <Run>[];
  for (final op in content) {
    final insert = (op as Map)['insert'];
    if (insert is! String) continue;
    final style = (op['attributes'] as Map?) ?? const {};
    final lines = insert.split('\n');
    for (final (i, line) in lines.indexed) {
      if (line.isNotEmpty) {
        runs.add(Run(line,
            bold: style['bold'] == true,
            italic: style['italic'] == true,
            underline: style['underline'] == true,
            font: style['font'] as String? ?? (font.isEmpty ? null : font),
            size: double.tryParse('${style['size'] ?? ''}')));
      }
      if (i < lines.length - 1) {
        final list = style['list'];
        blocks.add(Block(runs, heading: (style['header'] as int?) ?? 0, list: list == 'ordered' || list == 'bullet' ? list as String : ''));
        runs = [];
      }
    }
  }
  if (runs.isNotEmpty) blocks.add(Block(runs));
  return blocks;
}

List<Block> blocksFromMessages(String title, List<Message> messages, String you, String Function(Message) nameOf, {int? Function(Message)? fillOf}) => [
      Block([Run(title)], heading: 1),
      for (final m in messages)
        if (m.text.isNotEmpty && m.who != 'notice') ...[
          Block([Run(m.who == 'user' ? you : nameOf(m), bold: true)], fill: fillOf?.call(m)),
          for (final line in m.text.split('\n')) Block([Run(line)], fill: fillOf?.call(m)),
          for (final s in m.sources) Block([Run('${s.title}: ${s.url}')], list: 'bullet', fill: fillOf?.call(m)),
        ],
    ];

String _hex(int color) => color.toRadixString(16).padLeft(6, '0').toUpperCase();

/// White words where black can't be read, the same rule as in the app.
bool _lightWords(Block b) => b.fill != null && ui.Color(0xFF000000 | b.fill!).computeLuminance() < .175;

Uint8List toWord(List<Block> blocks) {
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8" standalone="yes"');
  const w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  // Characters that XML does not allow would make Word refuse the file.
  String clean(String s) => s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
  var number = 0;
  b.element('document', namespace: w, namespaces: {w: 'w'}, nest: () {
    b.element('body', namespace: w, nest: () {
      for (final block in blocks) {
        number = block.list == 'ordered' ? number + 1 : 0;
        b.element('p', namespace: w, nest: () {
          b.element('pPr', namespace: w, nest: () {
            // Word wants the color before the indent.
            if (block.fill case final fill?) {
              b.element('shd', namespace: w, nest: () {
                b.attribute('val', 'clear', namespace: w);
                b.attribute('color', 'auto', namespace: w);
                b.attribute('fill', _hex(fill), namespace: w);
              });
            }
            if (block.list.isNotEmpty) {
              b.element('ind', namespace: w, nest: () {
                b.attribute('left', '720', namespace: w);
                b.attribute('hanging', '360', namespace: w);
              });
            }
            if (block.heading > 0) {
              b.element('outlineLvl', namespace: w, nest: () => b.attribute('val', '${block.heading - 1}', namespace: w));
            }
          });
          void run(Run r) => b.element('r', namespace: w, nest: () {
                b.element('rPr', namespace: w, nest: () {
                  if (r.font != null) {
                    b.element('rFonts', namespace: w, nest: () {
                      b.attribute('ascii', r.font!, namespace: w);
                      b.attribute('hAnsi', r.font!, namespace: w);
                    });
                  }
                  if (r.bold || block.heading > 0) b.element('b', namespace: w);
                  if (r.italic) b.element('i', namespace: w);
                  if (_lightWords(block)) b.element('color', namespace: w, nest: () => b.attribute('val', 'FFFFFF', namespace: w));
                  final size = r.size ?? switch (block.heading) { 1 => 20.0, 2 => 16.0, 3 => 13.0, _ => null };
                  if (size != null) b.element('sz', namespace: w, nest: () => b.attribute('val', '${(size * 2).round()}', namespace: w));
                  if (r.underline) b.element('u', namespace: w, nest: () => b.attribute('val', 'single', namespace: w));
                });
                b.element('t', namespace: w, nest: () {
                  b.attribute('xml:space', 'preserve');
                  b.text(clean(r.text));
                });
              });
          if (block.list.isNotEmpty) run(Run(block.list == 'bullet' ? '•  ' : '$number.  '));
          block.runs.forEach(run);
        });
      }
    });
  });
  final zip = Archive();
  void add(String name, String text) => zip.addFile(ArchiveFile.bytes(name, utf8.encode(text)));
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  add('[Content_Types].xml',
      '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>');
  add('_rels/.rels',
      '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>');
  add('word/document.xml', b.buildDocument().toXmlString());
  return ZipEncoder().encodeBytes(zip);
}

/// The fonts that come with the Android, Apple and Linux apps. The last one also has Arabic letters.
Future<pw.ThemeData> _phoneFonts() async {
  Future<pw.Font> font(String name) async => pw.Font.ttf(await rootBundle.load('platform/android/fonts/$name.ttf'));
  return pw.ThemeData.withFont(
    base: await font('arial'),
    bold: await font('arial-bold'),
    italic: await font('arial-italic'),
    boldItalic: await font('arial-bolditalic'),
    fontFallback: [await font('verdana')],
  );
}

/// The computer's own fonts, so letters beyond English come out right.
Future<pw.ThemeData?> _computerFonts() async {
  if (!Platform.isWindows) {
    try {
      return await _phoneFonts();
    } catch (_) {
      // The fonts are added when an app is made, so the tests run without them. In a real app they must be there.
      if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
      rethrow;
    }
  }
  Future<pw.Font?> font(String name) async {
    final file = File('${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\Fonts\\$name');
    return await file.exists() ? pw.Font.ttf((await file.readAsBytes()).buffer.asByteData()) : null;
  }

  final base = await font('arial.ttf');
  if (base == null) return null;
  return pw.ThemeData.withFont(
    base: base,
    bold: await font('arialbd.ttf') ?? base,
    italic: await font('ariali.ttf') ?? base,
    boldItalic: await font('arialbi.ttf') ?? base,
  );
}

/// Letters the PDF fonts don't have: Indian, Thai, Chinese, Japanese, Korean and their neighbors.
final _drawnLetters = RegExp('[\u0900-\u0FFF\u1000-\u109F\u1100-\u11FF\u1780-\u17FF\u2E80-\uD7FF\uF900-\uFAFF\uFE30-\uFE4F\uFF00-\uFFEF]');

/// Pages drawn with the device's own fonts, which know every language the app comes in.
/// The words can be read and printed, but not selected.
Future<Uint8List> _drawnPdf(List<Block> blocks) async {
  const wide = 612.0, high = 792.0, edge = 60.0, sharp = 2.5;
  final rtl = RegExp('[\u0590-\u08FF]');
  final pages = <List<(paint.TextPainter, double, double, double)>>[[]];
  final painters = <paint.TextPainter>[];
  var y = edge;
  var number = 0;
  for (final block in blocks) {
    number = block.list == 'ordered' ? number + 1 : 0;
    final size = switch (block.heading) { 1 => 20.0, 2 => 16.0, 3 => 13.0, _ => 11.0 };
    final text = paint.TextPainter(
      textDirection: block.runs.any((r) => rtl.hasMatch(r.text)) ? ui.TextDirection.rtl : ui.TextDirection.ltr,
      text: paint.TextSpan(style: paint.TextStyle(color: _lightWords(block) ? const ui.Color(0xFFFFFFFF) : const ui.Color(0xFF000000), background: block.fill == null ? null : (ui.Paint()..color = ui.Color(0xFF000000 | block.fill!)), fontSize: size, height: 1.4), children: [
        if (block.list.isNotEmpty) paint.TextSpan(text: block.list == 'bullet' ? '•  ' : '$number.  '),
        for (final r in block.runs)
          paint.TextSpan(
            text: r.text,
            style: paint.TextStyle(
              fontFamily: r.font,
              fontSize: r.size,
              fontWeight: r.bold || block.heading > 0 ? ui.FontWeight.bold : null,
              fontStyle: r.italic ? ui.FontStyle.italic : null,
              decoration: r.underline ? ui.TextDecoration.underline : null,
            ),
          ),
        const paint.TextSpan(text: ' '),
      ]),
    )..layout(maxWidth: wide - 2 * edge);
    painters.add(text);
    // A long paragraph goes on over the next page, always between two lines.
    var from = 0.0;
    for (final line in text.computeLineMetrics()) {
      final top = line.baseline - line.ascent, bottom = min(text.height, top + line.height);
      if (y + bottom - from > high - edge && (bottom - from > line.height || y > edge)) {
        if (top > from) pages.last.add((text, from, top, y));
        pages.add([]);
        from = top;
        y = edge;
      }
    }
    pages.last.add((text, from, text.height, y));
    y += text.height - from + 6;
  }
  final doc = pw.Document();
  for (final page in pages) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(sharp)
      ..drawRect(const ui.Rect.fromLTWH(0, 0, wide, high), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    for (final (text, from, to, at) in page) {
      canvas
        ..save()
        ..clipRect(ui.Rect.fromLTWH(0, at, wide, to - from));
      text.paint(canvas, ui.Offset(edge, at - from));
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage((wide * sharp).round(), (high * sharp).round());
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.letter, margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pw.MemoryImage(bytes), width: wide, height: high)));
  }
  for (final p in painters) {
    p.dispose();
  }
  return doc.save();
}

pw.Widget _onColor(Block block, pw.Widget words) => block.fill == null
    ? words
    : pw.Container(width: double.infinity, color: PdfColor.fromInt(0xFF000000 | block.fill!), padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3), child: words);

Future<Uint8List> toPdf(List<Block> blocks) async {
  if (blocks.any((b) => b.runs.any((r) => _drawnLetters.hasMatch(r.text)))) return _drawnPdf(blocks);
  final doc = pw.Document(theme: await _computerFonts());
  final rtl = RegExp('[\u0590-\u08FF]');
  var number = 0;
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.all(60),
    maxPages: 2000,
    build: (_) => [
      for (final block in blocks)
        () {
          number = block.list == 'ordered' ? number + 1 : 0;
          final size = switch (block.heading) { 1 => 20.0, 2 => 16.0, 3 => 13.0, _ => 11.0 };
          return pw.Padding(
            padding: pw.EdgeInsets.only(bottom: 6, top: block.heading > 0 ? 8 : 0, left: block.list.isEmpty ? 0 : 18),
            child: _onColor(block, pw.RichText(
              textDirection: block.runs.any((r) => rtl.hasMatch(r.text)) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
              text: pw.TextSpan(children: [
                if (block.list.isNotEmpty) pw.TextSpan(text: block.list == 'bullet' ? '•  ' : '$number.  ', style: pw.TextStyle(fontSize: size)),
                for (final r in block.runs)
                  pw.TextSpan(
                    text: r.text,
                    style: pw.TextStyle(
                      fontSize: r.size ?? size,
                      fontWeight: r.bold || block.heading > 0 ? pw.FontWeight.bold : null,
                      fontStyle: r.italic ? pw.FontStyle.italic : null,
                      decoration: r.underline ? pw.TextDecoration.underline : null,
                      color: _lightWords(block) ? PdfColors.white : null,
                    ),
                  ),
                const pw.TextSpan(text: ' '),
              ]),
            )),
          );
        }(),
    ],
  ));
  return doc.save();
}
