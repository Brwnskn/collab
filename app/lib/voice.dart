import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show max, min;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'device.dart' show dropPack, packState;
import 'packs.dart';

/// The languages the voice inside the app speaks.
const speaksInside = {'ar', 'bg', 'cs', 'da', 'de', 'el', 'en', 'es', 'et', 'fi', 'fr', 'hi', 'hr', 'hu', 'it', 'ja', 'lt', 'lv', 'nl', 'pl', 'pt', 'ro', 'ru', 'sk', 'sl', 'sv', 'tr', 'uk'};

/// Languages with a voice of their own, because the first voice does not know them. Chinese is one voice for both ways of writing.
/// Bengali, Irish and Maltese: Coqui. Chinese: MeloTTS. Their licenses are in voice_licenses.dart. Each has one speaker, so every AI sounds the same there.
const extraVoices = {
  'bn': ['voice-bn.onnx', 'voice-bn-tokens.txt'],
  'ga': ['voice-ga.onnx', 'voice-ga-tokens.txt'],
  'mt': ['voice-mt.onnx', 'voice-mt-tokens.txt'],
  'zh': ['voice-zh.onnx', 'voice-zh-tokens.txt', 'voice-zh-words.txt', 'voice-zh-numbers.fst', 'voice-zh-dates.fst'],
};

/// The languages the first ear understands: Moonshine base. The tiny one made about twice as many mistakes in noise.
const hearsInside = {'en'};

/// The languages the second ear understands: Omnilingual from Meta, Apache 2.0, changed for Hindi (see [setLetters]).
/// How well it did in our try is in records/TEST_RESULTS.md. It is weakest in Irish and Maltese.
const worldHears = {'ar', 'bg', 'cs', 'da', 'de', 'el', 'es', 'et', 'fi', 'fr', 'ga', 'hi', 'hr', 'hu', 'it', 'ja', 'lt', 'lv', 'mt', 'nl', 'pl', 'pt', 'ro', 'ru', 'sk', 'sl', 'sv', 'tr', 'uk', 'zh'};
const worldParts = ['world-ear.onnx', 'world-tokens.txt', 'world-letters-normal.bin', 'world-letters-hindi.bin', 'world-traditional.txt'];

/// Bengali has an ear of its own, because the second one writes it in Hindi letters: Vosk by Alpha Cephei, Apache 2.0.
const bengaliParts = ['bengali-ear-encoder.onnx', 'bengali-ear-decoder.onnx', 'bengali-ear-joiner.onnx', 'bengali-ear-tokens.txt'];

/// Where the second ear keeps how likely each sign is, in the very file that tools/get_voice.sh fetches.
const lettersAt = 18926565;

/// Lets the second ear write Hindi in Hindi letters only, or puts it back as Meta made it. It hears Hindi well, but writes it in Urdu letters by itself.
/// It touches nothing when the file is not the one we know.
void setLetters(String place, {required bool hindi, int at = lettersAt}) {
  final normal = File('$place/world-letters-normal.bin').readAsBytesSync(), own = File('$place/world-letters-hindi.bin').readAsBytesSync();
  final file = File('$place/world-ear.onnx').openSync(mode: FileMode.append);
  bool same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  try {
    if (normal.length != own.length || file.lengthSync() < at + normal.length) throw StateError('another ear');
    file.setPositionSync(at);
    final now = file.readSync(normal.length), wanted = hindi ? own : normal;
    if (same(now, wanted)) return;
    // The app may have been closed half way through. Then each number is still one of the two.
    for (var i = 0; i < now.length; i++) {
      if (now[i] != normal[i] && now[i] != own[i]) throw StateError('another ear');
    }
    file
      ..setPositionSync(at)
      ..writeFromSync(wanted)
      ..flushSync();
  } finally {
    file.closeSync();
  }
}

/// The second ear sometimes puts a space inside a Hindi word, before a sign that can't stand alone, or writes a whole vowel for such a sign.
String tidyHindi(String words) => words
    .replaceAll(RegExp(r'\s+(?=[\u0900-\u0903\u093a-\u094f])'), '')
    .replaceAllMapped(RegExp(r'([\u0915-\u0939])\u0910'), (m) => '${m[1]}\u0948');

