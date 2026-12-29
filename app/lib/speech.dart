import 'dart:ffi';
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_tts/flutter_tts.dart';

import 'linux.dart';

/// Picks the voices worth offering on Android and Linux, which list hundreds in every language.
/// Only the user's language, and only voices that work without sending the words away.
List<Map<String, String>> nearVoices(List<Map<String, String>> all, Locale locale) {
  String place(Map<String, String> v) => (v['locale'] ?? '').replaceAll('_', '-').toLowerCase();
  final language = locale.languageCode.toLowerCase();
  final here = '$language-${(locale.countryCode ?? '').toLowerCase()}';
  final mine = [
    for (final v in all)
      if (place(v).split('-').first == language && v['network_required'] != '1' && !(v['features'] ?? '').contains('notInstalled')) v,
  ];
  mine.sort((a, b) {
    final near = (place(a) == here ? 0 : 1).compareTo(place(b) == here ? 0 : 1);
    return near != 0 ? near : a['name']!.compareTo(b['name']!);
  });
  return mine;
}

/// The name of a language as a phone's voice window knows it. The device's own kind of a language comes first, such as British English.
String speechTag(Locale app, Locale device) {
  if (app.languageCode == 'zh') {
    final old = app.scriptCode == 'Hant' || (app.scriptCode == null && const {'TW', 'HK', 'MO'}.contains(app.countryCode));
    if (device.languageCode == 'zh' && device.countryCode != null && const {'TW', 'HK', 'MO'}.contains(device.countryCode) == old) return 'zh-${device.countryCode}';
    return old ? 'zh-TW' : 'zh-CN';
  }
  return app.languageCode == device.languageCode ? device.toLanguageTag() : app.toLanguageTag();
}

/// A spoken conversation: listen, send, read the answers aloud, and listen again.
/// It ends when the user says nothing, when nothing comes back to read, or when [going] turns false.
Future<void> converse<M>({
  required bool Function() going,
  required Future<String?> Function() listen,
  required Future<List<M>> Function(String words) ask,
  required Future<void> Function(List<M> answers) read,
}) async {
  while (going()) {
    final words = (await listen())?.trim() ?? '';
    if (words.isEmpty || !going()) return;
    final answers = await ask(words);
    if (answers.isEmpty || !going()) return;
    await read(answers);
  }
}

/// Reads replies aloud with the device's own voices, one for each AI.
class Speech {
  FlutterTts? _tts;
  /// Every voice on the device, and the ones that fit the app's language.
  List<Map<String, String>> _all = [];
  List<Map<String, String>> _voices = [];
  bool _stopped = false;
  int _reading = 0;

  /// Who is speaking right now: an AI's id, 'user' while the microphone listens, or null.
  final speaking = ValueNotifier<String?>(null);
  bool get works => _tts != null;

  /// Android's own voice window says when the user has finished. The other systems don't yet.
  bool get canTalk => talkForTests || (Platform.isAndroid && works);
  bool talkForTests = false;
  List<String> get voiceNames => [for (final v in _voices) v['name']!];

  /// Android's own names look like "en-us-x-sfg-local", so there voices are numbered instead.
  String label(String name, String voice) =>
      Platform.isAndroid ? '$voice ${voiceNames.indexOf(name) + 1} (${_voices.firstWhere((v) => v['name'] == name)['locale']})' : name;

  Locale? _locale;

  /// Offers the voices of the language the app is in, so German answers are not read by an English voice.
  void use(Locale locale) {
    _locale = locale;
    final near = nearVoices(_all, locale);
    // Android and Linux list hundreds, so there only the fitting ones count. Without one, the device picks.
    _voices = near.isNotEmpty || Platform.isAndroid || Platform.isLinux ? near : _all;
  }

  Future<void> begin() async {
    try {
      final tts = Platform.isLinux ? LinuxVoice() : FlutterTts();
      final found = await tts.getVoices as List?;
      _all = [
        for (final v in found ?? const [])
          if ((v as Map)['name'] != null)
            {
              'name': '${v['name']}',
              'locale': '${v['locale'] ?? ''}',
              if (Platform.isAndroid) for (final k in const ['network_required', 'features']) k: '${v[k] ?? ''}',
            },
      ];
      use(_locale ?? PlatformDispatcher.instance.locale);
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
    final mine = ++_reading;
    try {
    for (final line in lines) {
      if (_stopped || mine != _reading) return;
      // Every AI at the table gets the next voice, as far as the device has them.
      final at = max(0, team.indexOf(line.ai));
      final name = chosen[line.ai];
      final voice = _voices.where((v) => v['name'] == name).firstOrNull ?? (_voices.isEmpty ? null : _voices[at % _voices.length]);
      if (voice != null) await tts.setVoice({'name': voice['name']!, 'locale': voice['locale']!});
      final shared = _voices.length < team.length && name == null;
      await tts.setPitch(shared ? const [1.0, 1.35, 0.7, 1.2, 0.85][at % 5] : 1.0);
      await tts.setSpeechRate((0.5 * speed).clamp(0.1, 1.0));
      speaking.value = line.ai;
      await tts.speak(line.text.replaceAll(RegExp(r'```[\s\S]*?```'), ' '));
    }
    } finally {
      if (mine == _reading && speaking.value != 'user') speaking.value = null;
    }
  }

  Future<void> stop() async {
    _stopped = true;
    if (speaking.value != 'user') speaking.value = null;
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
