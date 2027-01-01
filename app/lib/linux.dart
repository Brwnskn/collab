import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max, sqrt;
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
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

/// Finds one thing that somebody says in the sound of a microphone: 16,000 numbers a second, two bytes each.
/// The same rules as in Ear.kt on Android, so both hear alike.
class SpeechFinder {
  SpeechFinder({this.talk = false});

  /// In a talk half a second of quiet is the end. Otherwise it is 0.9 seconds.
  final bool talk;
  static const rate = 16000, _frame = 640; // 20 milliseconds

  final _sound = BytesBuilder();
  final _before = <Uint8List>[]; // The first 0.4 seconds, so no word loses its beginning.
  Uint8List _rest = Uint8List(0);
  double _floor = 0;
  int _frames = 0, _loud = 0, _quiet = 0;
  bool _speaking = false;

  /// True when it is over: the user has finished, or said nothing for 8 seconds.
  bool done = false;

  void add(List<int> bytes) {
    final all = (BytesBuilder(copy: false)..add(_rest)..add(bytes)).takeBytes();
    var at = 0;
    while (!done && at + _frame <= all.length) {
      _hear(Uint8List.sublistView(all, at, at + _frame));
      at += _frame;
    }
    _rest = Uint8List.fromList(Uint8List.sublistView(all, at));
  }

  void _hear(Uint8List part) {
    final numbers = ByteData.sublistView(part);
    var sum = 0.0;
    for (var i = 0; i < _frame; i += 2) {
      final n = numbers.getInt16(i, Endian.little);
      sum += n * n;
    }
    final level = sqrt(sum / (_frame / 2));
    _frames++;
    // How loud the room is by itself. It follows a noisier room slowly and a quieter one at once.
    _floor = _frames == 1 || level < _floor ? level : _floor + (level - _floor) * 0.004;
    final voice = level > max(250.0, _floor * 2.6);
    if (_speaking) {
      _sound.add(part);
      _quiet = voice ? 0 : _quiet + 1;
      done = _quiet >= (talk ? 25 : 45) || _sound.length > rate * 2 * 90;
      return;
    }
    _before.add(Uint8List.fromList(part));
    if (_before.length > 20) _before.removeAt(0);
    _loud = voice ? _loud + 1 : max(0, _loud - 1);
    if (_loud >= 5) {
      _speaking = true;
      _before.forEach(_sound.add);
    } else if (_frames > 400) {
      done = true;
    }
  }

  /// What was said, as a wav file, or null if nothing was.
  Uint8List? get wav {
    if (!_speaking) return null;
    final sound = _sound.toBytes(), head = ByteData(44);
    void word(int at, String s) {
      for (var i = 0; i < 4; i++) {
        head.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    word(0, 'RIFF');
    word(8, 'WAVE');
    word(12, 'fmt ');
    word(36, 'data');
    head
      ..setUint32(4, 36 + sound.length, Endian.little)
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, rate, Endian.little)
      ..setUint32(28, rate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(40, sound.length, Endian.little);
    return (BytesBuilder(copy: false)..add(head.buffer.asUint8List())..add(sound)).takeBytes();
  }
}

/// The microphone on Linux. A small program of the system hands over the plain sound, and nothing is ever written to the computer.
/// arecord comes with aplay, which plays the voice. parecord is there on some newer systems without it.
class LinuxMicrophone {
  LinuxMicrophone({this.programs = usual, this.patience = const Duration(seconds: 5)});
  static const usual = [
    ['arecord', '-q', '-t', 'raw', '-f', 'S16_LE', '-r', '16000', '-c', '1'],
    ['parecord', '--raw', '--format=s16le', '--rate=16000', '--channels=1', '--latency-msec=40'],
  ];
  final List<List<String>> programs;

  /// A microphone gives sound continuously, also in a silent room. A gap this long means capture failed.
  final Duration patience;

  /// Which listening this is, so one that was stopped can't answer later.
  int _turn = 0;
  Process? _program;
  void Function()? _enough;

  /// Records one thing the user says and returns it as a wav file, or null if nothing was said or it was stopped.
  Future<Uint8List?> hear({bool talk = false}) async {
    stop();
    final mine = _turn;
    for (final words in programs) {
      final Process program;
      try {
        program = await Process.start(words.first, words.sublist(1));
      } on ProcessException {
        continue; // This system does not have it. Perhaps it has the next one.
      }
      if (mine != _turn) {
        program.kill();
        return null;
      }
      _program = program;
      final finder = SpeechFinder(talk: talk), over = Completer<void>();
      void end() {
        if (!over.isCompleted) over.complete();
      }

      var enough = false;
      _enough = () {
        enough = true;
        end();
      };
      program.stderr.drain<void>().ignore();
      // A capture helper can stall after delivering some audio (for example,
      // when a device disappears). Reset the deadline on *every* audio chunk,
      // not just while waiting for the first one. The timeout ends this capture
      // through the same cleanup path as EOF, including partial speech.
      final sound = program.stdout.timeout(patience).listen((bytes) {
        finder.add(bytes);
        if (finder.done) end();
      }, onDone: end, onError: (Object _) => end(), cancelOnError: true);
      await over.future;
      // The light of the microphone goes out before anything else happens.
      program.kill();
      unawaited(sound.cancel());
      // After a stop another listening may have begun. Then these two belong to that one.
      if (mine != _turn) return null;
      _enough = null;
      _program = null;
      final wav = finder.wav;
      if (enough || finder.done || wav != null) return wav;
      // The program ended by itself before anything was said, for example because the microphone was pulled out.
      // That is not the same as a user who says nothing, so it never ends a talk without a word.
    }
    throw PlatformException(code: 'no_microphone');
  }

  /// The user tapped again: that was all. What was said until now still counts. False when it was not listening.
  bool finish() {
    final enough = _enough;
    enough?.call();
    return enough != null;
  }

  void stop() {
    _turn++;
    _program?.kill();
    _program = null;
    _enough?.call();
    _enough = null;
  }
}
