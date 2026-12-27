import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// One sound on the mixer: a file of plain 16-bit samples, and how it is used.
class Track {
  Track({required this.name, required this.path, required this.rate, required this.channels, required this.length}) : to = length;
  final String name;
  final String path;
  final int rate;
  final int channels;

  /// In seconds.
  final double length;
  double from = 0;
  double to;

  /// When it comes in.
  double start = 0;
  double volume = 1;

  /// -1 is all left and 1 is all right.
  double side = 0;
  double fadeIn = 0;
  double fadeOut = 0;
  bool mute = false;
  double get end => start + max(0, to - from);

  /// Plain values, so the mixing can run away from the screen.
  Map<String, Object> toMap() => {
        'path': path, 'rate': rate, 'channels': channels, 'from': from, 'to': to, 'start': start,
        'volume': volume, 'side': side, 'fadeIn': fadeIn, 'fadeOut': fadeOut,
      };
}

const mixRate = 44100;

/// Mixes the tracks into one stereo WAV file, a second at a time, so even long sounds need little memory.
void mixDown((List<Map<String, Object>>, String) job) {
  final (tracks, out) = job;
  double at(Map<String, Object> t, String key) => (t[key]! as num).toDouble();
  final seconds = tracks.fold(0.0, (m, t) => max(m, at(t, 'start') + max(0, at(t, 'to') - at(t, 'from'))));
  final total = (seconds * mixRate).ceil();
  final files = [for (final t in tracks) File(t['path']! as String).openSync()];
  final lengths = [for (final f in files) f.lengthSync()];
  final result = File(out).openSync(mode: FileMode.write);
  try {
    result.writeFromSync(_header(total * 4));
    for (var first = 0; first < total; first += mixRate) {
      final count = min(mixRate, total - first);
      final sum = Float64List(count * 2);
      for (final (n, t) in tracks.indexed) {
        final rate = t['rate']! as int, channels = t['channels']! as int;
        final start = at(t, 'start'), from = at(t, 'from');
        final double long = max(0.0, at(t, 'to') - from);
        final double fadeIn = at(t, 'fadeIn'), fadeOut = at(t, 'fadeOut'), side = at(t, 'side'), volume = at(t, 'volume');
        final left = volume * min(1.0, 1 - side), right = volume * min(1.0, 1 + side);
        // The part of this track that falls in this second.
        final int a = max(0, (start * mixRate).round() - first);
        final int b = min(count, ((start + long) * mixRate).round() - first);
        if (a >= b) continue;
        final frames = lengths[n] ~/ (2 * channels);
        double place(int i) => (from + (first + i) / mixRate - start) * rate;
        final int low = max(0, place(a).floor());
        final int high = min(frames, place(b).ceil() + 2);
        if (low >= high) continue;
        files[n].setPositionSync(low * 2 * channels);
        final bytes = files[n].readSync((high - low) * 2 * channels);
        final samples = ByteData.sublistView(bytes);
        final have = bytes.length ~/ (2 * channels);
        double sample(int frame, int channel) =>
            frame < 0 || frame >= have ? 0.0 : samples.getInt16((frame * channels + (channel < channels ? channel : channels - 1)) * 2, Endian.little).toDouble();
        for (var i = a; i < b; i++) {
          final p = place(i) - low;
          final f = p.floor();
          final k = p - f;
          final gone = (first + i) / mixRate - start;
          var gain = 1.0;
          if (fadeIn > 0 && gone < fadeIn) gain *= gone / fadeIn;
          if (fadeOut > 0 && long - gone < fadeOut) gain *= max(0, long - gone) / fadeOut;
          sum[i * 2] += (sample(f, 0) * (1 - k) + sample(f + 1, 0) * k) * left * gain;
          sum[i * 2 + 1] += (sample(f, 1) * (1 - k) + sample(f + 1, 1) * k) * right * gain;
        }
      }
      final part = ByteData(count * 4);
      for (var i = 0; i < sum.length; i++) {
        part.setInt16(i * 2, sum[i].round().clamp(-32768, 32767), Endian.little);
      }
      result.writeFromSync(part.buffer.asUint8List());
    }
  } finally {
    result.closeSync();
    for (final f in files) {
      f.closeSync();
    }
  }
}

Uint8List _header(int size) {
  final h = ByteData(44);
  void words(int at, String text) {
    for (var i = 0; i < text.length; i++) {
      h.setUint8(at + i, text.codeUnitAt(i));
    }
  }

  words(0, 'RIFF');
  h.setUint32(4, 36 + size, Endian.little);
  words(8, 'WAVEfmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little);
  h.setUint16(22, 2, Endian.little);
  h.setUint32(24, mixRate, Endian.little);
  h.setUint32(28, mixRate * 4, Endian.little);
  h.setUint16(32, 4, Endian.little);
  h.setUint16(34, 16, Endian.little);
  words(36, 'data');
  h.setUint32(40, size, Endian.little);
  return h.buffer.asUint8List();
}
