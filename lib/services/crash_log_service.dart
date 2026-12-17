import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_storage_service.dart';

class CrashLogService {
  static const int _maxLogBytes = 512 * 1024;
  static bool _installed = false;
  static VoidCallback? _onRecover;

  static File get logFile => AppStorageService.file('crash.log');

  static void setRecoverCallback(VoidCallback? callback) {
    _onRecover = callback;
  }

  static void install() {
    if (_installed) return;
    _installed = true;

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      record(
        details.exception,
        details.stack,
        source: 'FlutterError(${details.library ?? 'unknown'})',
        context: details.context?.toDescription(),
      );
      if (previousFlutterError != null) {
        previousFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      record(error, stack, source: 'PlatformDispatcher');
      return true;
    };

    ErrorWidget.builder = (FlutterErrorDetails details) {
      record(
        details.exception,
        details.stack,
        source: 'ErrorWidget(${details.library ?? 'unknown'})',
        context: details.context?.toDescription(),
      );
      return _SafeFallbackErrorView(
        message: details.exceptionAsString(),
        logPath: logFile.path,
        onRecover: _onRecover,
      );
    };
  }

  static void record(
    Object error,
    StackTrace? stack, {
    String source = 'App',
    String? context,
  }) {
    try {
      final file = logFile;
      file.parent.createSync(recursive: true);
      if (file.existsSync() && file.lengthSync() > _maxLogBytes) {
        final existing = file.readAsStringSync();
        final tail = existing.length > 64 * 1024
            ? existing.substring(existing.length - 64 * 1024)
            : existing;
        file.writeAsStringSync(tail, flush: true);
      }

      final buffer = StringBuffer()
        ..writeln('========================================')
        ..writeln('Time: ${DateTime.now().toIso8601String()}')
        ..writeln('Source: $source');
      if (context != null && context.trim().isNotEmpty) {
        buffer.writeln('Context: ${context.trim()}');
      }
      buffer.writeln('Error: $error');
      if (stack != null) {
        buffer.writeln('Stack:\n$stack');
      }
      file.writeAsStringSync(
        buffer.toString(),
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Never allow logging failure to cascade into UI rendering.
    }
  }
}

class _SafeFallbackErrorView extends StatelessWidget {
  const _SafeFallbackErrorView({
    required this.message,
    required this.logPath,
    this.onRecover,
  });

  final String message;
  final String logPath;
  final VoidCallback? onRecover;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF1A1D24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: DefaultTextStyle(
              style: const TextStyle(
                color: Color(0xFFE8ECF4),
                fontSize: 13,
                height: 1.5,
                decoration: TextDecoration.none,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '页面渲染出现异常',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFB5BECE)),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '详细堆栈已写入：$logPath',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF8A95A8),
                    ),
                  ),
                  if (onRecover != null) ...[
                    const SizedBox(height: 16),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: onRecover,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2B6CB0),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '尝试恢复界面',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
