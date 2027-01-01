import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:quill_native_bridge/quill_native_bridge.dart';

import 'ai.dart' show aiById;
import 'board.dart' show saveSource;
import 'export.dart';
import 'l10n/app_localizations.dart';
import 'files.dart';
import 'device.dart' show onPhone;
import 'models.dart';
import 'picture.dart';
import 'ui.dart';
import 'workspace.dart';

bool isPicture(Attachment f) => f.mime.startsWith('image/') && f.size > 0;

/// Files with the time they came into a chat, newest first.
List<(DateTime, FilePlace)> _filesIn(Iterable<Chat> chats, bool includePrivate, bool Function(Attachment) wanted) => [
      for (final c in chats)
        if (!c.temporary)
          for (final m in [...c.messages, if (includePrivate) for (final p in c.privates.values) ...p])
            for (final f in m.files)
              if (wanted(f)) (m.time, (at: m.files, file: f)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

/// Every picture in the user's chats, newest first. A temporary chat leaves nothing behind, so it is not here.
List<Attachment> galleryPictures(Iterable<Chat> chats, {bool includePrivate = true}) => [for (final (_, p) in _filesIn(chats, includePrivate, isPicture)) p.file];

/// Every other file: PDFs, Word and Excel files, videos and the rest. A file that was used again shows once.
List<(DateTime, FilePlace)> _otherFiles(Workspace w, bool includePrivate) {
  final seen = <String>{};
  return [for (final x in _filesIn(w.chats, includePrivate, (f) => !isPicture(f))) if (seen.add(x.$2.file.id)) x];
}

/// Everything in order: the years, in each its months, in each its days. Newest first.
List<(int, List<(DateTime, List<(DateTime, List<V>)>)>)> byMonth<V>(List<(DateTime, V)> all) {
  final years = <int, Map<DateTime, Map<DateTime, List<V>>>>{};
  for (final (time, what) in all) {
    ((years[time.year] ??= {})[DateTime(time.year, time.month)] ??= {}).putIfAbsent(DateTime(time.year, time.month, time.day), () => []).add(what);
  }
  return [
    for (final MapEntry(key: year, value: months) in years.entries)
      (year, [for (final MapEntry(key: month, value: days) in months.entries) (month, [for (final MapEntry(key: day, value: list) in days.entries) (day, list)])]),
  ];
}

/// Every document, newest first: what the AIs finished and what the user wrote. An empty page is not one yet.
List<Doc> galleryDocs(Workspace w) => [
      for (final d in w.docs)
        if (!w.chats.any((c) => c.temporary && c.id == d.chat) && (d.title.trim().isNotEmpty || blocksToText(blocksFromDoc(d.content)).isNotEmpty)) d,
    ]..sort((a, b) => b.made.compareTo(a.made));

/// Copies a picture. Where the device can't, it is saved instead, and the words say which of the two happened.
Future<void> copyPicture(BuildContext context, Attachment f) async {
  final t = AppLocalizations.of(context);
  try {
    final device = QuillNativeBridge();
    if (await device.isSupported(QuillNativeBridgeFeature.copyImageToClipboard)) {
      await device.copyImageToClipboard(await f.load());
      if (context.mounted) tell(context, t.pictureCopied);
      return;
    }
  } catch (_) {
    // Saved below instead.
  }
  if (context.mounted) await savePicture(context, f);
}

Future<void> savePicture(BuildContext context, Attachment f) async {
  final t = AppLocalizations.of(context);
  try {
    if (await saveFile(f.name, await f.load(), made: f.made) && context.mounted) tell(context, savedWords(t));
  } on FileLost {
    if (context.mounted) tell(context, t.filesLost(f.name));
  } catch (_) {
    if (context.mounted) tell(context, t.saveFailed);
  }
}

/// Carl, Jan 1, 2027: this is the Library. It keeps everything by itself: the pictures, the documents, the files and the chats,
/// by year, month and day. Documents and forms come down as PDF.
Future<void> showGallery(BuildContext context, Workspace w, {bool includePrivate = true, ValueChanged<Doc>? onDoc, String part = 'photos'}) => showPanel(
      context,
      AppLocalizations.of(context).gallery,
      width: 760,
      (_) => _Gallery(w, includePrivate: includePrivate, onDoc: onDoc, part: part),
    );

class _Gallery extends StatefulWidget {
  const _Gallery(this.w, {required this.includePrivate, this.onDoc, required this.part});

  /// What shows first: photos, docs, files or chats.
  final String part;
  final Workspace w;
  final bool includePrivate;

  /// Opens a document.
  final ValueChanged<Doc>? onDoc;
  @override
  State<_Gallery> createState() => _GalleryState();
}

/// Storage that the user may have already. The user chooses, and B² has nothing to do with it.
const clouds = [
  ('Google Drive', 'https://drive.google.com/'),
  ('OneDrive', 'https://onedrive.live.com/'),
  ('Dropbox', 'https://www.dropbox.com/'),
  ('iCloud', 'https://www.icloud.com/'),
];

class _GalleryState extends State<_Gallery> {
  late String _part = widget.part;

  /// What the user has picked to delete, or null while nothing is being picked.
  Set<Object>? _picked;

  /// Puts a box to tick beside something while the user picks.
  Widget _tick(Object what, String name, Widget child, {bool above = false}) {
    final picked = _picked;
    if (picked == null) return child;
    final box = Semantics(
      label: name,
      child: Checkbox(
        key: Key('tick-$name'),
        value: picked.contains(what),
        onChanged: (yes) => setState(() => yes! ? picked.add(what) : picked.remove(what)),
      ),
    );
    return above ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [box, child]) : Row(children: [box, Expanded(child: child)]);
  }

  Future<void> _delete(AppLocalizations t) async {
    final picked = _picked!;
    final mine = w.visit;
    var everywhere = false;
    if (w.elsewhere(picked) == 0) {
      if (!await confirm(context, t.deleteManyAsk('${picked.length}'), t.delete)) return;
    } else {
      // ChatGPT's check, Jan 1, 2027: a picture that is used in other chats too never goes from there without the user saying so.
      final answer = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          content: Text(t.alsoElsewhere('${picked.length}')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
            TextButton(key: const Key('everyCopy'), onPressed: () => Navigator.pop(context, true), child: Text(t.everyCopy)),
            FilledButton(key: const Key('onlyHere'), onPressed: () => Navigator.pop(context, false), child: Text(t.onlyHere)),
          ],
        ),
      );
      if (answer == null) return;
      everywhere = answer;
    }
    if (!mounted || w.visit != mine) return;
    w.removeFromLibrary(picked, everywhere: everywhere);
    setState(() => _picked = null);
  }

  Workspace get w => widget.w;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = AppLocalizations.of(context);
          final pictures = _filesIn(w.chats, widget.includePrivate, isPicture), files = _otherFiles(w, widget.includePrivate);
          final docs = [for (final d in galleryDocs(w)) (d.made, d)];
          // ChatGPT's check, Jan 1, 2027: every chat that is kept, also one with only private messages or none. Show all in the menu leads here.
          final chats = <(DateTime, Chat)>[], unwritten = <Chat>[];
          for (final c in w.chats) {
            if (c.temporary) continue;
            final times = [for (final said in [c.messages, ...c.privates.values]) if (said.isNotEmpty) said.last.time]..sort();
            if (times.isEmpty) {
              unwritten.add(c);
            } else {
              chats.add((times.last, c));
            }
          }
          chats.sort((a, b) => b.$1.compareTo(a.$1));
          // Files in a project have no date of their own.
          final kept = <FilePlace>[for (final p in w.projects) for (final f in p.files) (at: p.files, file: f)];
          return Gap([
            Text('${t.galleryKeeps} ${t.galleryHere}'),
            Text(t.payCloud, style: const TextStyle(fontWeight: FontWeight.bold)),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (id, words, count) in [
                ('photos', t.photos, pictures.length),
                ('docs', t.finishedWork, docs.length),
                ('files', t.files, files.length + kept.length),
                ('chats', t.chat, chats.length + unwritten.length),
              ])
                ChoiceChip(
                  key: Key('galleryPart-$id'),
                  label: Text('$words · $count'),
                  selected: _part == id,
                  onSelected: (_) => setState(() {
                    _part = id;
                    // Nothing is deleted that is out of sight.
                    _picked?.clear();
                  }),
                ),
            ]),
            Text(t.roomUsed(sizeWords({for (final f in w.allFiles) f.id: f.size}.values.fold(0, (a, b) => a + b))), key: const Key('roomUsed'), style: soft(context)),
            Wrap(spacing: 8, runSpacing: 4, children: [
              OutlinedButton.icon(
                key: const Key('librarySelect'),
                onPressed: () => setState(() => _picked = _picked == null ? {} : null),
                icon: Icon(_picked == null ? Icons.checklist : Icons.close, size: 18),
                label: Text(_picked == null ? t.selectMany : t.cancel),
              ),
              if (_picked case final picked?)
                FilledButton.icon(
                  key: const Key('libraryDelete'),
                  onPressed: picked.isEmpty ? null : () => _delete(t),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(t.deleteMany('${picked.length}')),
                ),
            ]),
            if (pictures.isNotEmpty || files.isNotEmpty) Note(t.galleryFull, key: const Key('galleryFull'), icon: Icons.info_outline),
            if (_part == 'photos' && pictures.isEmpty) Text(t.galleryEmpty, key: const Key('galleryEmpty')),
            ...switch (_part) {
              'docs' => _dated(t, docs, (day) => [for (final d in day) _tick(d, d.title, _doc(t, d))]),
              'files' => [
                  ..._dated(t, files, (day) => [for (final p in day) _tick(p, p.file.name, _file(t, p.file))]),
                  if (kept.isNotEmpty) heading(context, t.projects),
                  for (final p in kept) _tick(p, p.file.name, _file(t, p.file)),
                ],
              'chats' => [
                  for (final c in unwritten) _tick(c, c.title, _chat(t, c)),
                  ..._dated(t, chats, (day) => [for (final c in day) _tick(c, c.title, _chat(t, c))]),
                ],
              _ => _dated(t, pictures, (day) => [Wrap(spacing: 12, runSpacing: 12, children: [for (final p in day) _tick(p, p.file.name, _picture(t, p.file), above: true)])]),
            },
            heading(context, t.ownCloud),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (name, link) in clouds)
                OutlinedButton.icon(key: Key('cloud-$name'), onPressed: () => openLink(link), icon: const Icon(Icons.open_in_new, size: 18), label: Text(name)),
            ]),
            // At the beginning and at the end, so nobody can miss it.
            Text(t.payCloud, style: const TextStyle(fontWeight: FontWeight.bold)),
          ]);
        },
      );

  /// The years, with a fold for each month. The newest month is open.
  List<Widget> _dated<V>(AppLocalizations t, List<(DateTime, V)> all, List<Widget> Function(List<V> day) show) {
    final language = Localizations.localeOf(context).toString();
    final month = DateFormat.MMMM(language), day = DateFormat.MMMEd(language);
    final years = byMonth(all);
    return [
      for (final (year, months) in years) ...[
        heading(context, '$year'),
        for (final (m, days) in months)
          // When a month opens or closes, what stands below it moves, and other pictures come into view.
          NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              picturesMoved.ring();
              return false;
            },
            child: SizeChangedLayoutNotifier(child: ExpansionTile(
            key: PageStorageKey('library-$_part-${m.year}-${m.month}'),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            initiallyExpanded: m == years.first.$2.first.$1,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: Text('${month.format(m)} · ${days.fold(0, (n, d) => n + d.$2.length)}', style: const TextStyle(fontWeight: FontWeight.bold)),
            children: [
              if (_part != 'chats')
                TextButton.icon(
                  key: Key('librarySave-${m.year}-${m.month}'),
                  onPressed: () => _saveMonth(t, m),
                  icon: const Icon(Icons.save_alt, size: 18),
                  label: Text('${t.save}: ${month.format(m)} ${m.year}'),
                ),
              for (final (d, list) in days) ...[
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(day.format(d), style: soft(context))),
                ...show(list),
              ],
            ],
          ))),
      ],
    ];
  }

  /// All pictures, documents and files of one month in one file, for example for a separate disk.
  Future<void> _saveMonth(AppLocalizations t, DateTime month) async {
    bool inside(DateTime time) => time.year == month.year && time.month == month.month;
    final cover = legalCover(context);
    final mine = w.visit;
    final files = [for (final (time, p) in [..._filesIn(w.chats, widget.includePrivate, isPicture), ..._otherFiles(w, widget.includePrivate)]) if (inside(time)) p.file];
    final docs = [for (final d in galleryDocs(w)) if (inside(d.made)) d];
    var words = t.saveFailed;
    try {
      final bytes = await Attachment.open(files, without: true, () => zipLibrary(files, docs, untitled: t.untitled, cover: cover));
      if (w.visit != mine) throw const AccountChanged();
      if (!await saveFile('CollabRater ${month.year}-${'${month.month}'.padLeft(2, '0')}.zip', bytes)) return;
      words = '${savedWords(t)} ${lostWords(t, files)}'.trim();
    } catch (_) {
      // The words above say so.
    }
    if (mounted) tell(context, words);
  }

  Widget _picture(AppLocalizations t, Attachment f) => SizedBox(
        width: 220,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            // Drawn small, so many pictures never fill the memory.
            child: PictureOf(f, width: 220, height: 160, cacheWidth: 440, fit: BoxFit.cover, damaged: Text(t.fileDamaged)),
          ),
          Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          Wrap(children: [
            TextButton.icon(key: Key('galleryCopy-${f.name}'), onPressed: () => copyPicture(context, f), icon: const Icon(Icons.copy, size: 18), label: Text(t.copy)),
            TextButton.icon(key: Key('gallerySave-${f.name}'), onPressed: () => savePicture(context, f), icon: const Icon(Icons.download, size: 18), label: Text(t.save)),
          ]),
        ]),
      );

  Widget _doc(AppLocalizations t, Doc d) {
    final name = d.title.trim().isEmpty ? t.untitled : d.title;
    return _line(
      Icons.description_outlined,
      name,
      d.by.isEmpty ? null : aiById(d.by).name,
      t.savePdf,
      () => exportBlocks(context, name, blocksFromDoc(d.content, font: w.settings.editorFont), pdf: true),
      onTap: widget.onDoc == null
          ? null
          : () {
              Navigator.pop(context);
              widget.onDoc!(d);
            },
    );
  }

  Widget _file(AppLocalizations t, Attachment f) => _line(
        f.mime.startsWith('video/') ? Icons.movie_outlined : f.mime == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.insert_drive_file_outlined,
        f.name,
        sizeWords(f.size > 0 ? f.size : (f.text ?? '').length),
        formBlocks(f) != null ? t.savePdf : t.save,
        () => _saveFile(t, f),
      );

  Widget _chat(AppLocalizations t, Chat c) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.chat_bubble_outline),
        title: Text(c.title.isEmpty ? t.newChat : c.title),
        onTap: () {
          w.select(c);
          Navigator.pop(context);
        },
      );

  Future<void> _saveFile(AppLocalizations t, Attachment f) async {
    if (formBlocks(f) case final form?) return exportBlocks(context, formName(f), form, pdf: true);
    var words = t.saveFailed;
    try {
      if (!await saveSource(f)) return;
      words = savedWords(t);
    } on FileLost {
      words = t.filesLost(f.name);
    } catch (_) {
      // The words above say so.
    }
    if (mounted) tell(context, words);
  }

  Widget _line(IconData icon, String name, String? about, String save, VoidCallback onSave, {VoidCallback? onTap}) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(name),
        subtitle: about == null ? null : Text(about),
        onTap: onTap,
        trailing: IconButton(tooltip: '$save: $name', icon: const Icon(Icons.download), onPressed: onSave),
      );
}

