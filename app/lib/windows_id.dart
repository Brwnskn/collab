import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef _ReadC = Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>);
typedef _ReadDart = int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>);

/// The number Windows gave this computer when it was installed. Only read, never sent anywhere.
String? windowsId() => using((arena) {
      final read = DynamicLibrary.open('advapi32.dll').lookupFunction<_ReadC, _ReadDart>('RegGetValueW');
      const localMachine = 0x80000002 - 0x100000000, textOnly = 2, room = 256;
      final value = arena<Uint32>(room ~/ 2).cast<Utf16>();
      final size = arena<Uint32>()..value = room * 2;
      final problem = read(localMachine, r'SOFTWARE\Microsoft\Cryptography'.toNativeUtf16(allocator: arena),
          'MachineGuid'.toNativeUtf16(allocator: arena), textOnly, nullptr, value, size);
      return problem == 0 ? value.toDartString() : null;
    });
