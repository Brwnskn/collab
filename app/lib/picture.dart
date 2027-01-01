import 'dart:async' show unawaited;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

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

/// Flutter keeps opened pictures for a while, also when nobody sees them any more. 48 MB is enough for a few screens of small ones.
/// It was 100 MB before, which is a lot on a small phone.
void boundPictures() => PaintingBinding.instance.imageCache
  ..maximumSizeBytes = 48 << 20
  ..maximumSize = 200;

/// Rings when pictures may have moved without anybody scrolling, for example because a month above them was opened.
final picturesMoved = PicturesMoved();

class PicturesMoved extends ChangeNotifier {
  void ring() => notifyListeners();
}

class _PictureOfState extends State<PictureOf> {
  Uint8List? _bytes;

  /// The opened picture of [_bytes].
  ImageProvider? _picture;
  void _take(Uint8List? bytes) {
    if (identical(bytes, _bytes)) return;
    // ChatGPT's check, Jan 1, 2027: taking the widget away is not enough. Flutter's own store lets go of it here too.
    final old = _picture;
    if (old != null) unawaited(old.evict());
    _bytes = bytes;
    _picture = bytes == null || bytes.isEmpty ? null : ResizeImage.resizeIfNeeded(widget.cacheWidth, null, MemoryImage(bytes));
  }

  /// ChatGPT's check, Jan 1, 2027: a month with hundreds of photos opened all of them at once. Where the size is known beforehand,
  /// a photo is fetched only when it is on the screen or close to it, and leaves the memory again when it is far away.
  bool get _patient => widget.width != null && widget.height != null;
  ScrollPosition? _scroll;
  bool _asked = false, _looking = false;

  @override
  void initState() {
    super.initState();
    picturesMoved.addListener(_moved);
    if (!_patient) _fetch();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_patient) return;
    final scroll = Scrollable.maybeOf(context)?.position;
    if (!identical(scroll, _scroll)) {
      _scroll?.removeListener(_soon);
      _scroll = scroll?..addListener(_soon);
    }
    _soon();
  }

  @override
  void dispose() {
    picturesMoved.removeListener(_moved);
    _scroll?.removeListener(_soon);
    _take(null);
    super.dispose();
  }

  @override
  void didUpdateWidget(PictureOf old) {
    super.didUpdateWidget(old);
    if (old.file.id == widget.file.id) return;
    _take(null);
    _asked = false;
    _patient ? _soon() : _fetch();
  }

  void _moved() {
    if (_patient) _soon();
  }

  /// Looks once after this frame, however often it is called.
  void _soon() {
    if (_looking) return;
    _looking = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _looking = false;
        if (mounted) _look();
      })
      ..ensureVisualUpdate();
  }

  void _look() {
    final near = _isNear();
    if (near == _asked) return;
    if (near) {
      _fetch();
      if (_bytes != null) setState(() {});
    } else {
      setState(() {
        _asked = false;
        _take(null);
      });
    }
  }

  /// Within one screen above or below what can be seen.
  bool _isNear() {
    final scroll = _scroll, box = context.findRenderObject();
    if (scroll == null || !scroll.hasPixels || !scroll.hasViewportDimension || box is! RenderBox || !box.hasSize) return true;
    final view = RenderAbstractViewport.maybeOf(box);
    if (view == null) return true;
    final top = view.getOffsetToReveal(box, 0).offset, screen = scroll.viewportDimension;
    return top + box.size.height > scroll.pixels - screen && top < scroll.pixels + 2 * screen;
  }

  void _fetch() {
    final file = widget.file;
    _asked = true;
    _take(file.here);
    if (_bytes != null) return;
    file.load().catchError((Object _) => Uint8List(0)).then((bytes) {
      // Nothing to show: the words for a damaged picture stand in its place.
      if (mounted && _asked && widget.file.id == file.id) setState(() => _take(bytes));
    });
  }

  @override
  Widget build(BuildContext context) => switch (_bytes) {
        null => SizedBox(width: widget.width, height: widget.height ?? 160),
        final bytes when bytes.isEmpty => SizedBox(width: widget.width, height: widget.height, child: widget.damaged),
        _ => Image(
            image: _picture!,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            semanticLabel: widget.file.name,
            errorBuilder: (_, _, _) => SizedBox(width: widget.width, height: widget.height, child: widget.damaged)),
      };
}