/// True when Chinese is written the traditional way in this place.
bool writesTraditional(String tag) {
  final parts = tag.replaceAll('_', '-').split('-');
  return parts.first == 'zh' && !parts.contains('Hans') && parts.any(const {'Hant', 'TW', 'HK', 'MO'}.contains);
}

/// Simplified Chinese in traditional signs. The longest word in [list] comes first, because one sign can have several.
String toTraditional(String words, Map<String, String> list, int longest) {
  final out = StringBuffer();
  for (var i = 0; i < words.length;) {
    var size = min(longest, words.length - i);
    while (size > 1 && !list.containsKey(words.substring(i, i + size))) {
      size--;
    }
    final piece = words.substring(i, i + size);
    out.write(list[piece] ?? piece);
    i += size;
  }
  return '$out';
}

/// The words in tools/world/traditional.txt.
Map<String, String> traditionalWords(String text) => {
      for (final line in text.split('\n'))
        if (line.contains('\t')) line.substring(0, line.indexOf('\t')): line.substring(line.indexOf('\t') + 1).trim(),
    };

/// The parts of the ear and of the voice. tools/get_voice.sh puts them into assets/voice before a build.
const earParts = ['ear-encoder.ort', 'ear-decoder.ort', 'ear-tokens.txt'];
const voiceParts = ['voice-duration.onnx', 'voice-text.onnx', 'voice-estimator.onnx', 'voice-vocoder.onnx', 'voice-tts.json', 'voice-letters.bin', 'voice-styles.bin'];

/// How long each part of a spoken answer took, counted from the moment the user stopped speaking.
class TalkTimes {
  final _since = Stopwatch();
  Duration? words, answer, sound;

  /// The user stopped speaking [ago].
  void stopped([Duration ago = Duration.zero]) {
    _early = ago;
    words = answer = sound = _asked = null;
    _since
      ..reset()
      ..start();
  }

  Duration _early = Duration.zero;
  Duration get _now => _since.elapsed + _early;
  void gotWords() => words ??= _since.isRunning ? _now : null;
  void gotAnswer() => answer ??= words == null ? null : _now;

  /// The player was asked to play the first sentence. It needs a moment before anything can be heard.
  void askedToPlay() => _asked ??= words == null ? null : _now;
  Duration? _asked;

  /// The first sentence was heard to its end, and it is [long]. So this is when it really began.
  void gotSound([Duration long = Duration.zero]) {
    if (words == null || sound != null) return;
    final began = _now - long, asked = _asked;
    sound = asked != null && began < asked ? asked : began;
    _since.stop();
  }
}

/// How long a sound of our own plays. Null for a sound in another form, which does not say it so simply.
Duration? lengthOf(Uint8List wav) {
  if (wav.length < 44 || String.fromCharCodes(wav.take(4)) != 'RIFF') return null;
  final each = ByteData.sublistView(wav).getUint32(28, Endian.little);
  return each == 0 ? null : Duration(milliseconds: (wav.length - 44) * 1000 ~/ each);
}

final talkTimes = TalkTimes();

/// CollabRater's own ear and voice. Both run on the device. No sound and no words go to any company for this, and it works without internet.
class InsideVoice {
  InsideVoice({this.folder, this.library});

  /// Only for tests: where the parts already are, and where the engine is.
  final String? folder, library;
  Future<String?>? _place;
  Isolate? _worker;
  Future<SendPort>? _line;
  ReceivePort? _back;
  final _waiting = <int, Completer<Object?>>{};
  int _next = 0;
  Timer? _rest;

  /// The devices on which the app listens by itself. The others have a listener of their own.
  static final listens = Platform.isAndroid || Platform.isLinux;

  /// True when this copy of the app has a voice in it, and on Android the ear too. On Linux [hears] says whether the ear is there.
  Future<bool> get here async => await (_place ??= _unpack()) != null;

  /// The larger ears that are in this copy.
  final _ears = <String>{};
  static const _earParts = {'world': worldParts, 'bengali': bengaliParts};
  static String? _earFor(String language) => language == 'bn' ? 'bengali' : worldHears.contains(language) ? 'world' : null;
  bool hears(String language) => hearsInside.contains(language) ? _english : _ears.contains(_earFor(language));

