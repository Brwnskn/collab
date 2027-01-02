import 'dart:ffi';
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui';

import 'package:flutter/foundation.dart' show Uint8List, ValueNotifier;
import 'package:flutter_tts/flutter_tts.dart';

import 'linux.dart';
import 'device.dart' show onPhone;
import 'voice.dart' show lengthOf, talkTimes;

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

/// An answer the way it should sound, in pieces a voice can take. Marks for bold, lists, tables and code are not read out,
/// and a link is read by its name. Android refuses anything over 4,000 letters at once, and then says nothing at all.
List<String> spokenParts(String text, {int most = 800}) {
  final plain = text
      .replaceAll(RegExp(r'```[\s\S]*?(```|$)'), ' ')
      .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
      .replaceAll(RegExp(r'https?://\S+'), ' ')
      .replaceAll(RegExp(r'^\s*\|?[\s:|-]*-{3}[\s:|-]*$', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*(#{1,6}|>|[-*+])\s+', multiLine: true), '')
      .replaceAll(RegExp(r'\*\*|__|`|(?<!\w)[*_](?=\S)|(?<=\S)[*_](?!\w)'), '')
      .replaceAll('|', ', ')
      .replaceAll(RegExp(r'[ \t]+'), ' ');
  final parts = <String>[];
  var now = '';
  void put(String s) {
    if (now.isNotEmpty && now.length + s.length > most) {
      parts.add(now.trim());
      now = '';
    }
    now += s;
  }

  for (final m in RegExp(r'[^.!?。！？।\n]*(?:[.!?。！？।\n]+\s*|$)').allMatches(plain)) {
    var s = m[0]!;
    while (s.length > most) {
      // Never between the two halves of one letter, and at a space where there is one.
      var cut = s.lastIndexOf(' ', most);
      if (cut <= 0) cut = (s.codeUnitAt(most - 1) & 0xFC00) == 0xD800 ? most - 1 : most;
      put(s.substring(0, cut));
      s = s.substring(cut);
    }
    put(s);
  }
  parts.add(now.trim());
  return [for (final p in parts) if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(p)) p];
}

/// A spoken conversation: listen, send, read the answers aloud, and listen again.
/// It ends when the user says nothing, when nothing comes back to read, or when [going] turns false.
/// With [cutIn] true the user spoke before the answers were there, so the talk goes on without them.
Future<void> converse<M>({
  required bool Function() going,
  required Future<String?> Function() listen,
  required Future<List<M>> Function(String words) ask,
  required Future<void> Function(List<M> answers) read,
  bool Function()? cutIn,
}) async {
  while (going()) {
    final words = (await listen())?.trim() ?? '';
    if (words.isEmpty || !going()) return;
    final answers = await ask(words);
    if (!going() || (answers.isEmpty && !(cutIn?.call() ?? false))) return;
    await read(answers);
  }
}

/// The first whole sentence of an answer that is still being written, or null while there is none.
/// It is always the beginning of the answer, so the rest can follow it.
String? firstSentence(String written) {
  final text = written.trimLeft();
  if (text.contains('```') || text.contains('|')) return null;
  for (final m in RegExp(r'[.!?\u061f]["”»’)]*\s|[。！？।]["”」』)]*').allMatches(text)) {
    if (m.start < 12) continue; // "Sure. "
    // "I would ask Dr. Smith": a point after a short word with a capital is no end. A name there only means one sentence more.
    if (m[0]!.startsWith('.') && RegExp(r'(^|[\s(])(\p{Lu}\p{L}{0,3}|\p{L}\.\s?\p{L}|bzw|ca|vs|etc|no|nr)$', unicode: true).hasMatch(text.substring(0, m.start))) continue;
    final first = text.substring(0, m.end).trim();
    return first.contains('[[') || first.length > 220 ? null : first;
  }
  return null;
}

/// A synthesizer and player. Help receives a local-only instance separately from ordinary AI voices.
typedef SpeechVoice = ({Future<Uint8List?> Function(String text, int who) make, Future<bool> Function(Uint8List sound, double speed) play, Future<void> Function() stop});

enum HelpSpeechResult { completed, unavailable, cancelled }

/// Android exposes whether each installed voice requires the network. Unknown is not offline.
/// Never ask the device to choose another voice when no verified offline voice fits.
Map<String, String>? offlineHelpVoice(List<Map<String, String>> all, Locale locale) {
  final local = all.where((v) {
    final network = (v['network_required'] ?? '').trim().toLowerCase();
    final features = (v['features'] ?? '').toLowerCase();
    return (network == '0' || network == 'false') && !features.contains('notinstalled');
  }).toList();
  final matching = nearVoices(local, locale);
  return matching.firstOrNull;
}

/// Reads replies aloud with the device's own voices, one for each AI.
class Speech {
  Speech([this._tts]);
  FlutterTts? _tts;
  /// Every voice on the device, and the ones that fit the app's language.
  List<Map<String, String>> _all = [];
  List<Map<String, String>> _voices = [];
  bool _stopped = false;
  int _reading = 0;

  /// CollabRater's own voice, where there is one: it makes the sound for some words and for the AI at that place, and plays it.
  SpeechVoice? own;
  SpeechVoice? _activeHelpVoice;

  /// Sound that is made before it may be played, by its words and its voice.
  final _ready = <(String, int), Future<Uint8List?>>{};

  /// Makes the beginning of these words now, so it can start at once when they may be heard. It plays nothing.
  void prepare(String text, int at) {
    final voice = own, part = pieces(text).firstOrNull;
    if (voice == null || part == null) return;
    _ready.putIfAbsent((part, at), () => voice.make(part, at)..ignore());
  }

  /// A short "Hmm" while the answer is on its way. What is read next waits for its end.
  Future<void>? _filling;
  Future<void> fill(String ai, Uint8List sound, double speed) {
    final voice = own, mine = _reading;
    if (voice == null) return Future.value();
    return _filling = () async {
      _says(ai);
      try {
        await voice.play(sound, speed).timeout(const Duration(seconds: 3), onTimeout: () => false);
      } catch (_) {
        // The answer matters, not this.
      }
      if (mine == _reading && speaking.value == ai) speaking.value = null;
    }();
  }

  /// Who is speaking right now: an AI's id, 'user' while the microphone listens, or null.
  final speaking = ValueNotifier<String?>(null);

  /// For the talk: an AI starts to speak, some words were played to their end, and the voice is quiet again.
  void Function(String ai)? onStart;
  void Function(String words)? onPlayed;
  void Function()? onQuiet;

  void _says(String ai) {
    if (speaking.value == ai) return;
    speaking.value = ai;
    onStart?.call(ai);
  }

  bool get works => _tts != null || own != null;

  /// True where the app itself can hear the user. Only Linux needs to know, because it has no speech recognition of its own.
  bool Function() hearsHere = () => false;
  bool get canTalk => talkForTests || (Platform.isLinux ? hearsHere() : works);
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
    if (_tts != null) return;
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
      // Otherwise an iPhone with its silent switch on reads without a sound.
      if (Platform.isIOS) await tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, const []);
      _tts = tts;
    } catch (_) {
      _tts = null; // No speech on this computer. Everything else still works.
    }
  }

  /// Gives each AI its own voice. With too few voices, pitch keeps them apart.
  Future<void> read(List<({String ai, String text})> lines, {required List<String> team, required Map<String, String> chosen, required double speed}) async {
    final tts = _tts;
    if (tts == null && own == null) return;
    final mine = ++_reading;
    final filling = _filling;
    _filling = null;
    if (filling != null) {
      await filling;
      if (mine != _reading) return;
    }
    _stopped = true;
    await _stopPlayback();
    // Stop may have been pressed while the sound was still ending.
    if (mine != _reading) return;
    _stopped = false;
    try {
    for (final line in lines) {
      if (_stopped || mine != _reading) return;
      // Every AI at the table gets the next voice, as far as the device has them.
      final at = max(0, team.indexOf(line.ai));
      // A voice the user picked in Settings is one of the device's, so that one is used.
      final from = chosen[line.ai] == null ? await _readOwn(line.ai, line.text, at, speed, mine) : 0;
      if (from < 0 || tts == null) continue;
      final name = chosen[line.ai];
      final voice = _voices.where((v) => v['name'] == name).firstOrNull ?? (_voices.isEmpty ? null : _voices[at % _voices.length]);
      if (voice != null) {
        await tts.setVoice({'name': voice['name']!, 'locale': voice['locale']!});
      } else if (_locale != null && !Platform.isLinux) {
        // The list has no voice for this language, but the device may still be able to speak it.
        await tts.setLanguage(speechTag(_locale!, PlatformDispatcher.instance.locale));
      }
      final shared = _voices.length < team.length && name == null;
      await tts.setPitch(shared ? const [1.0, 1.35, 0.7, 1.2, 0.85][at % 5] : 1.0);
      await tts.setSpeechRate((0.5 * speed).clamp(0.1, 1.0));
      for (final part in from == 0 ? spokenParts(line.text) : pieces(line.text).skip(from)) {
        if (_stopped || mine != _reading) return;
        _says(line.ai);
        // A voice that never says it is done must not hold up the rest, or a talk. Slow voices say about 5 letters a second.
        await tts.speak(part).timeout(Duration(seconds: 20 + (part.length / 5 / speed.clamp(0.25, 2.0)).ceil()), onTimeout: () => tts.stop());
        if (!_stopped && mine == _reading) onPlayed?.call(part);
      }
    }
    } catch (_) {
      // A voice that fails is no reason to lose the answer, which is on the screen.
    } finally {
      if (mine == _reading) {
        if (speaking.value != 'user') speaking.value = null;
        onQuiet?.call();
      }
    }
  }

  /// Reads Help with an explicitly local synthesizer. Never uses [own], the prepared
  /// AI audio cache, a provider key, or an unverified system voice. Only Android
  /// advertises the offline status of installed device voices in this app.
  Future<HelpSpeechResult> readHelp(String who, String text, Locale locale, {required double speed, SpeechVoice? localVoice}) async {
    final mine = ++_reading;
    _filling = null;
    _ready.clear();
    _stopped = true;
    await _stopPlayback();
    bool current() => mine == _reading;
    if (!current()) return HelpSpeechResult.cancelled;
    _stopped = false;
    _activeHelpVoice = localVoice;
    final tts = _tts;
    final deviceVoice = Platform.isAndroid ? offlineHelpVoice(_all, locale) : null;
    var deviceSelected = false;
    bool ok(dynamic result) => result == 1 || result == true;
    try {
      final parts = pieces(text);
      if (parts.isEmpty) return HelpSpeechResult.unavailable;
      _says(who);
      // The next piece is made while this one plays, so there is no gap between sentences.
      Future<Uint8List?>? next;
      for (final (i, part) in parts.indexed) {
        if (!current()) return HelpSpeechResult.cancelled;
        var played = false;
        if (localVoice != null) {
          try {
            final making = next ?? localVoice.make(part, 0);
            next = null;
            final sound = await making;
            if (!current()) return HelpSpeechResult.cancelled;
            if (sound != null && i + 1 < parts.length) next = localVoice.make(parts[i + 1], 0)..ignore();
            if (sound != null) played = await localVoice.play(sound, speed);
          } catch (_) {
            // Try only an explicitly offline device voice, never an AI provider.
          }
        }
        if (!current()) return HelpSpeechResult.cancelled;
        if (played) continue;
        if (tts == null || deviceVoice == null) return HelpSpeechResult.unavailable;
        if (!deviceSelected) {
          if (!ok(await tts.setVoice({'name': deviceVoice['name']!, 'locale': deviceVoice['locale']!}))) {
            return HelpSpeechResult.unavailable;
          }
          if (!current()) return HelpSpeechResult.cancelled;
          await tts.setPitch(1.0);
          if (!current()) return HelpSpeechResult.cancelled;
          await tts.setSpeechRate((0.5 * speed).clamp(0.1, 1.0));
          if (!current()) return HelpSpeechResult.cancelled;
          deviceSelected = true;
        }
        final result = await tts.speak(part).timeout(
          Duration(seconds: 20 + (part.length / 5 / speed.clamp(0.25, 2.0)).ceil()),
          onTimeout: () async { await tts.stop(); return 0; },
        );
        if (!current()) return HelpSpeechResult.cancelled;
        if (!ok(result)) return HelpSpeechResult.unavailable;
      }
      return HelpSpeechResult.completed;
    } catch (_) {
      return current() ? HelpSpeechResult.unavailable : HelpSpeechResult.cancelled;
    } finally {
      if (current()) {
        _activeHelpVoice = null;
        if (speaking.value == who) speaking.value = null;
      }
    }
  }

  /// Short pieces, so the first words come soon.
  static const _short = 220;

  /// The first sentence goes on its own, because a short piece is ready sooner. The others are made while it plays.
  static List<String> pieces(String text) {
    final parts = spokenParts(text, most: _short);
    if (parts.isEmpty) return parts;
    final end = RegExp(r'[.!?]\s+|[。！？।]\s*').firstMatch(parts.first);
    if (end == null || end.start < 12 || end.end >= parts.first.length) return parts;
    return [parts.first.substring(0, end.end).trim(), parts.first.substring(end.end).trim(), ...parts.skip(1)];
  }

  /// Reads with CollabRater's own voice. The next piece is made while this one plays.
  /// Returns -1 when all of it was read, or how many pieces were, so the device's voice can read the rest.
  Future<int> _readOwn(String ai, String text, int at, double speed, int mine) async {
    final voice = own;
    if (voice == null) return 0;
    final parts = pieces(text);
    Future<Uint8List?> make(String part) => _ready.remove((part, at)) ?? voice.make(part, at);
    Future<Uint8List?>? next;
    for (var i = 0; i < parts.length; i++) {
      final sound = await (next ?? make(parts[i]));
      if (_stopped || mine != _reading) return -1;
      if (sound == null) return i;
      next = i + 1 < parts.length ? make(parts[i + 1]) : null;
      _says(ai);
      talkTimes.askedToPlay();
      if (!await voice.play(sound, speed)) return _stopped || mine != _reading ? -1 : i;
      // Only a phone's player changes the speed. On a computer the sound was already made that way.
      if (!_stopped && mine == _reading) talkTimes.gotSound((lengthOf(sound) ?? Duration.zero) * (onPhone ? 1 / speed : 1));
      onPlayed?.call(parts[i]);
    }
    return -1;
  }

  Future<void> stop() async {
    _reading++;
    _stopped = true;
    _ready.clear();
    onQuiet?.call();
    await _stopPlayback();
  }

  Future<void> _stopPlayback() async {
    final help = _activeHelpVoice;
    _activeHelpVoice = null;
    if (help != null) {
      try {
        await help.stop();
      } catch (_) {}
    }
    try {
      await own?.stop();
    } catch (_) {}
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
