import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'linux.dart';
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

/// Android's own voice window. Returns the words, or null if nothing was said.
/// Throws a [PlatformException] on a device that has no such window, such as some Fire tablets.
Future<String?> listenOnAndroid(String language) => _device.invokeMethod<String>('listen', {'language': language});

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
