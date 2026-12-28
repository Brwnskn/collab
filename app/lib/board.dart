import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'export.dart';
import 'models.dart';
import 'ui.dart';
import 'workspace.dart';

/// True on screens larger than 8 inches, such as tablets and computers.
bool overEightInches(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return sqrt(s.width * s.width + s.height * s.height) / 160 > 8;
}

/// The day and time of a message or a piece of work. Empty when it is not known.
String whenWords(BuildContext context, DateTime time) {
  if (time.year < 2000) return '';
  final words = MaterialLocalizations.of(context);
  final clock = words.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
  return DateUtils.isSameDay(time, DateTime.now()) ? clock : '${words.formatShortMonthDay(time)}, $clock';
}

/// A document's words without its formatting.
String docWords(Doc d) => [for (final op in d.content) if ((op as Map)['insert'] is String) op['insert'] as String].join();

/// Files the user added to this chat or its project.
List<Attachment> sourceFiles(Workspace w) {
  final c = w.current!;
  return [
    for (final m in c.messages) ...m.files,
    for (final said in c.privates.values) for (final m in said) ...m.files,
    ...?w.projects.where((p) => p.id == c.project).firstOrNull?.files,
  ];
}

/// The finished work, newest first. It stays here when its window closes.
class WorkList extends StatelessWidget {
  const WorkList(this.w, {super.key, required this.onOpen, required this.onEmail, required this.onClose, required this.onFile});
  final Workspace w;
  final ValueChanged<Doc> onOpen, onEmail;
  final VoidCallback onClose;
  final ValueChanged<Attachment> onFile;

  /// With more than this many pieces of work, the sources move to the plus button.
  static const roomForSources = 5;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final work = w.finished;
    return Material(
      key: const Key('workList'),
      color: Theme.of(context).colorScheme.surface,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
        Row(children: [
          Expanded(child: heading(context, t.finishedWork)),
          IconButton(key: const Key('closeWork'), tooltip: t.close, icon: const Icon(Icons.close), onPressed: onClose),
        ]),
        if (work.isEmpty) Text(t.noWork),
        for (final d in work)
          ListTile(
            key: Key('work-${d.id}'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined),
            title: Text(d.title.isEmpty ? t.untitled : d.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(whenWords(context, d.made)),
            onTap: () => onOpen(d),
            trailing: PopupMenuButton<String>(
              key: Key('download-${d.id}'),
              tooltip: t.download,
              icon: const Icon(Icons.download),
              onSelected: (v) async {
                switch (v) {
                  case 'email':
                    onEmail(d);
                  case 'delete':
                    if (!await confirm(context, t.deleteDocQuestion, t.delete)) return;
                    w.docs.remove(d);
                    w.changed(now: true);
                  case 'text':
                    final done = await saveFile('${d.title}.txt', utf8.encode(docWords(d)));
                    if (done && context.mounted) tell(context, t.saved);
                  default:
                    await exportBlocks(context, d.title.isEmpty ? t.untitled : d.title, blocksFromDoc(d.content, font: w.settings.editorFont), pdf: v == 'pdf');
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'word', child: Text(t.saveWord)),
                PopupMenuItem(value: 'pdf', child: Text(t.savePdf)),
                PopupMenuItem(value: 'text', child: Text(t.saveText)),
                PopupMenuItem(key: Key('email-${d.id}'), value: 'email', child: Text(t.emailSend)),
                PopupMenuItem(value: 'delete', child: Text(t.delete)),
              ],
            ),
          ),
        if (overEightInches(context) && work.length <= roomForSources) ...[
          const Divider(height: 32),
          heading(context, t.sources),
          SourceList(w, onFile: onFile),
        ],
      ]),
    );
  }
}

/// Files, and what the AIs are told to remember.
class SourceList extends StatelessWidget {
  const SourceList(this.w, {super.key, required this.onFile});
  final Workspace w;
  final ValueChanged<Attachment> onFile;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final all = sourceFiles(w);
    final photos = [for (final f in all) if (f.mime.startsWith('image/')) f];
    final files = [for (final f in all) if (!f.mime.startsWith('image/')) f];
    final remember = w.settings.instructions.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (all.isEmpty && remember.isEmpty) Text(t.noSources, style: soft(context)),
      // The photos have a folder of their own.
      ListTile(
        key: const Key('photosFolder'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.photo_library_outlined),
        title: Text('${t.photos} · ${photos.length}'),
        onTap: () => showPhotos(context, photos, onFile),
      ),
      for (final f in files)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.attach_file),
          title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => showSource(context, f, onFile),
        ),
      if (remember.isNotEmpty)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.psychology_outlined),
          title: Text(t.memory),
          subtitle: Text(remember, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => showPanel(context, t.memory, (_) => SelectableText(remember)),
        ),
    ]);
  }
}

/// The photos folder. Tapping a photo opens it large, to use again or to save.
Future<void> showPhotos(BuildContext context, List<Attachment> photos, ValueChanged<Attachment> onFile) => showPanel(
      context,
      T.of(context).photos,
      width: 480,
      (panel) => photos.isEmpty
          ? Text(T.of(panel).noPhotos)
          : Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (i, f) in photos.indexed)
                Semantics(
                  button: true,
                  label: f.name,
                  child: InkWell(
                    key: Key('photo-$i'),
                    onTap: () => showSource(panel, f, (f) {
                      Navigator.pop(panel);
                      onFile(f);
                    }),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(f.bytes, width: 104, height: 104, fit: BoxFit.cover, cacheWidth: 312,
                          errorBuilder: (_, __, ___) => const SizedBox.square(dimension: 104, child: Icon(Icons.broken_image_outlined))),
                    ),
                  ),
                ),
            ]),
    );

Future<void> showSources(BuildContext context, Workspace w, ValueChanged<Attachment> onFile) => showPanel(
      context,
      T.of(context).sources,
      width: 480,
      (panel) => SourceList(w, onFile: (f) {
        Navigator.pop(panel);
        onFile(f);
      }),
    );

Future<void> showSource(BuildContext context, Attachment f, ValueChanged<Attachment> onFile) => showPanel(
      context,
      f.name,
      (panel) {
        final t = T.of(panel);
        // A file the app could read is kept as words, so its picture or layout is not here.
        final kept = f.bytes.isEmpty ? utf8.encode(f.text ?? '') : f.bytes;
        return Gap([
          if (f.text case final words?)
            SelectableText(words.length > 20000 ? '${words.substring(0, 20000)}…' : words)
          else if (f.mime.startsWith('image/'))
            Image.memory(f.bytes, errorBuilder: (_, __, ___) => Text(t.fileDamaged)),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton(
              onPressed: () {
                Navigator.pop(panel);
                onFile(f);
              },
              child: Text(t.useFile),
            ),
            OutlinedButton(
              onPressed: () async {
                final done = await saveFile(f.bytes.isEmpty && !f.name.endsWith('.txt') ? '${f.name}.txt' : f.name, Uint8List.fromList(kept));
                if (done && panel.mounted) tell(panel, t.saved);
              },
              child: Text(t.saveCopy),
            ),
          ]),
        ]);
      },
    );
