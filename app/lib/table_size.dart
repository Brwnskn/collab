import 'dart:ffi';
import 'dart:io';
import 'dart:math' show min;

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show MethodChannel;

/// How many AIs fit at the table. Carl, Dec 31, 2026: the memory and the processor decide the most, not the plan. The user can always have fewer, down to zero.
/// An Android phone or tablet never seats more than four. A Chromebook counts as a computer.
/// A device that can't seat three can't run the app.
class TableSize {
  const TableSize({required this.gigabytes, required this.processors, this.android = false, this.chromebook = false});

  /// The memory in the device. Null when it could not be read, and then nobody is kept out.
  final int? gigabytes;
  final int processors;
  final bool android;
  final bool chromebook;

  static const least = 3, mostOnAndroid = 4, usual = 8;

  /// One AI for each gigabyte, and no more than two for each core of the processor.
  int get _fits => min(gigabytes ?? usual, processors * 2);

  bool get canRun => _fits >= least;

  /// Where the app can't run at all there is no table, so nobody sees this number there.
  int get seats => android && !chromebook ? min(_fits, mostOnAndroid) : _fits;

  /// Nothing of this leaves the device.
  static Future<TableSize> read() async {
    int? bytes;
    var chromebook = false;
    try {
      if (Platform.isAndroid) {
        final said = await const MethodChannel('collabrater/device').invokeMapMethod<String, Object?>('memory');
        bytes = said?['bytes'] as int?;
        chromebook = said?['chromebook'] == true;
      } else if (Platform.isLinux) {
        final line = RegExp(r'^MemTotal:\s+(\d+) kB', multiLine: true).firstMatch(await File('/proc/meminfo').readAsString());
        bytes = line == null ? null : int.parse(line[1]!) * 1024;
      } else if (Platform.isWindows) {
        bytes = _windows();
      } else {
        bytes = _apple();
      }
    } catch (_) {
      // Then the usual number is used.
    }
    return TableSize(gigabytes: gigabytesOf(bytes), processors: Platform.numberOfProcessors, android: Platform.isAndroid, chromebook: chromebook);
  }

  /// A device keeps a part for itself and says a little less than what is in it, so this rounds up.
  static int? gigabytesOf(int? bytes) => bytes == null || bytes <= 0 ? null : (bytes / 1073741824).ceil();
}

int? _windows() => using((arena) {
      final ask = DynamicLibrary.open('kernel32.dll').lookupFunction<Int32 Function(Pointer<Uint32>), int Function(Pointer<Uint32>)>('GlobalMemoryStatusEx');
      // MEMORYSTATUSEX is 64 bytes: its own length first, and all the memory in the eight bytes from the ninth on.
      final about = arena<Uint64>(8).cast<Uint32>()..value = 64;
      return ask(about) == 0 ? null : (about.cast<Uint64>() + 1).value;
    });

int? _apple() => using((arena) {
      final ask = DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Uint64>, Pointer<Size>, Pointer<Void>, Size),
          int Function(Pointer<Utf8>, Pointer<Uint64>, Pointer<Size>, Pointer<Void>, int)>('sysctlbyname');
      final value = arena<Uint64>()..value = 0;
      final size = arena<Size>()..value = 8;
      return ask('hw.memsize'.toNativeUtf8(allocator: arena), value, size, nullptr, 0) == 0 ? value.value : null;
    });