  /// The English ear is in this copy. On Android it always is.
  bool _english = Platform.isAndroid;

  /// The extra voices that are in this copy.
  final _extra = <String>{};
  bool speaks(String language) => speaksInside.contains(language) || _extra.contains(language);

  /// A larger ear or an extra voice is only copied out when its language is used, so the others take no more room on the device.
  final _brought = <String, Future<bool>>{};
  Future<bool> _bring(String name, List<String>? parts) => _brought[name] ??= () async {
        if (parts == null || folder != null) return true;
        try {
          final to = await (_place ??= _unpack());
          final done = File('$to/done-$name');
          if (to == null) return _forget(name);
          if (await done.exists()) return true;
          final pack = _packOf(name);
          if (_web case final web? when _packs.contains(pack)) {
            if (!await _fromWeb(web, pack, to)) return _forget(name);
            await done.writeAsString('1');
            _have.add(name);
            return true;
          }
          final from = _packs.contains(pack) ? await _fetch(pack) : null;
          if (from == null && _packs.contains(pack)) return _forget(name);
          for (final p in parts) {
            if (from != null) {
              await File('$from/$p').copy('$to/$p');
              continue;
            }
            final data = await rootBundle.load('assets/voice/$p');
            await File('$to/$p').writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
          }
          await done.writeAsString('1');
          _have.add(name);
          if (from != null) await dropPack(pack);
          return true;
        } catch (_) {
          return _forget(name); // Perhaps the device was full. Next time it tries again.
        }
      }();
  bool _forget(String name) {
    _brought.remove(name)?.ignore();
    return false;
  }

  /// A store's copy has only the English ear and the shared voice in it. tools/make_packs.sh makes a pack of each other part.
  /// Google Play brings its own packs, and in every other store the app fetches them itself: [_web].
  /// A copy that was built without packs has all parts inside.
  WebPacks? _web;

  /// How many MB each of Google Play's packs is, so the app can ask first there too. (Carl, Dec 31, 2026: nothing comes without the user's yes.)
  final _playSize = <String, int>{};
  final _packs = <String>{}, _have = <String>{};
  static String _packOf(String name) => name.startsWith('ear-') ? name.replaceFirst('-', '_') : 'voice_$name';

  /// Google Play's list: the name of each pack and how many MB it is.
  static Map<String, int> playSizes(String list) => {
        for (final l in list.split('\n'))
          if (l.trim().split(' ') case [final name, final mb] when name.isNotEmpty) name: int.parse(mb),
      };

  /// How far the download is, in MB, for the screen. [failed] means that it stopped, and the user can try again.
  final getting = ValueNotifier<({int got, int all, bool failed})?>(null);

