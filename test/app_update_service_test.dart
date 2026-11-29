import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/models/app_update.dart';
import 'package:qing_ting_music/services/app_storage_service.dart';
import 'package:qing_ting_music/services/app_update_service.dart';

void main() {
  late Directory tempDirectory;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('qingting-update-');
    AppStorageService.overrideForTesting(tempDirectory);
  });

  tearDown(() async {
    AppStorageService.overrideForTesting(null);
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('prefers built-in mirrors before custom proxy and official source', () {
    const url =
        'https://github.com/bingjiu-lei/QingTingMusic/releases/download/v0.5.2/QingTingMusic-Setup-v0.5.2-x64.exe';

    final candidates = AppUpdateService.downloadCandidatesForTesting(
      url,
      'https://example.proxy',
    );

    expect(candidates, [
      'https://gh-proxy.com/$url',
      'https://ghproxy.net/$url',
      'https://example.proxy/$url',
      url,
    ]);
  });

  test(
    'tries the next installer URL when the first download source fails',
    () async {
      final bytes = List<int>.filled(1024 * 1024 + 16, 7);
      final hash = sha256.convert(bytes).toString().toUpperCase();
      final badServer = await _server((request) async {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      });
      final goodServer = await _server((request) async {
        request.response.headers.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });

      try {
        final file = await AppUpdateService().downloadInstaller(
          AppUpdateInfo(
            currentVersion: '0.5.1',
            latestVersion: '0.5.2',
            releaseName: 'v0.5.2',
            releaseUrl: 'https://example.com/release',
            downloadUrl: _url(badServer),
            downloadUrls: [_url(badServer), _url(goodServer)],
            sha256: hash,
          ),
          onProgress: (_, _) {},
        );

        expect(await file.exists(), isTrue);
        expect(await file.length(), bytes.length);
      } finally {
        await badServer.close(force: true);
        await goodServer.close(force: true);
      }
    },
  );

  test('rejects installer when sha256 does not match', () async {
    final bytes = List<int>.filled(1024 * 1024 + 16, 9);
    final server = await _server((request) async {
      request.response.headers.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });

    try {
      await expectLater(
        AppUpdateService().downloadInstaller(
          AppUpdateInfo(
            currentVersion: '0.5.1',
            latestVersion: '0.5.2',
            releaseName: 'v0.5.2',
            releaseUrl: 'https://example.com/release',
            downloadUrl: _url(server),
            downloadUrls: [_url(server)],
            sha256:
                '0000000000000000000000000000000000000000000000000000000000000000',
          ),
          onProgress: (_, _) {},
        ),
        throwsA(isA<StateError>()),
      );
    } finally {
      await server.close(force: true);
    }
  });

  test('aborts download and deletes partial file on cancelToken', () async {
    final bytes = List<int>.filled(1024 * 1024 + 16, 9);
    final cancelToken = CancelToken();
    final service = AppUpdateService();
    final updateInfo = AppUpdateInfo(
      currentVersion: '0.5.1',
      latestVersion: '0.5.2',
      releaseName: 'v0.5.2',
      releaseUrl: 'https://example.com/release',
      downloadUrl: '',
      sha256: '',
    );
    final partial = service.partialFile(updateInfo);

    final server = await _server((request) async {
      request.response.headers.contentLength = bytes.length;
      request.response.add(bytes.sublist(0, 50000));
      await request.response.flush();
      // Wait for cancel to trigger
      await Future<void>.delayed(const Duration(milliseconds: 300));
      request.response.add(bytes.sublist(50000));
      await request.response.close();
    });

    try {
      final info = AppUpdateInfo(
        currentVersion: '0.5.1',
        latestVersion: '0.5.2',
        releaseName: 'v0.5.2',
        releaseUrl: 'https://example.com/release',
        downloadUrl: _url(server),
        downloadUrls: [_url(server)],
        sha256: '',
      );

      final downloadFuture = service.downloadInstaller(
        info,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          if (received > 1000 && !cancelToken.isCancelled) {
            cancelToken.cancel('cancelled by test');
          }
        },
      );

      await expectLater(
        downloadFuture,
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );

      // Verify the partial file is cleaned up and deleted
      expect(await partial.exists(), isFalse);
    } finally {
      await server.close(force: true);
    }
  });

  test('detects existing valid installer and cleans up partial', () async {
    final service = AppUpdateService();
    final bytes = List<int>.filled(1024 * 1024 + 16, 5);
    final hash = sha256.convert(bytes).toString().toUpperCase();

    final info = AppUpdateInfo(
      currentVersion: '0.5.1',
      latestVersion: '0.5.2',
      releaseName: 'v0.5.2',
      releaseUrl: 'https://example.com/release',
      downloadUrl: 'https://example.com/installer.exe',
      sha256: hash,
    );

    final installerFile = service.installerFile(info);
    final partialFile = service.partialFile(info);

    await partialFile.parent.create(recursive: true);
    await partialFile.writeAsBytes([1, 2, 3]);
    expect(await partialFile.exists(), isTrue);

    await service.cleanupPartial(info);
    expect(await partialFile.exists(), isFalse);

    // When file does not exist yet
    expect(await service.getExistingValidInstaller(info), isNull);

    // When valid file exists
    await installerFile.writeAsBytes(bytes);
    final existing = await service.getExistingValidInstaller(info);
    expect(existing, isNotNull);
    expect(existing!.path, installerFile.path);

    // When invalid file exists, it should be deleted
    await installerFile.writeAsBytes([1, 2, 3]); // too short
    expect(await service.getExistingValidInstaller(info), isNull);
    expect(await installerFile.exists(), isFalse);
  });
}

Future<HttpServer> _server(
  Future<void> Function(HttpRequest request) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen(handler);
  return server;
}

String _url(HttpServer server) =>
    'http://${server.address.host}:${server.port}/installer.exe';
