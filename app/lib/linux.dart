import 'dart:convert';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

/// The number Linux gave this computer when it was installed. Only read, never sent anywhere.
Future<String?> linuxId() async {
  for (final path in const ['/etc/machine-id', '/var/lib/dbus/machine-id']) {
    try {
      final id = (await File(path).readAsString()).trim();
      if (RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return id;
    } on FileSystemException {
      // Try the other place.
    }
  }
  return null;
}

/// Some Linux computers have no password storage. There, the same small things go in a file that
/// only this user's account can open. Without it, the key to the user's work would be lost.
class KeyFile {
  KeyFile([this._place]);
  final File? _place;

  Future<File> get _file async => _place ?? File('${(await getApplicationSupportDirectory()).path}/keys.json');

  Future<Map<String, String>> _all() async {
    final file = await _file;
    if (!await file.exists()) return {};
    return (jsonDecode(await file.readAsString()) as Map).cast<String, String>();
  }

  Future<String?> read(String key) async => (await _all())[key];

  static Future<void> _last = Future.value();

  /// One at a time, and swapped in at the end, so nothing is lost if the app closes halfway.
  Future<void> write(String key, String? value) => _last = _last.catchError((_) {}).then((_) async {
        final all = await _all();
        if (all[key] == value) return;
        value == null ? all.remove(key) : all[key] = value;
        final file = await _file;
        await file.parent.create(recursive: true);
        final next = File('${file.path}.new');
        await next.writeAsString('');
        final shut = await Process.run('chmod', ['600', next.path]);
        if (shut.exitCode != 0) throw FileSystemException('could not protect the file', next.path);
        await next.writeAsString(jsonEncode(all), flush: true);
        await next.rename(file.path);
      });
}

/// The voices in the list that "spd-say -L" prints: a name, which may have spaces, a language and a variant.
List<Map<String, String>> linuxVoices(String list) {
  final all = [
    for (final line in const LineSplitter().convert(list).skip(1))
      if (RegExp(r'^\s*(\S.*?)\s+([A-Za-z]{2,3}(?:[-_]\S+)?)\s+\S+\s*$').firstMatch(line) case final found?)
        {'name': found[1]!, 'locale': found[2]!},
  ];
  // "English+Adam" is the same voice with an effect. There are thousands.
  final plain = [for (final v in all) if (!v['name']!.contains('+')) v];
  return plain.isEmpty ? all : plain;
}

/// Reads aloud with Speech Dispatcher, which most Linux desktops come with. flutter_tts does not cover Linux.
class LinuxVoice extends FlutterTts {
  static const _program = 'spd-say';
  Process? _speaking;
  Map<String, String>? _voice;
  int _rate = 0, _pitch = 0;

  @override
  Future<dynamic> get getVoices async {
    final found = await Process.run(_program, const ['-L'], stdoutEncoding: utf8).timeout(const Duration(seconds: 10));
    if (found.exitCode != 0) throw const OSError('no voices');
    return linuxVoices(found.stdout as String);
  }

  @override
  Future<dynamic> awaitSpeakCompletion(bool awaitCompletion) async {}

  @override
  Future<dynamic> setVoice(Map<String, String> voice) async => _voice = voice;

  /// The app's normal speed is 0.5. Here normal is 0, from -100 to 100.
  @override
  Future<dynamic> setSpeechRate(double rate) async => _rate = ((rate - 0.5) * 200).round().clamp(-100, 100);

  @override
  Future<dynamic> setPitch(double pitch) async => _pitch = ((pitch - 1) * 100).round().clamp(-100, 100);

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    final voice = _voice;
    final speaking = _speaking = await Process.start(_program, [
      '--wait', '--rate', '$_rate', '--pitch', '$_pitch',
      if (voice != null) ...['--language', voice['locale']!, '--synthesis-voice', voice['name']!],
      '--', text,
    ]);
    speaking.stdout.drain<void>().ignore();
    speaking.stderr.drain<void>().ignore();
    await speaking.exitCode;
    if (identical(_speaking, speaking)) _speaking = null;
  }

  @override
  Future<dynamic> stop() async {
    final speaking = _speaking;
    if (speaking == null) return;
    _speaking = null;
    await Process.run(_program, const ['--cancel']);
    speaking.kill();
  }
}
