import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'models.dart';

/// A picture from a chat. It is fetched from the device when it comes on the screen, and given back when it leaves.
class PictureOf extends StatefulWidget {
  const PictureOf(this.file, {super.key, required this.damaged, this.width, this.height, this.cacheWidth, this.fit});
  final Attachment file;

  /// What stands here when the picture can't be shown.
  final Widget damaged;
  final double? width, height;
  final int? cacheWidth;
  final BoxFit? fit;

  @override
  State<PictureOf> createState() => _PictureOfState();
}

class _PictureOfState extends State<PictureOf> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(PictureOf old) {
    super.didUpdateWidget(old);
    if (old.file.id != widget.file.id) _fetch();
  }

  void _fetch() {
    final file = widget.file;
    _bytes = file.here;
    if (_bytes != null) return;
    file.load().catchError((Object _) => Uint8List(0)).then((bytes) {
      // Nothing to show: the words for a damaged picture stand in its place.
      if (mounted && widget.file.id == file.id) setState(() => _bytes = bytes);
    });
  }

  @override
  Widget build(BuildContext context) => switch (_bytes) {
        null => SizedBox(width: widget.width, height: widget.height ?? 160),
        final bytes when bytes.isEmpty => SizedBox(width: widget.width, height: widget.height, child: widget.damaged),
        final bytes => Image.memory(bytes,
            width: widget.width,
            height: widget.height,
            cacheWidth: widget.cacheWidth,
            fit: widget.fit,
            semanticLabel: widget.file.name,
            errorBuilder: (_, _, _) => SizedBox(width: widget.width, height: widget.height, child: widget.damaged)),
      };
}
