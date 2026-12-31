import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

import '../models/song.dart';
import 'app_storage_service.dart';
import 'cache_management_service.dart';

class AudioPlayerService {
  AudioPlayerService({
    required bool enabled,
    CacheManagementService? cacheManagementService,
  }) : _cacheManagementService =
           cacheManagementService ?? CacheManagementService() {
    _player = enabled ? AudioPlayer() : null;
    _eventSubscription = _player?.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        _errors.add(error.toString());
      },
    );
  }

  static const String _specialCacheSuffix = '_special';

  late final AudioPlayer? _player;
  final CacheManagementService _cacheManagementService;
  StreamSubscription<PlaybackEvent>? _eventSubscription;
  final StreamController<String> _errors = StreamController.broadcast();
  final StreamController<String> _technicalNotices =
      StreamController.broadcast();
  final Map<String, DateTime> _localPlaybackSkips = {};
  int _openGeneration = 0;
  Duration? _openedDuration;
  Timer? _localGuardTimer;
  // Set on pause() and cleared on play()/open(): delayed play retries must
  // never override an explicit user pause.
  bool _userPaused = false;
  bool _playingLocalCache = false;

  Stream<bool> get playingStream =>
      _player?.playingStream ?? const Stream<bool>.empty();

  Stream<Duration> get positionStream =>
      _player?.positionStream ?? const Stream<Duration>.empty();

  Stream<Duration> get bufferedPositionStream =>
      _player?.bufferedPositionStream ?? const Stream<Duration>.empty();

  Stream<Duration?> get durationStream =>
      _player?.durationStream ?? const Stream<Duration?>.empty();

  Stream<void> get completedStream =>
      _player?.processingStateStream
          .where((state) => state == ProcessingState.completed)
          .map((_) {}) ??
      const Stream<void>.empty();

  Stream<String> get errorStream => _errors.stream;

  Stream<String> get technicalNoticeStream => _technicalNotices.stream;

  bool get isEnabled => _player != null;

  Duration? get currentDuration => _openedDuration ?? _player?.duration;

  bool get isCompleted => _player?.processingState == ProcessingState.completed;

  bool get isPlayingLocalCache => _playingLocalCache;

  /// Cancels the current source switch without waiting for a replacement URL.
  /// The next [open] call gets a new generation and can start immediately.
  Future<void> cancelPendingOpen() async {
    _openGeneration++;
    _localGuardTimer?.cancel();
    _userPaused = true;
    _playingLocalCache = false;
    try {
      await _player?.stop().timeout(const Duration(milliseconds: 600));
    } catch (_) {}
  }

  /// Finds a readable local cache file for [song] without requiring a resolved
  /// network URL. Prefers [preferredQuality] when multiple qualities exist,
  /// otherwise returns the most recently modified readable file.
  Future<({File file, String quality, bool isSpecialSource})?> findCachedAudio(
    Song song, {
    String? preferredQuality,
  }) async {
    if (song.isMv || song.playbackQuality == 'MV') return null;
    final directory = AppStorageService.directory('audio');
    try {
      if (!await directory.exists()) return null;
    } catch (_) {
      return null;
    }

    final prefix = 'v3_${_songBaseId(song)}_';
    final normalizedPreferred = _sanitizeToken(preferredQuality);

    File? preferredFile;
    String preferredFoundQuality = '';
    bool preferredIsSpecialSource = false;
    File? newestFile;
    String newestQuality = '';
    bool newestIsSpecialSource = false;
    DateTime? newestModified;

    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : entity.path.split(RegExp(r'[\\/]')).last;
        if (!name.startsWith(prefix) || name.endsWith('.part')) continue;
        final dotIndex = name.lastIndexOf('.');
        if (dotIndex <= prefix.length) continue;
        final rawToken = name.substring(prefix.length, dotIndex);
        final isSpecialSource = rawToken.endsWith(_specialCacheSuffix);
        final quality = isSpecialSource
            ? rawToken.substring(
                0,
                rawToken.length - _specialCacheSuffix.length,
              )
            : rawToken;
        if (quality.isEmpty) continue;
        if (_shouldSkipLocalPlayback(song.copyWith(playbackQuality: quality))) {
          continue;
        }
        if (!await _isReadableAudio(entity)) continue;

        if (normalizedPreferred.isNotEmpty &&
            quality.toLowerCase() == normalizedPreferred.toLowerCase()) {
          preferredFile = entity;
          preferredFoundQuality = quality;
          preferredIsSpecialSource = isSpecialSource;
          break;
        }

        DateTime modified;
        try {
          modified = await entity.lastModified();
        } catch (_) {
          modified = DateTime.fromMillisecondsSinceEpoch(0);
        }
        if (newestModified == null || modified.isAfter(newestModified)) {
          newestModified = modified;
          newestFile = entity;
          newestQuality = quality;
          newestIsSpecialSource = isSpecialSource;
        }
      }
    } catch (_) {
      return null;
    }

    if (preferredFile != null) {
      return (
        file: preferredFile,
        quality: preferredFoundQuality,
        isSpecialSource: preferredIsSpecialSource,
      );
    }
    if (newestFile != null) {
      return (
        file: newestFile,
        quality: newestQuality,
        isSpecialSource: newestIsSpecialSource,
      );
    }
    return null;
  }

  /// Opens an already-located local cache file immediately without waiting for
  /// an online URL lookup. If playback fails to start asynchronously, falls
  /// back to [fallbackResolve] when supplied.
  Future<bool> openCached(
    Song song,
    File cacheFile, {
    Future<Song> Function()? fallbackResolve,
  }) async {
    final player = _player;
    if (player == null) return false;

    _openGeneration++;
    _openedDuration = null;
    _userPaused = false;
    _playingLocalCache = false;
    _localGuardTimer?.cancel();
    final generation = _openGeneration;

    if (await _playLocal(player, cacheFile, generation)) {
      _playingLocalCache = true;
      await _touch(cacheFile);
      unawaited(_cacheManagementService.trimToLimit());
      _technicalNotices.add('已使用本地缓存');
      _guardCachedPlayback(
        player,
        song,
        generation,
        fallbackResolve: fallbackResolve,
      );
      return true;
    }
    _skipLocalPlayback(song);
    return false;
  }

  Future<void> open(Song song) async {
    final player = _player;
    if (player == null) return;
    final url = song.audioUrl.trim();
    if (url.isEmpty) throw StateError('播放地址为空');
    final uri = Uri.parse(url);

    // Each open() bumps the generation so a stale local-playback guard from a
    // previous song knows to cancel itself instead of clobbering the new one.
    _openGeneration++;
    _openedDuration = null;
    _userPaused = false;
    _playingLocalCache = false;
    _localGuardTimer?.cancel();
    final generation = _openGeneration;

    final cacheFile = await _readableCachedFile(song, uri);
    if (cacheFile != null && !_shouldSkipLocalPlayback(song)) {
      if (await _playLocal(player, cacheFile, generation)) {
        _playingLocalCache = true;
        await _touch(cacheFile);
        unawaited(_cacheManagementService.trimToLimit());
        _technicalNotices.add('已使用本地缓存');
        // Confirm playback asynchronously so a rejected cache file can fall
        // back to the online URL without blocking open() and stuttering the
        // start of the track.
        _guardLocalPlayback(player, song, uri, generation);
        return;
      }
      _skipLocalPlayback(song);
    }

    await _openUri(player, uri, generation, headers: _buildHeaders(song, uri));
    unawaited(_cacheInBackground(song, uri));
  }

  /// Starts playback from a cached local file. Only blocks for setAudioSource
  /// (fast for a local file); the play retry and failure watch happen off the
  /// critical path so the caller resumes immediately.
  Future<bool> _playLocal(AudioPlayer player, File file, int generation) async {
    try {
      _openedDuration = await player.setAudioSource(
        AudioSource.uri(Uri.file(file.path)),
      );
      if (generation != _openGeneration || _userPaused) return false;
      unawaited(player.play());
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 200)).then((_) {
          if (generation != _openGeneration || _userPaused) return;
          if (!player.playing) unawaited(player.play());
        }),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Non-blocking watch: if the local file never actually starts playing
  /// (rejected by the backend, corrupt, ACL issue), fall back to the online
  /// URL. Once position advances, playback is considered confirmed and the
  /// guard disarms.
  void _guardLocalPlayback(
    AudioPlayer player,
    Song song,
    Uri onlineUri,
    int generation,
  ) {
    var attempts = 0;
    _localGuardTimer?.cancel();
    _localGuardTimer = Timer.periodic(const Duration(milliseconds: 500), (
      timer,
    ) {
      if (generation != _openGeneration || _userPaused) {
        timer.cancel();
        return;
      }
      if (player.position > Duration.zero) {
        timer.cancel();
        return;
      }
      attempts++;
      final state = player.processingState;
      final failed =
          state == ProcessingState.idle ||
          state == ProcessingState.completed ||
          attempts >= 8;
      if (!failed) return;
      timer.cancel();
      unawaited(_fallbackToOnline(player, song, onlineUri, generation));
    });
  }

  Future<void> _fallbackToOnline(
    AudioPlayer player,
    Song song,
    Uri onlineUri,
    int generation,
  ) async {
    if (generation != _openGeneration) return;
    _playingLocalCache = false;
    _skipLocalPlayback(song);
    _technicalNotices.add('本地缓存不可用，已切换在线播放');
    await _openUri(
      player,
      onlineUri,
      generation,
      headers: _buildHeaders(song, onlineUri),
    );
    unawaited(_cacheInBackground(song, onlineUri));
  }

  Map<String, String> _buildHeaders(Song song, Uri uri) {
    final headers = <String, String>{_userAgentHeader: _userAgent};
    if (song.playbackSource == 'bilibili' ||
        uri.host.contains('bili') ||
        song.id.startsWith('bili_')) {
      headers['Referer'] = 'https://www.bilibili.com/';
    } else if (song.playbackSource == 'netease' ||
        uri.host.contains('126.net') ||
        uri.host.contains('163.com') ||
        song.id.startsWith('netease_')) {
      headers['Referer'] = 'https://music.163.com/';
    }
    return headers;
  }

  static const Duration _networkOpenTimeout = Duration(seconds: 8);
  static const int _maxNetworkRetries = 2;

  Future<void> _openUri(
    AudioPlayer player,
    Uri uri,
    int generation, {
    Map<String, String>? headers,
  }) async {
    _playingLocalCache = false;
    Object? lastError;
    for (var attempt = 0; attempt <= _maxNetworkRetries; attempt++) {
      if (generation != _openGeneration || _userPaused) return;
      try {
        if (attempt > 0) {
          _technicalNotices.add(
            '网络连接波动，正在自动重试 ($attempt/$_maxNetworkRetries)...',
          );
          try {
            await player.stop().timeout(const Duration(milliseconds: 600));
          } catch (_) {}
          if (generation != _openGeneration || _userPaused) return;
          await Future<void>.delayed(const Duration(milliseconds: 350));
          if (generation != _openGeneration || _userPaused) return;
        } else {
          try {
            await player.stop().timeout(const Duration(milliseconds: 600));
          } catch (_) {}
        }
        if (generation != _openGeneration || _userPaused) return;

        _openedDuration = await player
            .setAudioSource(AudioSource.uri(uri, headers: headers))
            .timeout(_networkOpenTimeout);

        if (generation != _openGeneration || _userPaused) return;
        unawaited(player.play());
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (generation != _openGeneration || _userPaused) return;
        if (!player.playing) {
          unawaited(player.play());
          await Future<void>.delayed(const Duration(milliseconds: 650));
        }
        if (generation != _openGeneration || _userPaused) return;
        if (!player.playing) {
          unawaited(player.play());
        }
        return;
      } catch (error) {
        lastError = error;
        if (generation != _openGeneration || _userPaused) return;
        if (attempt >= _maxNetworkRetries) {
          if (error is TimeoutException) {
            throw const HttpException('网络音频加载超时，点击可重试');
          }
          rethrow;
        }
      }
    }
    if (lastError != null) {
      throw lastError;
    }
  }

  Future<void> _cacheInBackground(Song song, Uri uri) async {
    try {
      await _download(song, uri);
    } catch (_) {
      // A cache failure must never interrupt online playback.
    }
  }

  Future<File> _download(Song song, Uri uri) async {
    final directory = AppStorageService.directory('audio');
    await directory.create(recursive: true);
    await AppStorageService.ensureCurrentUserAccess(directory);
    final file = _cacheFile(song, uri);
    if (await _isReadableAudio(file)) return file;
    await _discard(file);

    final partial = File('${file.path}.part');
    await _discard(partial);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    client.findProxy = (_) {
      final raw =
          Platform.environment['HTTPS_PROXY'] ??
          Platform.environment['HTTP_PROXY'] ??
          Platform.environment['ALL_PROXY'];
      final proxy = raw == null ? null : Uri.tryParse(raw);
      return proxy == null ? 'DIRECT' : 'PROXY ${proxy.host}:${proxy.port}';
    };
    try {
      final request = await client.getUrl(uri);
      final headers = _buildHeaders(song, uri);
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('音频下载失败：${response.statusCode}');
      }
      await response.pipe(partial.openWrite());
      if (await partial.length() <= 1024) {
        throw const HttpException('音频文件内容为空');
      }
      final completed = await partial.rename(file.path);
      await AppStorageService.ensureCurrentUserAccess(completed);
      if (!await _isReadableAudio(completed)) {
        throw FileSystemException('下载后的音频文件不可读取', completed.path);
      }
      unawaited(_cacheManagementService.trimToLimit());
      return completed;
    } finally {
      client.close(force: true);
      await _discard(partial);
    }
  }

  Future<File?> _readableCachedFile(Song song, Uri uri) async {
    final file = _cacheFile(song, uri);
    if (await _isReadableAudio(file)) return file;
    if (song.isSpecialSource) {
      final legacyFile = _cacheFile(song.copyWith(isSpecialSource: false), uri);
      if (await _isReadableAudio(legacyFile)) return legacyFile;
    }
    return null;
  }

  void _guardCachedPlayback(
    AudioPlayer player,
    Song song,
    int generation, {
    Future<Song> Function()? fallbackResolve,
  }) {
    var attempts = 0;
    _localGuardTimer?.cancel();
    _localGuardTimer = Timer.periodic(const Duration(milliseconds: 500), (
      timer,
    ) {
      if (generation != _openGeneration || _userPaused) {
        timer.cancel();
        return;
      }
      if (player.position > Duration.zero) {
        timer.cancel();
        return;
      }
      attempts++;
      final state = player.processingState;
      final failed =
          state == ProcessingState.idle ||
          state == ProcessingState.completed ||
          attempts >= 8;
      if (!failed) return;
      timer.cancel();
      unawaited(
        _fallbackCachedToOnline(
          player,
          song,
          generation,
          fallbackResolve: fallbackResolve,
        ),
      );
    });
  }

  Future<void> _fallbackCachedToOnline(
    AudioPlayer player,
    Song song,
    int generation, {
    Future<Song> Function()? fallbackResolve,
  }) async {
    if (generation != _openGeneration || _userPaused) return;
    _playingLocalCache = false;
    _skipLocalPlayback(song);
    if (fallbackResolve == null) return;
    _technicalNotices.add('本地缓存不可用，正在尝试在线播放');
    try {
      final resolved = await fallbackResolve();
      if (generation != _openGeneration || _userPaused) return;
      final url = resolved.audioUrl.trim();
      if (url.isEmpty) throw StateError('播放地址为空');
      final uri = Uri.parse(url);
      await _openUri(
        player,
        uri,
        generation,
        headers: _buildHeaders(resolved, uri),
      );
      unawaited(_cacheInBackground(resolved, uri));
    } catch (error) {
      if (generation == _openGeneration && !_userPaused) {
        _errors.add(error.toString());
      }
    }
  }

  File _cacheFile(Song song, Uri uri) {
    final directory = AppStorageService.directory('audio');
    final extension = uri.pathSegments.last.contains('.')
        ? uri.pathSegments.last.split('.').last
        : 'mp3';
    final quality = _sanitizeToken(song.playbackQuality, fallback: 'auto');
    final specialSuffix = song.isSpecialSource ? _specialCacheSuffix : '';
    final safeId = '${_songBaseId(song)}_$quality$specialSuffix';
    return File('${directory.path}\\v3_$safeId.$extension');
  }

  String _songBaseId(Song song) {
    final raw =
        (song.playbackSource == 'catalog' &&
            song.catalogHash?.isNotEmpty == true)
        ? song.catalogHash!
        : (song.hash?.isNotEmpty == true ? song.hash! : song.id);
    return raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }

  String _sanitizeToken(String? value, {String fallback = ''}) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return fallback;
    return raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }

  Future<bool> _isReadableAudio(File file) async {
    try {
      if (!await file.exists() || await file.length() <= 1024) return false;
      await AppStorageService.ensureCurrentUserAccess(file);
      final handle = await file.open(mode: FileMode.read);
      await handle.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _discard(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  bool _shouldSkipLocalPlayback(Song song) {
    final key = _cacheKey(song);
    final until = _localPlaybackSkips[key];
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    _localPlaybackSkips.remove(key);
    return false;
  }

  void _skipLocalPlayback(Song song) {
    _localPlaybackSkips[_cacheKey(song)] = DateTime.now().add(
      const Duration(hours: 24),
    );
  }

  String _cacheKey(Song song) =>
      '${song.hash ?? song.id}:${song.playbackQuality ?? 'auto'}';

  Future<void> _touch(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  Future<void> play() async {
    _userPaused = false;
    await _player?.play();
  }

  bool get isPlaying => _player?.playing ?? false;

  Future<void> pause() async {
    _userPaused = true;
    await _player?.pause();
  }

  Future<void> seek(Duration position) async => _player?.seek(position);

  Future<void> setVolume(double value) async {
    await _player?.setVolume(value.clamp(0.0, 1.0));
  }

  double get speed => _player?.speed ?? 1.0;

  Future<void> setSpeed(double speed) async {
    await _player?.setSpeed(speed);
  }

  Future<void> dispose() async {
    _localGuardTimer?.cancel();
    await _eventSubscription?.cancel();
    await _player?.dispose();
    await _errors.close();
    await _technicalNotices.close();
  }

  static const _userAgentHeader = HttpHeaders.userAgentHeader;
  static const _userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)';
}
