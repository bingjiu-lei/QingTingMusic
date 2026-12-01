import 'dart:io';

import 'package:flutter/services.dart';

class WindowsMediaBridge {
  WindowsMediaBridge();

  static const _channel = MethodChannel('qingting/windows_media');

  Future<void> initialize({
    required Future<void> Function() onPrevious,
    required Future<void> Function() onTogglePlay,
    required Future<void> Function() onNext,
    required Future<void> Function() onDesktopLyricsClosed,
    required Future<void> Function(bool locked) onDesktopLyricsLockChanged,
    required Future<void> Function(double fontSize)
    onDesktopLyricsFontSizeChanged,
  }) async {
    if (!Platform.isWindows) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'previous':
          await onPrevious();
        case 'togglePlay':
          await onTogglePlay();
        case 'next':
          await onNext();
        case 'desktopLyricsClosed':
          await onDesktopLyricsClosed();
        case 'desktopLyricsLockChanged':
          final locked = call.arguments is bool
              ? call.arguments as bool
              : false;
          await onDesktopLyricsLockChanged(locked);
        case 'desktopLyricsFontSizeChanged':
          final value = call.arguments;
          final fontSize = value is num ? value.toDouble() : 28.0;
          await onDesktopLyricsFontSizeChanged(fontSize);
      }
    });
    await _channel.invokeMethod<void>('initialize');
  }

  Future<void> updatePlayback({
    required bool isPlaying,
    required String title,
    required String artist,
  }) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('updatePlayback', {
      'isPlaying': isPlaying,
      'title': title,
      'artist': artist,
    });
  }

  Future<void> updateCover({
    Uint8List? rgbaBytes,
    int width = 0,
    int height = 0,
  }) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('updateCover', {
      'width': width,
      'height': height,
      'rgba': rgbaBytes ?? Uint8List(0),
    });
  }

  Future<void> setAccentColor(int argb) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('setAccentColor', argb);
  }

  Future<void> setDesktopLyricsVisible(bool visible) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('showDesktopLyrics', visible);
  }

  Future<void> setDesktopLyricsLocked(bool locked) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('setDesktopLyricsLocked', locked);
  }

  Future<void> setDesktopLyricsFontSize(double fontSize) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('setDesktopLyricsFontSize', fontSize);
  }

  Future<void> updateDesktopLyrics({
    required String text,
    String secondary = '',
    required double progress,
    double velocity = 0.0,
    required bool dark,
    required int accent,
  }) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('updateDesktopLyrics', {
      'text': text,
      'secondary': secondary,
      'progress': progress.clamp(0.0, 1.0),
      'velocity': velocity,
      'dark': dark,
      'accent': accent,
    });
  }

  Future<void> dispose() async {
    if (!Platform.isWindows) return;
    _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<void>('dispose');
    } catch (_) {}
  }
}
