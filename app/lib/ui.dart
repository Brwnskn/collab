import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:path_provider/path_provider.dart' show getDownloadsDirectory;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'ai.dart';
import 'device.dart';
import 'export.dart';
import 'l10n/app_localizations.dart';
import 'models.dart' show Attachment;
import 'terms_words.dart';
import 'languages.dart';


typedef T = AppLocalizations;

/// A window over the app with a title, a close button and scrolling content.
Future<R?> showPanel<R>(BuildContext context, String title, WidgetBuilder content, {double width = 640}) => showDialog<R>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 12, 8),
              child: Row(children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  ),
                ),
                IconButton(tooltip: T.of(context).close, icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                child: Builder(builder: content),
              ),
            ),
          ]),
        ),
      ),
    );

class Gap extends StatelessWidget {
  const Gap(this.children, {super.key, this.space = 12});
  final List<Widget> children;
  final double space;
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: space), c]],
      );
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.icon, this.color, this.action});
  final String text;
  final IconData? icon;
  final Color? color;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color ?? Theme.of(context).scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 10)],
            Expanded(child: SelectableText(text)),
          ]),
          if (action != null) action!,
        ]),
      );
}

Color warmColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF3B3018) : const Color(0xFFFFF4D9);

/// The blue of a link, in both looks.
Color linkBlue(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? const Color(0xff8ab4f8) : const Color(0xff1a56db);

Widget heading(BuildContext context, String text) => Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
    );
TextStyle? soft(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .85));

void tell(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

Future<String?> askText(BuildContext context, String title,
    {String start = '', bool secret = false, String? note, String? button}) {
  final field = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (note != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(note)),
        TextField(
          key: const Key('askText'),
          controller: field,
          autofocus: true,
          obscureText: secret,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(T.of(context).cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, field.text), child: Text(button ?? T.of(context).save)),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String question, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        content: Text(question),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(T.of(context).cancel)),
          FilledButton(key: const Key('yes'), onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// Asks Cloudflare's free family service about a site's name. It answers 0.0.0.0 for adult sites. No answer means that nobody knows, and the link opens.
/// (Carl, Dec 31, 2026: no way to porn sites from the app. What people make themselves is theirs.)
Future<bool> adultSite(String host, {http.Client Function() client = http.Client.new}) async {
  final asking = client();
  try {
    final answer = await asking.get(Uri.https('family.cloudflare-dns.com', '/dns-query', {'name': host, 'type': 'A'}),
        headers: const {'accept': 'application/dns-json'}).timeout(const Duration(seconds: 4));
    if (answer.statusCode != 200) return false;
    final found = (jsonDecode(answer.body) as Map)['Answer'];
    return found is List && found.any((a) => a is Map && a['data'] == '0.0.0.0');
  } catch (_) {
    return false;
  } finally {
    asking.close();
  }
}

/// Opens a link that an AI gave. Links of our own use [openLink].
Future<void> openSite(BuildContext context, String url) async {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host.isEmpty) return;
  if (await adultSite(host)) {
    if (context.mounted) tell(context, T.of(context).siteBlocked);
    return;
  }
  await openLink(url);
}

/// Only opens web addresses, never files or other programs.
Future<void> openLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Opens a new email in the user's own email app or website. False if nothing on the device could open it.
Future<bool> openMail(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'mailto')) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Returns true once the file is saved.
/// The folder a download belongs in, by its kind. The names are the same in every language, so it is easy to give help.
String folderFor(String name, {bool made = false}) => switch (name.split('.').last.toLowerCase()) {
      'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' => made ? 'Pictures/Created' : 'Pictures/Added',
      'wav' || 'mp3' || 'm4a' || 'aac' || 'ogg' || 'flac' => 'Audio',
      'mp4' || 'm4v' || 'mov' || 'webm' || '3gp' => 'Video',
      'collabrater' => 'Backups',
      _ => 'Documents',
    };

/// Where the last download went, or empty when the user picked the place.
String savedPlace = '';
String savedWords(T t) => savedPlace.isEmpty ? t.saved : t.savedIn(savedPlace);

/// A name nothing in the folder has yet, so a download never replaces another.
File freeName(Directory folder, String name) {
  final dot = name.lastIndexOf('.');
  final (start, end) = dot <= 0 ? (name, '') : (name.substring(0, dot), name.substring(dot));
  var file = File('${folder.path}/$name');
  for (var n = 2; file.existsSync(); n++) {
    file = File('${folder.path}/$start ($n)$end');
  }
  return file;
}