/// Only locally stored GIFs; a public composer never searches private messages.
/// No queries or pictures are transmitted to a third-party GIF service.
bool isGif(Attachment f) {
  if (f.mime != 'image/gif' || f.size < 6 || f.size > fileLimit) return false;
  // One that is not in the memory now was looked at when it came in.
  final bytes = f.here;
  return bytes == null || const ['GIF87a', 'GIF89a'].contains(String.fromCharCodes(bytes.take(6)));
}

List<Attachment> matchingGifs(Iterable<Chat> chats, String query, {String? privateAi}) {
  final words = query.trim().toLowerCase();
  return [
    for (final chat in chats)
      if (!chat.temporary)
        for (final message in (privateAi == null ? chat.messages : (chat.privates[privateAi] ?? const <Message>[])).reversed)
          for (final f in message.files)
            if (isGif(f) && f.name.toLowerCase().contains(words)) f,
  ];
}

/// Filename search for existing GIFs, with an explicit local file import.
/// This is deliberately local-only until a licensed, owner-approved online GIF
/// provider is configured. It keeps the GIF bytes (including animation).
Future<Attachment?> showGifPicker(BuildContext context, Workspace w, {String? privateAi}) {
  final chat = w.current;
  var query = '';
  return showPanel<Attachment>(context, 'GIF · ${T.of(context).gallery}', (panel) => StatefulBuilder(
    builder: (context, update) {
      final t = T.of(context);
      final cards = matchingGifs(privateAi == null ? w.chats : [if (chat != null) chat], query, privateAi: privateAi);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        TextField(
          key: const Key('gifSearch'),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'GIF'),
          onChanged: (text) => update(() => query = text),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('gifImport'),
          icon: const Icon(Icons.attach_file),
          label: Text(onPhone ? t.fromPhone : t.fromComputer),
          onPressed: () async {
            try {
              final picked = await openFile(acceptedTypeGroups: onPhone ? const [] : [const XTypeGroup(label: 'GIF', extensions: ['gif'])]);
              if (picked == null || !context.mounted) return;
              if (await picked.length() > fileLimit) throw const FileProblem('too_big');
              final gif = readFile(picked.name, await picked.readAsBytes());
              if (!isGif(gif)) throw const FileProblem('unknown_type');
              if (context.mounted) Navigator.pop(panel, gif);
            } on FileProblem catch (e) {
              if (context.mounted) tell(context, e.name == 'too_big' ? t.fileTooBig : t.fileUnknown);
            } catch (_) {
              if (context.mounted) tell(context, t.fileDamaged);
            }
          },
        ),
        if (cards.isEmpty) Text(t.helpNothing),
        for (final (i, f) in cards.take(40).indexed)
          ListTile(
            key: Key('gifResult-$i'),
            leading: PictureOf(f, width: 56, height: 48, fit: BoxFit.contain, cacheWidth: 112, damaged: const Icon(Icons.broken_image_outlined)),
            title: Text(f.name),
            trailing: const Icon(Icons.add),
            onTap: () => Navigator.pop(panel, f),
          ),
      ]);
    },
  ));
}
