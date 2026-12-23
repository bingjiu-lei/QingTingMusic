import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/models/song.dart';
import 'package:qing_ting_music/services/netease_service.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options, int callIndex)
  _handler;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options, calls++);
  }

  @override
  void close({bool force = false}) {}
}

Song _sampleSong() => const Song(
  id: 'netease_12345',
  title: 'Lauren',
  artist: 'Men I Trust',
  album: 'Lauren',
  duration: Duration(minutes: 3, seconds: 38),
  audioUrl: '',
  mvId: '12345',
  isSpecialSource: true,
  playbackSource: 'netease',
);

void main() {
  test('retries once when outer url transiently redirects to /404', () async {
    final adapter = _StubAdapter((_, index) async {
      if (index == 0) {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://music.163.com/404'],
          },
        );
      }
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://m801.music.126.net/20261223/real.mp3'],
        },
      );
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final service = NeteaseService(dio: dio);

    final resolved = await service.resolvePlayback(_sampleSong());

    expect(adapter.calls, 2);
    expect(resolved.audioUrl, 'https://m801.music.126.net/20261223/real.mp3');
  });

  test('does not false-positive when CDN url contains 404 substring', () async {
    final adapter = _StubAdapter((_, _) async {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://m801.music.126.net/20260404/track404.mp3'],
        },
      );
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final service = NeteaseService(dio: dio);

    final resolved = await service.resolvePlayback(_sampleSong());

    expect(adapter.calls, 1);
    expect(
      resolved.audioUrl,
      'https://m801.music.126.net/20260404/track404.mp3',
    );
  });

  test('accepts direct 200 audio response without location header', () async {
    final adapter = _StubAdapter((_, _) async {
      return ResponseBody.fromString(
        '',
        200,
        headers: {
          'content-type': ['audio/mpeg'],
        },
      );
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final service = NeteaseService(dio: dio);

    final resolved = await service.resolvePlayback(_sampleSong());

    expect(adapter.calls, 1);
    expect(
      resolved.audioUrl,
      'https://music.163.com/song/media/outer/url?id=12345.mp3',
    );
  });

  test('throws descriptive error after retry when still /404', () async {
    final adapter = _StubAdapter((_, _) async {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://music.163.com/404'],
        },
      );
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final service = NeteaseService(dio: dio);

    await expectLater(
      service.resolvePlayback(_sampleSong()),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('暂不可公开播放'),
        ),
      ),
    );
    expect(adapter.calls, 2);
  });
}