  Future<String?> _fetch(String pack) async {
    while (true) {
      final now = await packState(pack);
      if (now?.place != null) {
        getting.value = null;
        return now!.place;
      }
      getting.value = (got: now?.got ?? 0, all: now?.all ?? 0, failed: now == null);
      if (now == null) return null;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  Future<bool> _fromWeb(WebPacks web, String pack, String to) async {
    void tell(int got, int all, {bool failed = false}) => getting.value = (got: _mb(got), all: _mb(all), failed: failed);
    tell(0, web.sizeOf(pack));
    var here = false;
    try {
      here = await web.fetch(pack, to, tell);
    } on FileSystemException {
      // Perhaps the device was full.
    }
    if (here) {
      getting.value = null;
    } else {
      tell(0, web.sizeOf(pack), failed: true);
    }
    return here;
  }

  static int _mb(int bytes) => (bytes / 1000000).round();

  /// What this language needs besides what is in every copy. Only a device on which the app listens by itself fetches an ear.
  List<String> _needs(String language) => [
        if (listens && !hearsInside.contains(language) && _earFor(language) != null) 'ear-${_earFor(language)}',
        if (extraVoices.containsKey(language)) language,
      ];

  Iterable<String> _missing(String language) => _needs(language).where((n) => _packs.contains(_packOf(n)) && !_have.contains(n));

  /// False while a voice or an ear for this language still has to come.
  bool ready(String language) => _missing(language).isEmpty;

  /// False while the voice itself is missing. The voice that 28 languages share is in every copy, so it speaks before the ear is there.
  bool canSpeak(String language) => !_missing(language).contains(language);

  /// False while the ear is missing. Without the voice, the device's own reads.
  bool canHear(String language) => !_missing(language).any((n) => n.startsWith('ear-'));

  /// How many MB still have to come for this language, from Google Play or from our own address, so the app can ask first.
  /// 0 when it is all here and there is nothing to ask.
  Future<int> toFetch(String language) async {
    if (!await here) return 0;
    final web = _web, missing = [for (final n in _missing(language)) _packOf(n)];
    if (web == null) return [for (final p in missing) _playSize[p] ?? 1].fold<int>(0, (a, b) => a + b);
    return _mb([for (final p in missing) web.sizeOf(p)].fold(0, (a, b) => a + b));
  }

  /// True when the user said yes to this language before, and the app was closed in the middle.
  Future<bool> begun(String language) async {
    final to = await (_place ??= _unpack());
    return to != null && VoiceYes(to, language).said;
  }

  /// Fetches them, one after the other. The user has said yes first, in every store.
  Future<void> get(String language) async {
    final to = await (_place ??= _unpack());
    if (to == null || ready(language)) return;
    final yes = VoiceYes(to, language);
    try {
      await yes.say();
    } on FileSystemException {
      // Perhaps the device is full. Then it asks again next time.
    }
    if (await _bringEar(language)) await _bringVoice(language);
    try {
      if (ready(language)) await yes.forget();
    } on FileSystemException {
      // It is all here, so the note changes nothing.
    }
  }

  Future<bool> _bringVoice(String language) => _bring(language, extraVoices[language]);
  Future<bool> _bringEar(String language) {
    final ear = hearsInside.contains(language) ? null : _earFor(language);
    return _bring('ear-$ear', _earParts[ear]);
  }

  /// The engine reads files, so the parts are copied out of the app once.
  Future<String?> _unpack() async {
    if (folder != null) {
      _english = earParts.every((p) => File('$folder/$p').existsSync());
      _ears.addAll([for (final e in _earParts.entries) if (e.value.every((p) => File('$folder/$p').existsSync())) e.key]);
      _extra.addAll([for (final v in extraVoices.entries) if (v.value.every((p) => File('$folder/$p').existsSync())) v.key]);
      return folder;
    }
    try {
      final inside = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().toSet();
      // Only where the app listens by itself is there an ear in the copy. A copy for Linux that was made without one still speaks.
      _english = listens && earParts.every((p) => inside.contains('assets/voice/$p'));
      final all = [if (Platform.isAndroid || _english) ...earParts, ...voiceParts];
      if (!all.every((p) => inside.contains('assets/voice/$p'))) return null;
      final home = (await getApplicationSupportDirectory()).path;
      // The number goes up when a part changes. Otherwise a device that has the app would keep the old ear.
      final to = Directory('$home/voice-2'), old = Directory('$home/voice-1');
      if (await old.exists()) await old.delete(recursive: true);
      final done = File('${to.path}/done');
      // Also when an older copy without the ear has been here.
      if (!await done.exists() || !all.every((p) => File('${to.path}/$p').existsSync())) {
        await to.create(recursive: true);
        for (final p in all) {
          final data = await rootBundle.load('assets/voice/$p');
          await File('${to.path}/$p').writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
        }
        await done.writeAsString('1');
      }
      _extra.addAll([for (final v in extraVoices.entries) if (v.value.every((p) => inside.contains('assets/voice/$p'))) v.key]);
      _ears.addAll([for (final e in _earParts.entries) if (e.value.every((p) => inside.contains('assets/voice/$p'))) e.key]);
      if (inside.contains('assets/voice/packs.txt')) {
        final list = await rootBundle.loadString('assets/voice/packs.txt');
        _web = WebPacks.read(list);
        if (_web == null) _playSize.addAll(playSizes(list));
        _packs.addAll(_web?.names ?? _playSize.keys);
        _ears.addAll(_earParts.keys.where((e) => _packs.contains('ear_$e')));
        _extra.addAll(extraVoices.keys.where((v) => _packs.contains('voice_$v')));
        _have.addAll([for (final n in [for (final e in _earParts.keys) 'ear-$e', ...extraVoices.keys]) if (File('${to.path}/done-$n').existsSync()) n]);
      }
      return to.path;
    } catch (_) {
      _place = null; // Perhaps the device was full. Next time it tries again.
      return null;
    }
  }

  Future<SendPort> _start() async {
    final place = await (_place ??= _unpack());
    if (place == null) throw StateError('no voice in this copy');
    final back = _back = ReceivePort(), ready = Completer<SendPort>();
    back.listen((m) {
      if (m is SendPort) return ready.complete(m);
      if (m is! List || m.length != 2) return;
      if (m[0] is int) return _waiting.remove(m[0])?.complete(m[1]);
      // The engine broke down. Nobody may wait for it for ever.
      _end();
      if (!ready.isCompleted) ready.completeError(StateError('engine'));
    });
    _worker = await Isolate.spawn(_work, (back.sendPort, place, library), onError: back.sendPort);
    return ready.future;
  }

  void _end() {
    _rest?.cancel();
    _worker?.kill(priority: Isolate.immediate);
    _back?.close();
    _worker = null;
    _line = null;
    _back = null;
    for (final w in _waiting.values) {
      w.complete(null);
    }
    _waiting.clear();
  }

  Future<Object?> _ask(List<Object?> job) async {
    _rest?.cancel();
    try {
      final line = await (_line ??= _start());
      final id = _next++;
      final answer = _waiting[id] = Completer<Object?>();
      line.send([id, ...job]);
      return await answer.future;
    } catch (_) {
      _line = null;
      return null;
    } finally {
      // The engine takes a few hundred megabytes of memory. After ten quiet minutes it gives them back.
      _rest?.cancel();
      _rest = Timer(const Duration(minutes: 10), () {
        if (_waiting.isEmpty) _end();
      });
    }
  }

  /// Wakes the ear and the voice while the user is still speaking, so nobody waits for them later.
  void wake(String language, {required bool voice}) {
    // It never starts a download by itself.
    if (!ready(language)) return;
    if (hears(language)) unawaited(_bringEar(language).then((here) => here ? _ask(['wake ear', language]) : null));
    if (voice && speaks(language)) {
      unawaited(_bringVoice(language).then((here) => here ? _ask(['wake voice', language]) : null));
    }
  }

  /// The words in a recording from the app's own microphone, or null when the ear failed. The [language] may name a place too, such as zh-TW.
  Future<String?> words(Uint8List wav, {String language = 'en'}) async {
    final code = language.split(RegExp('[-_]')).first;
    if (!await here || !hears(code) || !ready(code) || !await _bringEar(code)) return null;
    return await _ask(['hear', wav, code, writesTraditional(language)]) as String?;
  }

  /// Only already installed recognition; never fetch a pack or use a provider.
  Future<String?> wordsLocal(Uint8List wav, {String language = 'en'}) async {
    final code = language.split(RegExp('[-_]')).first;
    final to = await (_place ??= _unpack());
    if (to == null || !hears(code) || !canHear(code)) return null;
    final ear = _earFor(code);
    final parts = hearsInside.contains(code) ? earParts : _earParts[ear];
    if (parts == null) return null;
    if (!hearsInside.contains(code) && folder == null && !_packs.contains(_packOf('ear-$ear'))) {
      // Only bundled assets, never a remote pack.
      if (!await _bringEar(code)) return null;
    }
    if (!parts.every((p) => File('$to/$p').existsSync())) return null;
    return await _ask(['hear', wav, code, writesTraditional(language)]) as String?;
  }

  /// The sound of these words as a wav file, or null when the voice failed. Every AI at the table has its own voice.
  /// With [speed] it speaks faster or slower by itself, so the voice stays as high as it is.
  Future<Uint8List?> say(String text, String language, int who, {double speed = 1}) async =>
      // While the voice is still being downloaded, the device's own reads.
      canSpeak(language) && await _bringVoice(language) ? await _ask(['say', text, language, who, speed.clamp(.5, 2.0)]) as Uint8List? : null;

  /// Help may use the shared/bundled voice or a pack already present on disk.
  /// Never starts a pack download, even when its previous completion marker is stale.
  Future<Uint8List?> sayLocal(String text, String language, int who, {double speed = 1}) async {
    final to = await (_place ??= _unpack());
    if (to == null || !speaks(language) || !canSpeak(language)) return null;
    final parts = extraVoices[language];
    if (parts != null) {
      if (folder == null && !_packs.contains(_packOf(language))) {
        // This route copies bundled assets only, never a remote pack.
        if (!await _bringVoice(language)) return null;
      }
      if (!parts.every((p) => File('$to/$p').existsSync())) return null;
    }
    return await _ask(['say', text, language, who, speed.clamp(.5, 2.0)]) as Uint8List?;
  }

  void close() => _end();
}

/// The app has one ear and one voice.
/// Only a test ever puts another one here.
InsideVoice insideVoice = InsideVoice();

/// The sound in a wav file that Ear.kt made: 16,000 numbers a second, after 44 letters of heading.
Float32List soundOf(Uint8List wav) {
  final data = ByteData.sublistView(wav);
  return Float32List.fromList([for (var i = 44; i + 1 < wav.length; i += 2) data.getInt16(i, Endian.little) / 32768]);
}

/// One of the extra voices is very quiet. This makes them all as loud as the first one.
Float32List asLoud(Float32List sound) {
  var top = 0.0;
  for (final x in sound) {
    if (x.abs() > top) top = x.abs();
  }
  if (top < .01) return sound;
  return Float32List.fromList([for (final x in sound) x * .8 / top]);
}

Uint8List wavOf(Float32List sound, int rate) {
  final size = sound.length * 2;
  final out = ByteData(44 + size);
  void word(int at, String s) {
    for (var i = 0; i < 4; i++) {
      out.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  word(0, 'RIFF');
  out.setUint32(4, 36 + size, Endian.little);
  word(8, 'WAVE');
  word(12, 'fmt ');
  out
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  word(36, 'data');
  out.setUint32(40, size, Endian.little);
  for (var i = 0; i < sound.length; i++) {
    out.setInt16(44 + i * 2, (sound[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Works apart from the screen, so nothing freezes while it listens or speaks.
void _work((SendPort, String, String?) from) {
  final (back, place, library) = from;
  sherpa.initBindings(library);
  final threads = (Platform.numberOfProcessors / 2).floor().clamp(1, 4);
  sherpa.OfflineRecognizer? ear;
  sherpa.OfflineTts? voice;
  sherpa.OnlineRecognizer? bengali;
  String? listens;
  Map<String, String>? traditional;
  var longest = 1;
  // Only one ear at a time, so a small phone keeps its memory.
  void wakeEar(String language) {
    final wanted = hearsInside.contains(language) ? 'english' : language == 'bn' || language == 'hi' ? language : 'world';
    if (listens == wanted) return;
    listens = null;
    ear?.free();
    ear = null;
    bengali?.free();
    bengali = null;
    switch (wanted) {
      case 'english':
        ear = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
          model: sherpa.OfflineModelConfig(
            moonshine: sherpa.OfflineMoonshineModelConfig(encoder: '$place/ear-encoder.ort', mergedDecoder: '$place/ear-decoder.ort'),
            tokens: '$place/ear-tokens.txt',
            numThreads: threads,
            debug: false,
          ),
        ));
      case 'bn':
        bengali = sherpa.OnlineRecognizer(sherpa.OnlineRecognizerConfig(
          // Bengali's streaming transducer is prone to committing too early
          // to a syllable. Keep several hypotheses instead of greedy decoding.
          // Applies equally to bn, bn-BD and bn-IN; no word substitutions,
          // model downloads or provider calls. Bound the beam for mobile CPUs.
          decodingMethod: 'modified_beam_search',
          maxActivePaths: 4,
          model: sherpa.OnlineModelConfig(
            transducer: sherpa.OnlineTransducerModelConfig(
              encoder: '$place/bengali-ear-encoder.onnx',
              decoder: '$place/bengali-ear-decoder.onnx',
              joiner: '$place/bengali-ear-joiner.onnx',
            ),
            tokens: '$place/bengali-ear-tokens.txt',
            numThreads: threads,
            debug: false,
          ),
        ));
      default:
        setLetters(place, hindi: wanted == 'hi');
        ear = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
          model: sherpa.OfflineModelConfig(
            omnilingual: sherpa.OfflineOmnilingualAsrCtcModelConfig(model: '$place/world-ear.onnx'),
            tokens: '$place/world-tokens.txt',
            numThreads: threads,
            debug: false,
          ),
        ));
    }
    listens = wanted;
  }

  /// The Bengali ear hears bit by bit. A little silence at the end makes it finish the last word.
  String inBengali(Float32List sound) {
    final it = bengali!, stream = it.createStream();
    try {
      stream
        ..acceptWaveform(samples: sound, sampleRate: 16000)
        ..acceptWaveform(samples: Float32List(12800), sampleRate: 16000)
        ..inputFinished();
      while (it.isReady(stream)) {
        it.decode(stream);
      }
      return it.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }

  String? spoken;
  // Only one voice at a time as well.
  sherpa.OfflineTts theVoice(String language) {
    final own = extraVoices.containsKey(language) ? language : '';
    if (voice != null && spoken == own) return voice!;
    voice?.free();
    voice = null;
    spoken = own;
    if (own.isNotEmpty) {
      return voice = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(
            model: '$place/voice-$own.onnx',
            tokens: '$place/voice-$own-tokens.txt',
            lexicon: own == 'zh' ? '$place/voice-zh-words.txt' : '',
          ),
          numThreads: threads,
          debug: false,
        ),
        ruleFsts: own == 'zh' ? '$place/voice-zh-dates.fst,$place/voice-zh-numbers.fst' : '',
      ));
    }
    return voice = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          supertonic: sherpa.OfflineTtsSupertonicModelConfig(
            durationPredictor: '$place/voice-duration.onnx',
            textEncoder: '$place/voice-text.onnx',
            vectorEstimator: '$place/voice-estimator.onnx',
            vocoder: '$place/voice-vocoder.onnx',
            ttsJson: '$place/voice-tts.json',
            unicodeIndexer: '$place/voice-letters.bin',
            voiceStyle: '$place/voice-styles.bin',
          ),
          numThreads: threads,
          debug: false,
        ),
      ));
  }
  final jobs = ReceivePort();
  back.send(jobs.sendPort);
  jobs.listen((m) {
    final job = m as List;
    Object? done;
    try {
      switch (job[1]) {
        case 'wake ear':
          wakeEar(job[2] as String);
        case 'wake voice':
          theVoice(job[2] as String);
        case 'hear':
          final sound = soundOf(job[2] as Uint8List);
          wakeEar(job[3] as String);
          if (job[3] == 'bn') {
            done = inBengali(sound);
            break;
          }
          final it = ear!;
          // The second ear takes 40 seconds at most, so a long speech goes in pieces.
          final most = hearsInside.contains(job[3]) ? sound.length : 16000 * 35;
          final words = <String>[];
          for (var from = 0; from < sound.length; from += most) {
            final stream = it.createStream();
            try {
              stream.acceptWaveform(samples: Float32List.sublistView(sound, from, min(sound.length, from + most)), sampleRate: 16000);
              it.decode(stream);
              words.add(it.getResult(stream).text.trim());
            } finally {
              stream.free();
            }
          }
          var said = words.join(' ').trim();
          if (job[3] == 'hi') said = tidyHindi(said);
          if (job[4] as bool) {
            final list = traditional ??= traditionalWords(File('$place/world-traditional.txt').readAsStringSync());
            if (longest == 1) longest = list.keys.fold(1, (most, w) => max(most, w.length));
            said = toTraditional(said, list, longest);
          }
          done = said;
        case 'say':
          final language = job[3] as String, speed = job[5] as double, tts = theVoice(language);
          final one = extraVoices.containsKey(language);
          final made = tts.generateWithConfig(
            // The extra voices know the straight apostrophe only.
            text: one ? (job[2] as String).replaceAll('\u2019', "'") : job[2] as String,
            config: one
                ? sherpa.OfflineTtsGenerationConfig(sid: 0, speed: speed)
                : sherpa.OfflineTtsGenerationConfig(sid: (job[4] as int) % min(10, tts.numSpeakers), numSteps: 5, speed: 1.05 * speed, extra: {'lang': language}),
          );
          if (made.samples.isNotEmpty) done = wavOf(one ? asLoud(made.samples) : made.samples, made.sampleRate);
      }
    } catch (_) {
      done = null;
    }
    back.send([job[0], done]);
  });
}