/// Only for tests: takes the file instead of the device, so a test can look inside it.
@visibleForTesting
Future<bool> Function(String name, Uint8List bytes)? saveForTests;

/// Saves into the CollabRater folder in the device's own Downloads. Nothing goes to B².
/// With [ask], or where the device doesn't allow that folder, the user picks the place.
Future<bool> saveFile(String name, Uint8List bytes, {bool made = false, bool ask = false}) async {
  final safe = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ').trim();
  final folder = folderFor(safe, made: made);
  savedPlace = '';
  if (saveForTests case final save?) return save(safe, bytes);
  if (!ask && safe.isNotEmpty) {
    try {
      if (Platform.isAndroid) {
        if (await saveInFolder(safe, folder, bytes: bytes)) {
          savedPlace = 'Downloads/CollabRater/$folder';
          return true;
        }
      } else if (!onPhone) {
        if (await getDownloadsDirectory() case final downloads?) {
          final place = await Directory('${downloads.path}/CollabRater/$folder').create(recursive: true);
          await freeName(place, safe).writeAsBytes(bytes, flush: true);
          savedPlace = 'Downloads/CollabRater/$folder';
          return true;
        }
      }
    } catch (_) {
      // The folder can't be used here, so the user picks a place below.
    }
  }
  if (onPhone) return saveOnPhone(safe.isEmpty ? 'CollabRater' : safe, bytes);
  final place = await getSaveLocation(suggestedName: safe.isEmpty ? 'CollabRater' : safe);
  if (place == null) return false;
  await XFile.fromData(bytes).saveTo(place.path);
  return true;
}

/// Puts the app's own backup in place of the last one. False where the device has no such folder for apps.
/// If there is no room, this fails and the last one stays.
Future<bool> replaceBackup(String name, String text) async {
  final bytes = utf8.encode(text);
  if (Platform.isAndroid) return saveInFolder(name, folderFor(name), bytes: bytes, replace: true);
  if (onPhone) return false;
  final downloads = await getDownloadsDirectory();
  if (downloads == null) return false;
  final place = await Directory('${downloads.path}/CollabRater/${folderFor(name)}').create(recursive: true);
  final fresh = File('${place.path}/$name.new');
  try {
    await fresh.writeAsBytes(bytes, flush: true);
    await fresh.rename('${place.path}/$name');
  } catch (_) {
    if (await fresh.exists()) await fresh.delete();
    rethrow;
  }
  return true;
}

/// Carl, Dec 27, 2026: every download keeps his cover. The words are the app's own terms, about AI answers and about what a user creates.
List<Block> legalCover(BuildContext context) {
  final terms = (termsWords[languageOf(context)] ?? termsWords['en']!).$1;
  return [
    const Block([Run('')]),
    const Block([Run('CollabRater Team™', bold: true, size: 8)]),
    // Who is responsible, and that B² is not. Their places change when a section is added to the terms before them.
    for (final part in const [9, 10]) Block([Run('${terms[part].$1}: ', bold: true, size: 8), Run(terms[part].$2.replaceAll('\n', ' '), size: 8)]),
  ];
}

Future<void> exportBlocks(BuildContext context, String title, List<Block> words, {required bool pdf}) async {
  final t = T.of(context);
  final blocks = [...words, ...legalCover(context)];
  try {
    final done = await saveFile('$title.${pdf ? 'pdf' : 'docx'}', pdf ? await toPdf(blocks) : toWord(blocks));
    if (done && context.mounted) tell(context, savedWords(t));
  } catch (_) {
    if (context.mounted) tell(context, t.saveFailed);
  }
}

/// What an AI is good for, with one example where there is one.
String strengths(T t, AiInfo a) {
  final example = switch (a.id) {
    'chatgpt' => t.exChatgpt,
    'claude' => t.exClaude,
    'gemini' || 'gemini-flash' => t.exGemini,
    'perplexity' => t.exPerplexity,
    'gpt-oss' => t.exGptOss,
    'mistral-small' => t.exMistral,
    'sea-lion' => t.exSea,
    _ => null,
  };
  return '${t.goodFor(a.good.map((g) => goodWord(t, g)).join(', '))}${example == null ? '' : '\n${t.example(example)}'}';
}

