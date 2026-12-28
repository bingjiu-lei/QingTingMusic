import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../models/kugou_session.dart';
import 'app_storage_service.dart';

class SecureSessionStorage {
  static const _cryptProtectUiForbidden = 0x1;

  File get _file => AppStorageService.file('session.dat');
  File get _sandboxFile => AppStorageService.file('session.json');

  Future<KugouSession> load() async {
    if (!Platform.isWindows) {
      if (!await _sandboxFile.exists()) return const KugouSession();
      try {
        final json = jsonDecode(await _sandboxFile.readAsString());
        return KugouSession.fromJson((json as Map).cast<String, Object?>());
      } catch (_) {
        return const KugouSession();
      }
    }
    if (!await _file.exists()) {
      return const KugouSession();
    }

    try {
      final encrypted = await _file.readAsBytes();
      if (encrypted.isEmpty) return const KugouSession();
      final json = jsonDecode(utf8.decode(_unprotect(encrypted)));
      return KugouSession.fromJson((json as Map).cast<String, Object?>());
    } catch (_) {
      return const KugouSession();
    }
  }

  Future<void> save(KugouSession session) async {
    if (!Platform.isWindows) {
      await _sandboxFile.parent.create(recursive: true);
      await _sandboxFile.writeAsString(
        jsonEncode(session.toJson()),
        flush: true,
      );
      return;
    }

    final plain = Uint8List.fromList(utf8.encode(jsonEncode(session.toJson())));
    final encrypted = _protect(plain);
    await _file.parent.create(recursive: true);
    await _file.writeAsBytes(encrypted, flush: true);
  }

  Uint8List _protect(Uint8List plain) {
    return _transform(
      plain,
      (input, output) => CryptProtectData(
        input,
        null,
        null,
        null,
        _cryptProtectUiForbidden,
        output,
      ).value,
    );
  }

  Uint8List _unprotect(Uint8List encrypted) {
    return _transform(
      encrypted,
      (input, output) => CryptUnprotectData(
        input,
        null,
        null,
        null,
        _cryptProtectUiForbidden,
        output,
      ).value,
    );
  }

  Uint8List _transform(
    Uint8List source,
    bool Function(
      Pointer<CRYPT_INTEGER_BLOB> input,
      Pointer<CRYPT_INTEGER_BLOB> output,
    )
    operation,
  ) {
    final sourcePointer = calloc<Uint8>(source.length);
    final input = calloc<CRYPT_INTEGER_BLOB>();
    final output = calloc<CRYPT_INTEGER_BLOB>();

    try {
      sourcePointer.asTypedList(source.length).setAll(0, source);
      input.ref
        ..cbData = source.length
        ..pbData = sourcePointer;

      if (!operation(input, output)) {
        throw StateError('Windows DPAPI operation failed');
      }

      return Uint8List.fromList(
        output.ref.pbData.asTypedList(output.ref.cbData),
      );
    } finally {
      if (output.ref.pbData.address != 0) {
        HLOCAL(output.ref.pbData.cast()).close();
      }
      calloc
        ..free(sourcePointer)
        ..free(input)
        ..free(output);
    }
  }
}
