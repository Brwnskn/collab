import 'package:flutter/material.dart';
import 'package:quill_native_bridge/quill_native_bridge.dart';

import 'l10n/app_localizations.dart';
import 'models.dart';
import 'ui.dart';
import 'workspace.dart';

bool isPicture(Attachment f) => f.mime.startsWith('image/') && f.bytes.isNotEmpty;

/// Every picture in the user's chats, newest first. A temporary chat leaves nothing behind, so it is not here.
List<Attachment> galleryPictures(Iterable<Chat> chats) {
  final found = [
    for (final c in chats)
      if (!c.temporary)
        for (final m in [...c.messages, for (final p in c.privates.values) ...p])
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

Future<void> showGallery(BuildContext context, Workspace w) => showPanel(
      context,
      AppLocalizations.of(context).gallery,
      width: 760,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = AppLocalizations.of(context);
          final all = galleryPictures(w.chats);
          if (all.isEmpty) return Text(t.galleryEmpty, key: const Key('galleryEmpty'));
          return Wrap(spacing: 12, runSpacing: 12, children: [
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
          ]);
        },
      ),
    );
