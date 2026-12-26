import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  const Block(this.runs, {this.heading = 0, this.list = ''});
  final List<Run> runs;
  final int heading;
  final String list; // '', bullet, ordered
}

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

List<Block> blocksFromMessages(String title, List<Message> messages, String you, String Function(Message) nameOf) => [
      Block([Run(title)], heading: 1),
      for (final m in messages)
        if (m.text.isNotEmpty && m.who != 'notice') ...[
          Block([Run(m.who == 'user' ? you : nameOf(m), bold: true)]),
          for (final line in m.text.split('\n')) Block([Run(line)]),
          for (final s in m.sources) Block([Run('${s.title}: ${s.url}')], list: 'bullet'),
        ],
    ];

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
  if (Platform.isLinux) {
    try {
      return await _phoneFonts();
    } catch (_) {
      return null; // Only in tests, which run without these fonts.
    }
  }
  if (!Platform.isWindows) return _phoneFonts();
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

Future<Uint8List> toPdf(List<Block> blocks) async {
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
            child: pw.RichText(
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
                    ),
                  ),
                const pw.TextSpan(text: ' '),
              ]),
            ),
          );
        }(),
    ],
  ));
  return doc.save();
}
