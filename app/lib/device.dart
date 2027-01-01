import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'linux.dart';
import 'desktop_voice.dart';
import 'ui.dart' show folderFor, savedPlace;
import 'windows_id.dart';

const _device = MethodChannel('collabrater/device');

/// True on phones and tablets that run Android, iPhones and iPads.
bool get onPhone => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

String get deviceName => switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'Windows',
      TargetPlatform.android => 'Android',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.iOS => 'iPhone or iPad',
      TargetPlatform.fuchsia => 'Unknown device',
    };

/// The phone's own window for choosing where a file goes. Returns false if the user backs out.
Future<bool> saveOnPhone(String name, Uint8List bytes) async {
  // On Android that window has a Save button at the bottom, where an open keyboard gets in the way.
  await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  return await _device.invokeMethod<bool>('save', {'name': name, 'bytes': bytes}) ?? false;
}

/// Records one thing the user says, on Android and Linux, and returns the sound as a wav file, or null if nothing was said. No window opens.
/// It is never written to the device. Throws a [PlatformException] when the microphone is not allowed or not there.
/// With [over] it listens while an AI speaks, and [whenCutIn] is told the moment the user does too.
/// It gives null at once on a device without an echo filter.
/// Not every Linux computer has such a filter, so there the user cuts in with a tap.
Future<Uint8List?> hearHere({bool over = false, bool talk = false}) async => Platform.isLinux
    ? (over ? null : await _linuxMicrophone.hear(talk: talk))
    : await _device.invokeMethod<Uint8List>('hear', {'over': over, 'talk': talk});
final _linuxMicrophone = LinuxMicrophone();

/// A voice or an ear that Google Play keeps for us: its folder when it is here, or how many MB of it are. Null when it can't be had.
Future<({String? place, int got, int all})?> packState(String name) async {
  try {
    final now = await _device.invokeMapMethod<String, Object?>('pack', {'name': name});
    if (now == null || now['failed'] == true) return null;
    int mb(String key) => ((now[key] as int? ?? 0) / 1000000).round();
    return (place: now['place'] as String?, got: mb('got'), all: mb('all'));
  } catch (_) {
    return null;
  }
}

Future<void> dropPack(String name) async {
  try {
    await _device.invokeMethod<void>('dropPack', {'name': name});
  } catch (_) {
    // Then it only takes more room.
  }
}

void whenCutIn(void Function()? told) => _device.setMethodCallHandler(told == null
    ? null
    : (call) async {
        if (call.method == 'cutIn') told();
      });

/// Listens until the user has finished one thing, with the device's own speech recognition. No window opens.
/// Returns the words, or null if nothing was said. Throws a [PlatformException] when the device can't listen:
/// 'none' where Android has nothing for that, such as on some Fire tablets, and anything else when listening is not allowed or not ready.
Future<String?> listenHere(String language) => _device.invokeMethod<String>('listen', {'language': language});

/// Lets go of the microphone at once.
Future<void> stopListening() async {
  if (Platform.isLinux) _linuxMicrophone.stop();
  if (!const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS, TargetPlatform.windows}.contains(defaultTargetPlatform)) return;
  try {
    await _device.invokeMethod<void>('stopListening');
  } catch (_) {
    // It was not listening.
  }
}

/// Ends the listening, and still gives back what was said until now.
Future<void> finishListening() async {
  if (Platform.isLinux && _linuxMicrophone.finish()) return;
  try {
    await _device.invokeMethod<void>('finishListening');
  } catch (_) {
    await stopListening();
  }
}

/// The Microsoft Store, on Windows. See platform/windows/windows_help.h.
Future<String?> microsoftStore(String what, Map<String, String> about) => _device.invokeMethod<String>(what, about);

/// A number that belongs to this one device. On phones the system gives it to this app; on a
/// computer it is the computer's own. It is different on every other device. It stays the same after installing
/// the app again, except on an iPhone or iPad, where deleting the app gives a new number.
Future<String> phoneId() async {
  final id = Platform.isWindows
      ? windowsId()
      : Platform.isLinux
          ? await linuxId()
          : await _device.invokeMethod<String>('id');
  if (id == null || id.isEmpty) throw PlatformException(code: 'no_id');
  return id;
}

