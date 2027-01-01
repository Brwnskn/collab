import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:quill_native_bridge/quill_native_bridge.dart';

import 'l10n/app_localizations.dart';
import 'files.dart';
import 'device.dart' show onPhone;
import 'models.dart';
import 'ui.dart';
import 'workspace.dart';

bool isPicture(Attachment f) => f.mime.startsWith('image/') && f.bytes.isNotEmpty;

/// Every picture in the user's chats, newest first. A temporary chat leaves nothing behind, so it is not here.
List<Attachment> galleryPictures(Iterable<Chat> chats, {bool includePrivate = true}) {
  final found = [
    for (final c in chats)
      if (!c.temporary)
        for (final m in [...c.messages, if (includePrivate) for (final p in c.privates.values) ...p])
          for (final f in m.files)
            if (isPicture(f)) (m.time, f),
  ];
  found.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, f) in found) f];
}

/// Copies a picture. Where the device can't, it is saved instead, and the words say which of the two happened.
Future<void> copyPicture(BuildContext context, Attachment f) async {
  final t = AppLocalizations.of(context);
  try {
    final device = QuillNativeBridge();
    if (await device.isSupported(QuillNativeBridgeFeature.copyImageToClipboard)) {
      await device.copyImageToClipboard(f.bytes);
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
    if (await saveFile(f.name, f.bytes, made: f.made) && context.mounted) tell(context, savedWords(t));
  } catch (_) {
    if (context.mounted) tell(context, t.saveFailed);
  }
}

Future<void> showGallery(BuildContext context, Workspace w, {bool includePrivate = true}) => showPanel(
      context,
      AppLocalizations.of(context).gallery,
      width: 760,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = AppLocalizations.of(context);
          final all = galleryPictures(w.chats, includePrivate: includePrivate);
          if (all.isEmpty) return Text(t.galleryEmpty, key: const Key('galleryEmpty'));
          return Gap([
            // Carl, Jan 1, 2027: people have to know that pictures add up.
            Note(t.galleryFull, key: const Key('galleryFull'), icon: Icons.info_outline),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final (i, f) in all.indexed)
                SizedBox(
                  width: 220,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      // Drawn small, so many pictures never fill the memory.
                      child: Image.memory(f.bytes,
                          width: 220, height: 160, cacheWidth: 440, fit: BoxFit.cover, semanticLabel: f.name, errorBuilder: (_, __, ___) => SizedBox(height: 160, child: Text(t.fileDamaged))),
                    ),
                    Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Wrap(children: [
                      TextButton.icon(key: Key('galleryCopy-$i'), onPressed: () => copyPicture(context, f), icon: const Icon(Icons.copy, size: 18), label: Text(t.copy)),
                      TextButton.icon(key: Key('gallerySave-$i'), onPressed: () => savePicture(context, f), icon: const Icon(Icons.download, size: 18), label: Text(t.save)),
                    ]),
                  ]),
                ),
            ]),
          ]);
        },
      ),
    );


/// Only locally stored GIFs; a public composer never searches private messages.
/// No queries or pictures are transmitted to a third-party GIF service.
bool isGif(Attachment f) =>
    f.mime == 'image/gif' && f.bytes.length >= 6 && f.bytes.length <= fileLimit &&
    (String.fromCharCodes(f.bytes.take(6)) == 'GIF87a' || String.fromCharCodes(f.bytes.take(6)) == 'GIF89a');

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
            leading: Image.memory(f.bytes, width: 56, height: 48, fit: BoxFit.contain,
                cacheWidth: 112, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
            title: Text(f.name),
            trailing: const Icon(Icons.add),
            onTap: () => Navigator.pop(panel, f),
          ),
      ]);
    },
  ));
}
