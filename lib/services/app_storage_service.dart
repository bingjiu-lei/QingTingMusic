import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class AppStorageService {
  static Directory? _overrideDirectory;
  static Directory? _resolvedDirectory;

  static Directory get dataDirectory {
    final override = _overrideDirectory;
    if (override != null) return override;
    return _resolvedDirectory ?? _preferredDirectory();
  }

  static File file(String name) =>
      File('${dataDirectory.path}${Platform.pathSeparator}$name');

  static Directory directory(String name) =>
      Directory('${dataDirectory.path}${Platform.pathSeparator}$name');

  static void overrideForTesting(Directory? directory) {
    _overrideDirectory = directory;
  }

  static Future<void> initialize() async {
    if (_overrideDirectory == null) {
      if (!Platform.isWindows) {
        final supportDir = await getApplicationSupportDirectory();
        final appDataDir = Directory(
          '${supportDir.path}${Platform.pathSeparator}userdata',
        );
        await appDataDir.create(recursive: true);
        _resolvedDirectory = appDataDir;
        return;
      }
      final preferred = _preferredDirectory();
      try {
        await preferred.create(recursive: true);
        _resolvedDirectory = preferred;
      } catch (_) {
        final fallback = Directory(
          '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}userdata',
        );
        await fallback.create(recursive: true);
        _resolvedDirectory = fallback;
      }
    } else {
      await dataDirectory.create(recursive: true);
    }
    unawaited(ensureCurrentUserAccess(dataDirectory));
    if (!Platform.isWindows) return;

    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null) {
      unawaited(_migrateDirectory(Directory('$localAppData\\QingTingMusic')));
    }

    final publicRoot = Platform.environment['PUBLIC'];
    if (publicRoot != null) {
      unawaited(_migrateDirectory(Directory('$publicRoot\\QingTingMusic')));
    }
  }

  static Directory _preferredDirectory() {
    final executableDirectory = File(Platform.resolvedExecutable).parent;
    if (!Platform.isWindows) {
      return Directory(
        '${executableDirectory.path}${Platform.pathSeparator}userdata',
      );
    }

    final systemDrive = (Platform.environment['SystemDrive'] ?? 'C:')
        .toUpperCase();
    final executableOnSystemDrive = executableDirectory.path
        .toUpperCase()
        .startsWith('$systemDrive\\');
    if (executableOnSystemDrive && Directory(r'D:\').existsSync()) {
      return Directory(r'D:\QingTingMusic\userdata');
    }
    return Directory('${executableDirectory.path}\\userdata');
  }

  static Future<void> _migrateDirectory(Directory source) async {
    if (!await source.exists()) return;
    try {
      await for (final entity in source.list(recursive: true)) {
        if (entity is! File) continue;
        final relativePath = entity.path.substring(source.path.length + 1);
        final target = File(
          '${dataDirectory.path}${Platform.pathSeparator}$relativePath',
        );
        if (!await target.exists()) {
          await target.parent.create(recursive: true);
          await entity.copy(target.path);
        }
        await entity.delete();
      }
      if (await source.exists()) {
        await source.delete(recursive: true);
      }
    } catch (_) {
      // Old public files may have restrictive ACLs. New writes still use userdata.
    }
  }

  static Future<void> ensureCurrentUserAccess(FileSystemEntity entity) async {
    if (!Platform.isWindows) return;
    final userName = Platform.environment['USERNAME'];
    if (userName == null || userName.isEmpty) return;
    final domain = Platform.environment['USERDOMAIN'];
    final identity = domain == null || domain.isEmpty
        ? userName
        : '$domain\\$userName';
    final permission = entity is Directory
        ? '$identity:(OI)(CI)F'
        : '$identity:F';
    try {
      await Process.run('icacls', [
        entity.path,
        '/inheritance:e',
        '/grant:r',
        permission,
        '/Q',
      ]);
    } catch (_) {
      // Playback retries with a fresh cache file if Windows rejects an old ACL.
    }
  }
}