String goodWord(T t, Good g) => switch (g) {
      Good.general => t.goodGeneral,
      Good.writing => t.goodWriting,
      Good.coding => t.goodCoding,
      Good.math => t.goodMath,
      Good.research => t.goodResearch,
      Good.languages => t.goodLanguages,
      Good.law => t.goodLaw,
      Good.medicine => t.goodMedicine,
    };

/// Names the files that could not be read, or says nothing when all of them could.
String lostWords(T t, Iterable<Attachment> files) {
  final names = {for (final f in files) if (f.lost) f.name};
  return names.isEmpty ? '' : t.filesLost(names.join(', '));
}

String problemWords(T t, String name, String ai) => switch (name) {
      'bad_key' => t.problemKey(ai),
      'bad_address' => t.problemAddress,
      'needs_key' => t.keyBotsNone(ai),
      'limit' => t.problemLimit(ai),
      'declined' => t.problemDeclined(ai),
      'picture_verify' => t.pictureVerify(ai),
      'removed' => t.problemRemoved,
      'unchecked' => t.problemUnchecked,
      'cannot_read' => t.problemFile(ai),
      'no_credit' => t.problemCredit(ai),
      'gone' => t.problemGone(ai),
      'unclear' => t.problemUnclear(ai),
      'offline' => t.problemOffline(ai),
      'hours' => '${t.noTime} ${t.freeUsedUp}',
      'messages' => '${t.noMessages} ${t.freeUsedUp}',
      'not_open' => t.problemNotOpen(ai),
      _ => t.problemOther(ai),
    };

/// Shows words, with code in its own block.
class RichWords extends StatelessWidget {
  const RichWords(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final parts = text.split('```');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, part) in parts.indexed)
        if (part.trim().isNotEmpty) i.isOdd ? _Code(part) : SelectableText(part.trim(), style: TextStyle(height: 1.5, color: color)),
    ]);
  }
}

class _Code extends StatelessWidget {
  _Code(String raw) : code = raw.replaceFirst(RegExp(r'^[\w+#-]*\n'), '').trimRight();
  final String code;
  static final _pattern = RegExp(
    r'''(?<note>//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/)|(?<text>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|(?<word>\b(?:abstract|and|as|async|await|bool|break|case|catch|class|const|continue|def|default|del|do|double|elif|else|enum|except|export|extends|false|final|finally|float|fn|for|from|func|function|if|implements|import|in|int|interface|is|lambda|let|new|nil|not|null|None|or|pass|private|public|raise|return|self|static|string|struct|super|switch|this|throw|true|True|False|try|type|var|void|while|with|yield)\b)|(?<number>\b\d+(?:\.\d+)?\b)''',
  );

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    TextStyle color(int light, int night) => TextStyle(color: Color(dark ? night : light));
    final spans = <TextSpan>[];
    var at = 0;
    for (final m in _pattern.allMatches(code)) {
      if (m.start > at) spans.add(TextSpan(text: code.substring(at, m.start)));
      spans.add(TextSpan(
        text: m[0],
        style: m.namedGroup('note') != null
            ? color(0xFF5B6B73, 0xFF9FB0B8)
            : m.namedGroup('text') != null
                ? color(0xFF3D3D3D, 0xFFD6D6D6)
                : m.namedGroup('word') != null
                    ? color(0xFF3F64C4, 0xFF9DB6FF)
                    : color(0xFFA54640, 0xFFFFA59E),
      ));
      at = m.end;
    }
    spans.add(TextSpan(text: code.substring(at)));
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: AlignmentDirectional.centerEnd, child: CopyButton(code)),
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: SelectableText.rich(TextSpan(children: spans, style: const TextStyle(fontFamily: 'Consolas', fontFamilyFallback: ['Courier New', 'monospace'], fontSize: 14, height: 1.45))),
          ),
        ),
      ]),
    );
  }
}

class CopyButton extends StatelessWidget {
  const CopyButton(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () async {
          final t = T.of(context);
          final messenger = ScaffoldMessenger.of(context);
          await copyText(text);
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(t.copied)));
        },
        child: Text(T.of(context).copy),
      );
}

Future<void> copyText(String text) => Clipboard.setData(ClipboardData(text: text));
