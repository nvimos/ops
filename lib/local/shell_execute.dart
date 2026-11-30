/// `ShellExecuteW` of `shell32.dll`, called straight from Dart: the shell opens a file, a folder or a
/// URL the way a double click does, and gives a console program a window of its own. No `cmd.exe` in
/// between, so nothing re-reads the arguments.
library;

import 'dart:ffi';
import 'dart:isolate';

/// Asks the shell to open [file]; answers its code, over 32 for done, else why not.
/// [parameters] is the rest of a program's command line, already quoted.
typedef ShellExecute = Future<int> Function(String file, {String? parameters, String? directory, String verb});

const _showNormal = 1;
const _apartmentThreaded = 0x2;
const _noOle1Dde = 0x4;

/// The real call, on its own isolate: a handler on a slow drive cannot hold the window. [show] is
/// the window state a program is asked to start in (`SW_*`).
Future<int> shellExecute(
  String file, {
  String? parameters,
  String? directory,
  String verb = 'open',
  int show = _showNormal,
}) => Isolate.run(() => _shellExecuteNow([verb, file, parameters, directory], show));

int _shellExecuteNow(List<String?> texts, int show) {
  final ole = DynamicLibrary.open('ole32.dll');
  final alloc = ole.lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('CoTaskMemAlloc');
  final free = ole.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('CoTaskMemFree');
  final initialize = ole.lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>(
    'CoInitializeEx',
  );
  final uninitialize = ole.lookupFunction<Void Function(), void Function()>('CoUninitialize');
  final execute = DynamicLibrary.open('shell32.dll').lookupFunction<
    IntPtr Function(IntPtr, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint16>, Int32),
    int Function(int, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint16>, Pointer<Uint16>, int)
  >('ShellExecuteW');

  /// A NUL-ended UTF-16 copy of [text], or a null pointer for none.
  Pointer<Uint16> wide(String? text) {
    if (text == null) return nullptr;
    final units = [...text.codeUnits, 0];
    final copy = alloc(units.length * 2).cast<Uint16>();
    for (var i = 0; i < units.length; i++) {
      copy[i] = units[i];
    }
    return copy;
  }

  final initialized = initialize(nullptr, _apartmentThreaded | _noOle1Dde);
  final [verb, file, parameters, directory] = [for (final text in texts) wide(text)];
  try {
    return execute(0, verb, file, parameters, directory, show);
  } finally {
    for (final pointer in [verb, file, parameters, directory]) {
      if (pointer != nullptr) free(pointer.cast());
    }
    if (initialized >= 0) uninitialize();
  }
}
