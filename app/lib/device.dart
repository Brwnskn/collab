import 'dart:ffi' show DynamicLibrary, Int32, IntPtr, Pointer, Uint32, Uint32Pointer, nullptr;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _android = MethodChannel('collabrater/device');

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

/// Android's own window for choosing where a file goes. Returns false if the user backs out.
Future<bool> saveOnAndroid(String name, Uint8List bytes) async {
  // Android's window has a Save button at the bottom, where an open keyboard gets in the way.
  await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  return await _android.invokeMethod<bool>('save', {'name': name, 'bytes': bytes}) ?? false;
}

/// Android's own voice window. Returns the words, or null if nothing was said.
/// Throws a [PlatformException] on a device that has no such window, such as some Fire tablets.
Future<String?> listenOnAndroid(String language) => _android.invokeMethod<String>('listen', {'language': language});

typedef _ReadC = Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>);
typedef _ReadDart = int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>);

/// The number Windows gave this computer when it was installed. Only read, never sent anywhere.
String? _windowsId() => using((arena) {
      final read = DynamicLibrary.open('advapi32.dll').lookupFunction<_ReadC, _ReadDart>('RegGetValueW');
      const localMachine = 0x80000002 - 0x100000000, textOnly = 2, room = 256;
      final value = arena<Uint32>(room ~/ 2).cast<Utf16>();
      final size = arena<Uint32>()..value = room * 2;
      final problem = read(localMachine, r'SOFTWARE\Microsoft\Cryptography'.toNativeUtf16(allocator: arena),
          'MachineGuid'.toNativeUtf16(allocator: arena), textOnly, nullptr, value, size);
      return problem == 0 ? value.toDartString() : null;
    });

/// A number that belongs to this one device. On Android the system gives it to this app; on Windows it
/// is the computer's own. It stays the same after installing the app again, and is different elsewhere.
Future<String> phoneId() async {
  final id = Platform.isWindows ? _windowsId() : await _android.invokeMethod<String>('id');
  if (id == null || id.isEmpty) throw PlatformException(code: 'no_id');
  return id;
}

Future<void> finishedSound() async {
  if (!Platform.isAndroid) return SystemSound.play(SystemSoundType.alert);
  try {
    await _android.invokeMethod<void>('sound');
  } on PlatformException {
    // No sound is fine.
  }
}