Future<void> finishedSound() async {
  if (!Platform.isAndroid) return SystemSound.play(SystemSoundType.alert);
  try {
    await _device.invokeMethod<void>('sound');
  } on PlatformException {
    // No sound is fine.
  }
}

// --- Sound and video. Android does this work itself. ---

/// Whether the mixer and the sound and video editors work here.
bool get mediaWorks => Platform.isAndroid;

/// Android's own window for choosing one sound or video. [type] is "audio/*" or "video/*".
Future<({String path, String name})?> openMedia(String type) async {
  final found = await _device.invokeMapMethod<String, String>('openMedia', {'type': type});
  return found == null ? null : (path: found['path']!, name: found['name']!);
}

/// Writes the plain samples of a sound into [out].
Future<({int rate, int channels})> decodeSound(String path, String out) async {
  final found = (await _device.invokeMapMethod<String, int>('decode', {'path': path, 'out': out}))!;
  return (rate: found['rate']!, channels: found['channels']!);
}

Future<int> mediaLength(String path) async => await _device.invokeMethod<int>('length', {'path': path}) ?? 0;
Future<Uint8List?> videoFrame(String path, int ms) => _device.invokeMethod<Uint8List>('frame', {'path': path, 'ms': ms});
Future<void> cutVideo(String path, String out, int from, int to, {required bool sound}) =>
    _device.invokeMethod<void>('cut', {'path': path, 'out': out, 'from': from, 'to': to, 'sound': sound});
Future<bool> playMedia(String path) async => await _device.invokeMethod<bool>('play', {'path': path}) ?? false;
/// Plays a locally synthesized answer and returns when it finishes.
final _desktopVoice = DesktopVoicePlayer();
Future<bool> speakSound(Uint8List bytes, double speed) async {
  if (Platform.isWindows || Platform.isLinux) return _desktopVoice.play(bytes);
  try {
    return await _device.invokeMethod<bool>('speakSound', {'bytes': bytes, 'speed': speed}) ?? false;
  } catch (_) {
    return false;
  }
}
Future<void> stopPlaying() async {
  if (Platform.isWindows || Platform.isLinux) return _desktopVoice.stop();
  try { await _device.invokeMethod<void>('stopPlaying'); } catch (_) {}
}
Future<bool> saveMedia(String name, String path) async {
  final folder = folderFor(name);
  final clean = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ').trim();
  savedPlace = '';
  try {
    if (await saveInFolder(clean, folder, path: path)) {
      savedPlace = 'Downloads/CollabRater/$folder';
      return true;
    }
  } on PlatformException {
    // The user picks a place instead.
  }
  return await _device.invokeMethod<bool>('save', {'name': name, 'path': path}) ?? false;
}

/// Puts a file in the CollabRater folder in Android's Downloads. False before Android 10, which has no such way.
/// With [replace], the app's older file of that name goes away once the new one is safely there.
Future<bool> saveInFolder(String name, String folder, {Uint8List? bytes, String? path, bool replace = false}) async =>
    await _device.invokeMethod<bool>('saveInFolder', {'name': name, 'folder': folder, 'bytes': bytes, 'path': path, 'replace': replace}) ?? false;

/// Keeps the screen on during a video call.
/// Android can start the app without a screen for a scheduled item. Other devices can't, so there it waits until the app is open.
Future<void> wakeAt(DateTime? at) async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await _device.invokeMethod<void>('wakeAt', {'at': at?.millisecondsSinceEpoch});
  } catch (_) {
    // Then it is done the next time the app is open.
  }
}

/// Asks once whether the app may show a notice when a scheduled item is done.
Future<void> askNotices() async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await _device.invokeMethod<void>('askNotices');
  } catch (_) {
    // The work is done anyway, only without a notice.
  }
}

Future<void> keepAwake(bool on) => _device.invokeMethod('awake', {'on': on});
