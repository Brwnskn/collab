import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'ai.dart';
import 'export.dart';
import 'models.dart';
import 'picture.dart';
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

/// Files the user added to this chat or its project. What belongs to a private talk is not in here.
List<Attachment> sourceFiles(Workspace w) {
  final c = w.current!;
  return [
    for (final m in c.messages) ...m.files,
    ...?w.projects.where((p) => p.id == c.project).firstOrNull?.files,
  ];
}

/// The finished work, newest first. It stays here when its window closes.
class WorkList extends StatelessWidget {
  const WorkList(this.w, {super.key, required this.onOpen, required this.onEmail, required this.onClose, required this.onFile, required this.onChats, required this.onPictures, required this.onAdditions});
  final Workspace w;
  final ValueChanged<Doc> onOpen, onEmail;
  final VoidCallback onClose, onChats, onPictures, onAdditions;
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
        // Each part of the board is one tap away, on every screen and with any number of works.
        Wrap(spacing: 4, runSpacing: 2, children: [
          _section('boardSources', Icons.folder_open, t.sources, () => showSources(context, w, onFile)),
          _section('boardChats', Icons.chat_bubble_outline, t.recentChats, w.busy ? null : onChats),
          _section('boardPictures', Icons.photo_library_outlined, t.gallery, onPictures),
          _section('boardAdditions', Icons.checklist, t.sharedPlan, onAdditions),
        ]),
        const Divider(),
        if (work.isEmpty) Text(t.noWork),
        for (final d in work)
          _Boxed(ListTile(
            key: Key('work-${d.id}'),
            dense: true,
            contentPadding: const EdgeInsetsDirectional.only(start: 12),
            horizontalTitleGap: 10,
            leading: const Icon(Icons.description_outlined),
            title: Text(d.title.isEmpty ? t.untitled : d.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
            subtitle: Text([if (d.by.isNotEmpty) aiById(d.by).name, whenWords(context, d.made)].join(' · ')),
            onTap: () => onOpen(d),
            trailing: PopupMenuButton<String>(
              key: Key('download-${d.id}'),
              tooltip: t.download,
              icon: const Icon(Icons.vertical_align_bottom),
              onSelected: (v) async {
                switch (v) {
                  case 'email':
                    onEmail(d);
                  case 'delete':
                    if (!await confirm(context, t.deleteDocQuestion, t.delete)) return;
                    w.docs.remove(d);
                    w.changed(now: true);
                  case 'text':
                    final done = await saveFile('${d.title}.txt', utf8.encode('${docWords(d)}\n${blocksToText(legalCover(context))}'));
                    if (done && context.mounted) tell(context, savedWords(t));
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
          )),
        if ((overEightInches(context) || MediaQuery.sizeOf(context).width >= 900) && work.length <= roomForSources) ...[
          const SizedBox(height: 16),
          heading(context, t.sources),
          const SizedBox(height: 8),
          SourceList(w, onFile: onFile),
        ],
      ]),
    );
  }

  Widget _section(String id, IconData icon, String label, VoidCallback? action) =>
      TextButton.icon(key: Key(id), onPressed: action, icon: Icon(icon, size: 18), label: Text(label));
}

/// Files, and what the AIs are told to remember.
class SourceList extends StatelessWidget {
  const SourceList(this.w, {super.key, required this.onFile});
  final Workspace w;
  final ValueChanged<Attachment> onFile;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final files = sourceFiles(w);
    final remember = w.settings.instructions.trim();
    Widget row(IconData icon, String title, String words, VoidCallback? go, {String? key}) => _Boxed(ListTile(
          key: key == null ? null : Key(key),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 10,
          leading: Icon(icon),
          title: Text(title, style: const TextStyle(fontSize: 15)),
          subtitle: Text(words, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: go,
        ));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(Icons.folder_outlined, t.files, files.isEmpty ? t.noSources : files.map((f) => f.name).join(', '), files.isEmpty
          ? null
          : () => showPanel(context, t.files, width: 480, (panel) => Column(children: [
                for (final f in files)
                  ListTile(
                    leading: Icon(f.mime.startsWith('image/') ? Icons.image_outlined : Icons.attach_file),
                    title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => showSource(panel, f, (f) {
                      Navigator.pop(panel);
                      onFile(f);
                    }),
                  ),
              ])), key: 'sourceFiles'),
      if (remember.isNotEmpty) row(Icons.person_outline, t.memory, remember, () => showPanel(context, t.memory, (_) => SelectableText(remember))),
    ]);
  }
}

/// A row with a thin line around it, as on the approved home page.
class _Boxed extends StatelessWidget {
  const _Boxed(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
          child: child,
        ),
      );
}

Future<void> showSources(BuildContext context, Workspace w, ValueChanged<Attachment> onFile) => showPanel(
      context,
      T.of(context).sources,
      width: 480,
      (panel) => SourceList(w, onFile: (f) {
        Navigator.pop(panel);
        onFile(f);
      }),
    );

/// Saves a file from a chat. After a restart the app has only the words of a file that it could read, so those are saved as text.
Future<bool> saveSource(Attachment f) async {
  final bytes = await f.load();
  final words = bytes.isEmpty;
  return saveFile(words && !f.name.endsWith('.txt') ? '${f.name}.txt' : f.name, words ? Uint8List.fromList(utf8.encode(f.text ?? '')) : bytes, made: f.made);
}

Future<void> showSource(BuildContext context, Attachment f, ValueChanged<Attachment> onFile) => showPanel(
      context,
      f.name,
      (panel) {
        final t = T.of(panel);
        // A file the app could read is kept as words, so its picture or layout is not here.
        return Gap([
          if (f.text case final words?)
            SelectableText(words.length > 20000 ? '${words.substring(0, 20000)}…' : words)
          else if (f.mime.startsWith('image/'))
            PictureOf(f, damaged: Text(t.fileDamaged)),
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
                var words = t.saveFailed;
                try {
                  if (!await saveSource(f)) return;
                  words = savedWords(t);
                } on FileLost {
                  words = t.filesLost(f.name);
                } catch (_) {
                  // The words above say so.
                }
                if (panel.mounted) tell(panel, words);
              },
              child: Text(t.saveCopy),
            ),
          ]),
        ]);
      },
    );
