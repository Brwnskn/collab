import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Plays the locally synthesized WAV on desktop systems, without sending
/// words to an OS TTS service. Windows uses its PCM player; Linux uses ALSA.
/// No external command receives the message or user-supplied executable path.
class DesktopVoicePlayer {
  Process? _player;
  int _generation = 0;

  Future<void> stop() async {
    _generation++;
    await _stopExisting();
  }

  Future<void> _stopExisting() async {
    final player = _player;
    _player = null;
    if (player != null) {
      player.kill();
      try { await player.exitCode.timeout(const Duration(seconds: 2)); } catch (_) {}
    }
  }

  Future<bool> play(Uint8List wav, double speed) async {
    final current = ++_generation;
    await _stopExisting();
    if (_generation != current) return false;
    Directory? dir;
    Process? player;
    try {
      if (wav.length < 44 || String.fromCharCodes(wav.take(4)) != 'RIFF') return false;
      final audio = Uint8List.fromList(wav);
      // Our engine creates PCM WAV files with a 44-byte header.
      final h = ByteData.sublistView(audio);
      final sampleRate = h.getUint32(24, Endian.little);
      final align = h.getUint16(32, Endian.little);
      if (sampleRate == 0 || align == 0) return false;
      final rate = (sampleRate * speed.clamp(0.5, 2.0)).round();
      h.setUint32(24, rate, Endian.little);
      h.setUint32(28, rate * align, Endian.little);
      final temp = await getTemporaryDirectory();
      dir = await temp.createTemp('collabrater-voice-');
      final f = File('${dir.path}${Platform.pathSeparator}reply.wav');
      await f.writeAsBytes(audio, flush: true);
      if (_generation != current) return false;
      if (Platform.isWindows) {
        player = await Process.start('powershell.exe', [
          '-NoProfile', '-NonInteractive', '-Command',
          r'$p = [System.Media.SoundPlayer]::new($env:COLLABRATER_WAV); $p.PlaySync(); $p.Dispose()',
        ], environment: {'COLLABRATER_WAV': f.path});
      } else if (Platform.isLinux) {
        player = await Process.start('aplay', ['-q', f.path]);
      } else {
        return false;
      }
      player.stdout.drain<void>().ignore();
      player.stderr.drain<void>().ignore();
      if (_generation != current) {
        player.kill();
        await player.exitCode;
        return false;
      }
      _player = player;
      final code = await player.exitCode.timeout(const Duration(minutes: 2), onTimeout: () { player!.kill(); return -1; });
      return code == 0 && _generation == current;
    } catch (_) {
      return false;
    } finally {
      if (identical(_player, player)) _player = null;
      if (dir != null) {
        try { await dir.delete(recursive: true); } catch (_) {}
      }
    }
  }
}
