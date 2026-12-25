import 'dart:ffi';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';

/// Reads replies aloud with the computer's own voices, one for each AI.
class Speech {
  FlutterTts? _tts;
  List<Map<String, String>> _voices = [];
  bool _stopped = false;
  bool get works => _tts != null;
  List<String> get voiceNames => [for (final v in _voices) v['name']!];

  Future<void> begin() async {
    try {
      final tts = FlutterTts();
      final found = await tts.getVoices as List?;
      _voices = [
        for (final v in found ?? const [])
          if ((v as Map)['name'] != null) {'name': '${v['name']}', 'locale': '${v['locale'] ?? ''}'},
      ];
      await tts.awaitSpeakCompletion(true);
      _tts = tts;
    } catch (_) {
      _tts = null; // No speech on this computer. Everything else still works.
    }
  }

  /// Gives each AI its own voice. With too few voices, pitch keeps them apart.
  Future<void> read(List<({String ai, String text})> lines, {required List<String> team, required Map<String, String> chosen, required double speed}) async {
    final tts = _tts;
    if (tts == null) return;
    await stop();
    _stopped = false;
    for (final line in lines) {
      if (_stopped) return;
      final at = team.indexOf(line.ai).clamp(0, 2);
      final name = chosen[line.ai];
      final voice = _voices.where((v) => v['name'] == name).firstOrNull ?? (_voices.isEmpty ? null : _voices[at % _voices.length]);
      if (voice != null) await tts.setVoice(voice);
      final shared = _voices.length < 3 && name == null;
      await tts.setPitch(shared ? const [1.0, 1.35, 0.7][at] : 1.0);
      await tts.setSpeechRate((0.5 * speed).clamp(0.1, 1.0));
      await tts.speak(line.text.replaceAll(RegExp(r'```[\s\S]*?```'), ' '));
    }
  }

  Future<void> stop() async {
    _stopped = true;
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

typedef _KeyC = Void Function(Uint8, Uint8, Uint32, IntPtr);
typedef _KeyDart = void Function(int, int, int, int);

/// Opens Windows' own voice typing, the same as pressing the Windows key and H.
/// The words land in the message box, and nothing is sent. Returns false elsewhere.
bool openVoiceTyping() {
  if (!Platform.isWindows) return false;
  try {
    final press = DynamicLibrary.open('user32.dll').lookupFunction<_KeyC, _KeyDart>('keybd_event');
    const windows = 0x5B, h = 0x48, up = 2;
    press(windows, 0, 0, 0);
    press(h, 0, 0, 0);
    press(h, 0, up, 0);
    press(windows, 0, up, 0);
    return true;
  } catch (_) {
    return false;
  }
}
