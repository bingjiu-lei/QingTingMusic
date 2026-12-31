import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/song.dart';
import '../services/audio_player_service.dart';
import '../services/kugou_api_client.dart';
import '../data/music_repository.dart';
import '../services/recent_songs_service.dart';
import '../services/playback_log_service.dart';
import '../services/playback_state_service.dart';

enum PlaybackMode {
  sequence('顺序播放'),
  repeatAll('列表循环'),
  repeatOne('单曲循环'),
  shuffle('随机播放');

  const PlaybackMode(this.label);

  final String label;
}

class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.audioService,
    this.resolveSong,
    this.preferredQuality,
    this.recentSongsService,
    this.playbackStateService,
    this.repository,
    this.showTechnicalPlaybackNotices = false,
  }) {
    _subscriptions = [
      audioService.playingStream.listen((value) {
        isPlaying = value;
        if (!value) _nearEndTimer?.cancel();
        _schedulePlaybackStateSave();
        notifyListeners();
      }),
      // Progress ticks only update the progress ValueNotifier; they never
      // call notifyListeners, so per-second ticks don't rebuild the whole UI.
      audioService.positionStream.listen((value) {
        position = value;
        _syncProgress();
        _watchNearEnd();
        _schedulePlaybackStateSave();
      }),
      audioService.bufferedPositionStream.listen((value) {
        bufferedPosition =
            audioService.isPlayingLocalCache && duration > Duration.zero
            ? duration
            : value;
        _syncProgress();
      }),
      audioService.durationStream.listen((value) {
        if (value != null && value != Duration.zero) {
          duration = value;
          if (audioService.isPlayingLocalCache) {
            bufferedPosition = duration;
            _syncProgress();
          }
          _applyDetectedDuration(value);
        }
        _watchNearEnd();
        notifyListeners();
      }),
      audioService.completedStream.listen((_) {
        unawaited(_handleCompletion());
      }),
      audioService.errorStream.listen((message) {
        isPlaying = false;
        _hasOpenSource = false;
        errorText = message.isEmpty ? '播放失败，请稍后重试。' : message;
        notifyListeners();
      }),
      audioService.technicalNoticeStream.listen((message) {
        if (!showTechnicalPlaybackNotices) return;
        _showPlaybackNotice(message);
        notifyListeners();
      }),
    ];
  }

  final AudioPlayerService audioService;
  final Future<Song> Function(Song song)? resolveSong;
  final String? Function()? preferredQuality;
  final RecentSongsService? recentSongsService;
  final PlaybackStateService? playbackStateService;
  final MusicRepository? repository;
  void Function(Song song, Duration duration)? onDurationDetected;
  int _climaxRequestEpoch = 0;
  late final List<StreamSubscription<Object?>> _subscriptions;

  List<Song> queue = const [];
  PlaybackMode playbackMode = PlaybackMode.sequence;
  Song? currentSong;
  bool isPlaying = false;
  bool isPreparing = false;
  Duration position = Duration.zero;
  Duration bufferedPosition = Duration.zero;
  Duration duration = Duration.zero;
  double volume = 0.78;
  double playbackSpeed = 1.0;

  /// High-frequency progress channel: progress bar and lyrics subscribe to
  /// this instead of the whole controller.
  final ValueNotifier<({Duration position, Duration buffered})> progress =
      ValueNotifier((position: Duration.zero, buffered: Duration.zero));
  String? errorText;
  String? playbackNotice;
  final List<Song> recentSongs = [];
  bool _handlingCompletion = false;
  bool showTechnicalPlaybackNotices;
  Timer? _noticeTimer;
  Timer? _nearEndTimer;
  Timer? _savePlaybackTimer;
  DateTime? _songStartedAt;
  final Random _random = Random();
  final List<String> _shuffleHistory = [];
  final List<String> _shuffleUpcoming = [];
  bool _hasOpenSource = false;
  int _playRequestEpoch = 0;

  int get queueIndex {
    final song = currentSong;
    if (song == null) return -1;
    return queue.indexWhere((item) => item.id == song.id);
  }

  void _syncProgress() {
    progress.value = (position: position, buffered: bufferedPosition);
  }

  void _recordRecentSong(Song song) {
    recentSongs.removeWhere((item) => item.id == song.id);
    recentSongs.insert(0, song);
    if (recentSongs.length > RecentSongsService.maxItems) {
      recentSongs.removeLast();
    }
  }

  Future<void> _handleCompletion() async {
    if (_handlingCompletion || isPreparing || currentSong == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (isPreparing) return;
    final playedLongEnough =
        DateTime.now().difference(_songStartedAt ?? DateTime.now()) >
        const Duration(milliseconds: 700);
    if (!playedLongEnough) return;
    _handlingCompletion = true;
    try {
      await playNext(autoAdvance: true).timeout(const Duration(seconds: 25));
    } catch (_) {
      // 捕获超时或异常，确保状态锁在 finally 中严格复位
    } finally {
      _handlingCompletion = false;
    }
  }

  Future<void> initialize() async {
    final saved = await recentSongsService?.load() ?? const [];
    recentSongs
      ..clear()
      ..addAll(saved);
    final snapshot = await playbackStateService?.load();
    if (snapshot != null) {
      queue = List.unmodifiable(_dedupeSongs(snapshot.queue));
      currentSong = snapshot.currentSong;
      playbackMode = snapshot.playbackMode;
      _shuffleHistory
        ..clear()
        ..addAll(snapshot.shuffleHistory);
      _shuffleUpcoming
        ..clear()
        ..addAll(snapshot.shuffleUpcoming);
      _sanitizeShufflePath();
      position = snapshot.position;
      duration = snapshot.currentSong?.duration ?? Duration.zero;
      bufferedPosition = Duration.zero;
      _syncProgress();
      isPlaying = false;
      isPreparing = false;
      _hasOpenSource = false;
      playbackSpeed = snapshot.playbackSpeed.clamp(0.5, 2.0);
      if (playbackSpeed != 1.0) {
        try {
          await audioService.setSpeed(playbackSpeed);
        } catch (_) {}
      }
      volume = snapshot.volume.clamp(0.0, 1.0);
      try {
        await audioService.setVolume(volume);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<bool> playSong(
    Song song, {
    List<Song>? fromQueue,
    Duration startPosition = Duration.zero,
    bool preserveShufflePath = false,
    bool bypassLocalCache = false,
  }) async {
    _handlingCompletion = false;
    final requestEpoch = ++_playRequestEpoch;
    if (fromQueue != null && fromQueue.isNotEmpty) {
      queue = List.unmodifiable(_dedupeSongs(fromQueue));
    } else if (!queue.any((item) => item.id == song.id)) {
      queue = List.unmodifiable([song]);
    }
    if (playbackMode == PlaybackMode.shuffle && !preserveShufflePath) {
      _startShufflePath(anchorId: song.id);
    }

    final previousSong = currentSong;
    final previousPosition = position;
    final previousBufferedPosition = bufferedPosition;
    final previousDuration = duration;
    final previousWasPlaying = isPlaying || audioService.isPlaying;

    try {
      // Stop an in-flight source switch before resolving the new song. The
      // resolver itself remains uncancelable, so requestEpoch below ensures a
      // stale result can never reopen the old song afterward.
      await audioService.cancelPendingOpen();
      if (requestEpoch != _playRequestEpoch) return false;
      errorText = null;
      playbackNotice = null;
      _noticeTimer?.cancel();
      _nearEndTimer?.cancel();
      currentSong = song;
      position = _safeStartPosition(startPosition, song.duration);
      bufferedPosition = Duration.zero;
      _syncProgress();
      duration = song.duration;
      isPreparing = true;
      _hasOpenSource = false;
      notifyListeners();
      if (!bypassLocalCache &&
          audioService.isEnabled &&
          song.audioUrl.trim().isEmpty) {
        final cached = await audioService.findCachedAudio(
          song,
          preferredQuality: preferredQuality?.call(),
        );
        if (requestEpoch != _playRequestEpoch) return false;
        if (cached != null) {
          final knownFlags = _knownSourceFlags(song);
          var cachedSong = song.copyWith(
            playbackQuality: cached.quality.isNotEmpty
                ? cached.quality
                : song.playbackQuality,
            isSpecialSource:
                knownFlags.isSpecialSource || cached.isSpecialSource,
            isMv: knownFlags.isMv,
          );
          currentSong = cachedSong;
          _replaceSongInQueue(cachedSong);
          _fetchClimaxSegmentsAsync(cachedSong);
          notifyListeners();
          final opened = await audioService.openCached(
            cachedSong,
            cached.file,
            fallbackResolve: resolveSong == null
                ? null
                : () => resolveSong!(song).timeout(const Duration(seconds: 15)),
          );
          if (requestEpoch != _playRequestEpoch) return false;
          if (opened) {
            _hasOpenSource = true;
            cachedSong = await _finalizeOpenedSong(cachedSong);
            _recordRecentSong(cachedSong);
            unawaited(_saveRecentSongs());
            _schedulePlaybackStateSave(immediate: true);
            isPreparing = false;
            notifyListeners();
            return true;
          }
        }
      }

      Song playableSong;
      try {
        playableSong = await (resolveSong?.call(song) ?? Future.value(song))
            .timeout(const Duration(seconds: 15));
      } catch (error, stackTrace) {
        await PlaybackLogService.write('resolve', error, stackTrace);
        rethrow;
      }
      if (requestEpoch != _playRequestEpoch) return false;
      currentSong = playableSong;
      _replaceSongInQueue(playableSong);
      _showPlaybackNotice(playableSong.playbackNotice);

      _fetchClimaxSegmentsAsync(playableSong);

      if (!audioService.isEnabled) {
        isPlaying = true;
        isPreparing = false;
        _hasOpenSource = true;
        _recordRecentSong(playableSong);
        unawaited(_saveRecentSongs());
        _schedulePlaybackStateSave(immediate: true);
        notifyListeners();
        return true;
      }

      notifyListeners();
      try {
        await audioService.open(playableSong);
        if (requestEpoch != _playRequestEpoch) return false;
        _hasOpenSource = true;
        playableSong = await _finalizeOpenedSong(playableSong);
      } catch (error, stackTrace) {
        await PlaybackLogService.write('open', error, stackTrace);
        rethrow;
      }
      // Only a song that actually opened counts as recently played.
      _recordRecentSong(playableSong);
      unawaited(_saveRecentSongs());
      _schedulePlaybackStateSave(immediate: true);
      isPreparing = false;
      notifyListeners();
      return true;
    } on AuthenticationRequiredException {
      if (requestEpoch != _playRequestEpoch) return false;
      _handlePlaybackFailure(
        attemptedSong: song,
        previousSong: previousSong,
        previousPosition: previousPosition,
        previousBufferedPosition: previousBufferedPosition,
        previousDuration: previousDuration,
        previousWasPlaying: previousWasPlaying,
        message: '登录后即可播放在线歌曲',
      );
      return false;
    } on KugouApiException catch (error) {
      if (requestEpoch != _playRequestEpoch) return false;
      _handlePlaybackFailure(
        attemptedSong: song,
        previousSong: previousSong,
        previousPosition: previousPosition,
        previousBufferedPosition: previousBufferedPosition,
        previousDuration: previousDuration,
        previousWasPlaying: previousWasPlaying,
        message: error.message,
      );
      return false;
    } catch (error) {
      if (requestEpoch != _playRequestEpoch) return false;
      _handlePlaybackFailure(
        attemptedSong: song,
        previousSong: previousSong,
        previousPosition: previousPosition,
        previousBufferedPosition: previousBufferedPosition,
        previousDuration: previousDuration,
        previousWasPlaying: previousWasPlaying,
        message: '播放失败：$error',
      );
      return false;
    }
  }

  /// Re-resolves the current song after a playback setting changes.
  /// The URL is intentionally cleared so a previously resolved or cached
  /// source cannot short-circuit the resolver.
  Future<bool> refreshCurrentSong() async {
    final song = currentSong;
    if (song == null) return false;
    final wasPlaying = isPlaying || audioService.isPlaying;
    final startPosition = position;
    final source = song.copyWith(audioUrl: '');
    final sourceQueue = queue.isEmpty
        ? <Song>[source]
        : queue
              .map(
                (item) =>
                    item.id == song.id ? item.copyWith(audioUrl: '') : item,
              )
              .toList(growable: false);
    final result = await playSong(
      source,
      fromQueue: sourceQueue,
      startPosition: startPosition,
      preserveShufflePath: true,
      bypassLocalCache: true,
    );
    if (!result && currentSong?.id == song.id) {
      currentSong = song;
      duration = song.duration;
      _hasOpenSource =
          song.audioUrl.isNotEmpty || audioService.isPlayingLocalCache;
      isPlaying = wasPlaying;
      _syncProgress();
      if (wasPlaying) unawaited(audioService.play());
      notifyListeners();
      return false;
    }
    if (result && !wasPlaying) {
      await audioService.pause();
      isPlaying = false;
      notifyListeners();
    }
    return result;
  }

  void _fetchClimaxSegmentsAsync(Song playableSong) {
    final climaxRequestEpoch = ++_climaxRequestEpoch;
    if (playableSong.climaxSegments.isNotEmpty ||
        playableSong.hash == null ||
        playableSong.hash!.isEmpty ||
        repository == null) {
      return;
    }
    unawaited(
      repository!.getSongClimax(playableSong.hash!).then((segments) {
        if (climaxRequestEpoch == _climaxRequestEpoch &&
            currentSong?.id == playableSong.id) {
          final validSegments = segments
              .where(
                (segment) =>
                    segment.start > Duration.zero &&
                    segment.start < playableSong.duration &&
                    segment.end >= segment.start,
              )
              .toList(growable: false);
          if (validSegments.isEmpty) return;
          currentSong = currentSong!.copyWith(climaxSegments: validSegments);
          notifyListeners();
        }
      }),
    );
  }

  Future<Song> _finalizeOpenedSong(Song playableSong) async {
    var updated = playableSong;
    final detectedDuration = audioService.currentDuration;
    if (detectedDuration != null && detectedDuration > Duration.zero) {
      // 高潮标记是异步请求的：请求可能在 open() 等待期间完成。
      // 这里必须从 currentSong 保留已回写的片段，不能再用旧的
      // playableSong 覆盖它，否则底栏和播放详情页都会只闪一下标记。
      final loadedSegments = currentSong?.id == updated.id
          ? currentSong!.climaxSegments
          : updated.climaxSegments;
      updated = updated.copyWith(
        duration: detectedDuration,
        climaxSegments: loadedSegments,
      );
      currentSong = updated;
      duration = detectedDuration;
      _replaceSongInQueue(updated);
    }
    if (audioService.isPlayingLocalCache && duration > Duration.zero) {
      bufferedPosition = duration;
      _syncProgress();
    }
    if (playbackSpeed != 1.0) {
      try {
        await audioService.setSpeed(playbackSpeed);
      } catch (_) {}
    }
    if (position > Duration.zero) {
      await audioService.seek(position);
    }
    _songStartedAt = DateTime.now();
    return updated;
  }

  bool preferCloudSource() {
    final song = currentSong;
    if (song == null || !song.isCloud || song.playbackSource != 'catalog') {
      return false;
    }
    currentSong = song.copyWith(playbackSource: 'cloud');
    _replaceSongInQueue(currentSong!);
    notifyListeners();
    unawaited(refreshCurrentSong());
    return true;
  }

  bool preferCatalogSource({bool refresh = true}) {
    final song = currentSong;
    if (song == null || !song.isCloud || song.catalogHash == null) {
      return false;
    }
    if (song.playbackSource == 'catalog') return false;
    currentSong = song.copyWith(playbackSource: 'catalog');
    _replaceSongInQueue(currentSong!);
    notifyListeners();
    if (refresh) unawaited(refreshCurrentSong());
    return true;
  }

  void _applyDetectedDuration(Duration value) {
    final song = currentSong;
    if (song == null || song.duration == value) return;
    final updated = song.copyWith(duration: value);
    currentSong = updated;
    _replaceSongInQueue(updated);
    onDurationDetected?.call(updated, value);
  }

  ({bool isSpecialSource, bool isMv}) _knownSourceFlags(Song song) {
    var isSpecialSource = song.isSpecialSource;
    var isMv = song.isMv;
    for (final item in queue) {
      if (item.id == song.id) {
        isSpecialSource = isSpecialSource || item.isSpecialSource;
        isMv = isMv || item.isMv;
      }
    }
    for (final item in recentSongs) {
      if (item.id == song.id) {
        isSpecialSource = isSpecialSource || item.isSpecialSource;
        isMv = isMv || item.isMv;
      }
    }
    return (isSpecialSource: isSpecialSource, isMv: isMv);
  }

  void _replaceSongInQueue(Song song) {
    final index = queue.indexWhere((item) => item.id == song.id);
    if (index < 0) return;
    final updated = List<Song>.of(queue)..[index] = song;
    queue = List.unmodifiable(updated);
  }

  void _handlePlaybackFailure({
    required Song attemptedSong,
    required Song? previousSong,
    required Duration previousPosition,
    required Duration previousBufferedPosition,
    required Duration previousDuration,
    required bool previousWasPlaying,
    required String message,
  }) {
    isPreparing = false;
    errorText = '${attemptedSong.title}：$message';
    if (previousSong != null && previousWasPlaying) {
      currentSong = previousSong;
      position = previousPosition;
      bufferedPosition = previousBufferedPosition;
      duration = previousDuration;
      isPlaying = true;
      _hasOpenSource = true;
      // A superseded request pauses the old source immediately. Resume it if
      // resolving the replacement fails so failure recovery keeps its prior
      // behavior.
      unawaited(audioService.play());
    } else {
      currentSong = attemptedSong;
      position = Duration.zero;
      bufferedPosition = Duration.zero;
      duration = attemptedSong.duration;
      isPlaying = false;
      _hasOpenSource = false;
    }
    _syncProgress();
    _schedulePlaybackStateSave();
    notifyListeners();
  }

  void cyclePlaybackMode() {
    final values = PlaybackMode.values;
    final nextIndex = (values.indexOf(playbackMode) + 1) % values.length;
    playbackMode = values[nextIndex];
    if (playbackMode == PlaybackMode.shuffle) {
      _startShufflePath(anchorId: currentSong?.id);
    } else {
      _clearShufflePath();
    }
    _schedulePlaybackStateSave(immediate: true);
    notifyListeners();
  }

  void setPlaybackMode(PlaybackMode mode) {
    if (playbackMode == mode) return;
    playbackMode = mode;
    if (mode == PlaybackMode.shuffle) {
      _startShufflePath(anchorId: currentSong?.id);
    } else {
      _clearShufflePath();
    }
    _schedulePlaybackStateSave(immediate: true);
    notifyListeners();
  }

  void setTechnicalPlaybackNoticesEnabled(bool value) {
    if (showTechnicalPlaybackNotices == value) return;
    showTechnicalPlaybackNotices = value;
    if (!value &&
        (playbackNotice == '已使用本地缓存' || playbackNotice == '本地缓存不可用，已切换在线播放')) {
      playbackNotice = null;
      _noticeTimer?.cancel();
      notifyListeners();
    }
  }

  void replaceQueue(List<Song> songs, {Song? current}) {
    queue = List.unmodifiable(_dedupeSongs(songs));
    if (current != null && !queue.any((item) => item.id == current.id)) {
      queue = List.unmodifiable([current, ...queue]);
    }
    if (playbackMode == PlaybackMode.shuffle) {
      _startShufflePath(anchorId: currentSong?.id ?? current?.id);
    }
    _schedulePlaybackStateSave();
    notifyListeners();
  }

  /// Plays all songs in [songs]. If currently in [PlaybackMode.shuffle], picks
  /// a random song to start immediately instead of starting from songs.first.
  Future<bool> playAll(List<Song> songs) async {
    if (songs.isEmpty) return false;
    Song startSong = songs.first;
    if (playbackMode == PlaybackMode.shuffle) {
      startSong = songs[_random.nextInt(songs.length)];
    }
    return playSong(startSong, fromQueue: songs);
  }

  void appendQueue(List<Song> songs) {
    if (songs.isEmpty) return;
    queue = List.unmodifiable(_dedupeSongs([...queue, ...songs]));
    if (playbackMode == PlaybackMode.shuffle) {
      _startShufflePath(anchorId: currentSong?.id);
    }
    _schedulePlaybackStateSave();
    notifyListeners();
  }

  Future<void> playQueueSong(Song song) async {
    if (playbackMode == PlaybackMode.shuffle && currentSong?.id != song.id) {
      _recordManualShuffleSelection(song.id);
      await playSong(
        song,
        fromQueue: queue.isEmpty ? [song] : queue,
        preserveShufflePath: true,
      );
      return;
    }
    await playSong(song, fromQueue: queue.isEmpty ? [song] : queue);
  }

  /// 临时插播单曲并立即播放。
  ///
  /// 若 [song] 尚未在当前播放队列中，将其插入至当前歌曲的紧邻下一位（若队列为空则作为首曲），
  /// 并立即启动播放，同时完整保留用户原有的播放队列上下文；
  /// 当该插播单曲播放完毕后，播放器将自然过渡至原歌单的后续歌曲继续播放。
  Future<bool> insertAndPlaySong(Song song) async {
    if (currentSong?.id == song.id) {
      if (isPlaying) {
        await togglePlay();
        return true;
      }
      return playSong(song, fromQueue: queue.isEmpty ? [song] : queue);
    }

    final currentIndex = queue.indexWhere((item) => item.id == currentSong?.id);
    final songIndex = queue.indexWhere((item) => item.id == song.id);

    List<Song> newQueue;
    if (songIndex >= 0) {
      newQueue = queue;
    } else if (queue.isEmpty) {
      newQueue = [song];
    } else if (currentIndex >= 0 && currentIndex < queue.length) {
      newQueue = [
        ...queue.sublist(0, currentIndex + 1),
        song,
        ...queue.sublist(currentIndex + 1),
      ];
    } else {
      newQueue = [song, ...queue];
    }

    if (playbackMode == PlaybackMode.shuffle) {
      queue = List.unmodifiable(_dedupeSongs(newQueue));
      _recordManualShuffleSelection(song.id);
      return playSong(song, fromQueue: queue, preserveShufflePath: true);
    }

    return playSong(song, fromQueue: newQueue);
  }

  Future<void> removeFromQueue(Song song) async {
    final currentIndex = queue.indexWhere((item) => item.id == song.id);
    final wasCurrent = currentSong?.id == song.id;
    final nextQueue = queue.where((item) => item.id != song.id).toList();
    queue = List.unmodifiable(nextQueue);
    _sanitizeShufflePath();
    _schedulePlaybackStateSave();
    notifyListeners();
    if (!wasCurrent) return;
    if (queue.isEmpty) {
      await audioService.pause();
      currentSong = null;
      isPlaying = false;
      position = Duration.zero;
      bufferedPosition = Duration.zero;
      duration = Duration.zero;
      _syncProgress();
      _hasOpenSource = false;
      _schedulePlaybackStateSave(immediate: true);
      notifyListeners();
      return;
    }
    if (playbackMode == PlaybackMode.shuffle) {
      await _playShuffleNext();
      return;
    }
    final nextIndex = currentIndex >= 0 && currentIndex < queue.length
        ? currentIndex
        : 0;
    await playSong(queue[nextIndex], fromQueue: queue);
  }

  Future<void> removeMvSongsFromQueue() async {
    final hasMvInQueue = queue.any((item) => item.isMv);
    final isCurrentMv = currentSong?.isMv == true;
    if (!hasMvInQueue && !isCurrentMv) return;

    final nextQueue = queue.where((item) => !item.isMv).toList();
    queue = List.unmodifiable(nextQueue);
    _sanitizeShufflePath();
    _schedulePlaybackStateSave();
    notifyListeners();

    if (isCurrentMv) {
      if (queue.isEmpty) {
        _noticeTimer?.cancel();
        _nearEndTimer?.cancel();
        await audioService.pause();
        currentSong = null;
        isPlaying = false;
        isPreparing = false;
        position = Duration.zero;
        bufferedPosition = Duration.zero;
        duration = Duration.zero;
        _syncProgress();
        _hasOpenSource = false;
        _schedulePlaybackStateSave(immediate: true);
        notifyListeners();
      } else {
        if (playbackMode == PlaybackMode.shuffle) {
          await _playShuffleNext();
        } else {
          await playSong(queue.first, fromQueue: queue);
        }
      }
    }
  }

  void clearQueue() {
    final song = currentSong;
    queue = song == null ? const [] : List.unmodifiable([song]);
    _startShufflePath(anchorId: song?.id);
    _schedulePlaybackStateSave(immediate: true);
    notifyListeners();
  }

  Future<void> clearAccountState() async {
    _handlingCompletion = false;
    _noticeTimer?.cancel();
    _nearEndTimer?.cancel();
    await audioService.pause();
    queue = const [];
    _clearShufflePath();
    currentSong = null;
    isPlaying = false;
    isPreparing = false;
    position = Duration.zero;
    bufferedPosition = Duration.zero;
    duration = Duration.zero;
    _syncProgress();
    errorText = null;
    playbackNotice = null;
    recentSongs.clear();
    _hasOpenSource = false;
    unawaited(_saveRecentSongs());
    await playbackStateService?.clear();
    notifyListeners();
  }

  void _watchNearEnd() {
    final song = currentSong;
    if (!isPlaying ||
        isPreparing ||
        song == null ||
        duration <= Duration.zero) {
      _nearEndTimer?.cancel();
      return;
    }

    final remaining = duration - position;
    if (remaining > const Duration(milliseconds: 1500)) {
      _nearEndTimer?.cancel();
      return;
    }

    if (_nearEndTimer?.isActive ?? false) return;
    final songId = song.id;
    _nearEndTimer = Timer(const Duration(milliseconds: 1700), () {
      if (currentSong?.id != songId ||
          !isPlaying ||
          isPreparing ||
          duration <= Duration.zero) {
        return;
      }
      final latestRemaining = duration - position;
      if (latestRemaining <= const Duration(milliseconds: 1500)) {
        unawaited(_handleCompletion());
      }
    });
  }

  Future<void> _saveRecentSongs() async {
    try {
      await recentSongsService?.save(recentSongs);
    } catch (error, stackTrace) {
      await PlaybackLogService.write('recent-songs', error, stackTrace);
    }
  }

  void _showPlaybackNotice(String? message) {
    _noticeTimer?.cancel();
    playbackNotice = message == null || message.isEmpty ? null : message;
    if (playbackNotice == null) return;
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      playbackNotice = null;
      notifyListeners();
    });
  }

  Future<void> togglePlay() async {
    final song = currentSong;
    if (song == null) return;

    if (isPlaying) {
      await audioService.pause();
      if (!audioService.isEnabled) {
        isPlaying = false;
        _schedulePlaybackStateSave(immediate: true);
        notifyListeners();
      }
      return;
    }

    if (audioService.isCompleted) {
      await playSong(
        song,
        fromQueue: queue.isEmpty ? [song] : queue,
        preserveShufflePath: playbackMode == PlaybackMode.shuffle,
      );
      return;
    }

    if (_hasOpenSource &&
        (song.audioUrl.isNotEmpty || audioService.isPlayingLocalCache)) {
      unawaited(audioService.play());
      return;
    }

    await playSong(
      song,
      fromQueue: queue.isEmpty ? [song] : queue,
      startPosition: position,
      preserveShufflePath: playbackMode == PlaybackMode.shuffle,
    );
    if (!audioService.isEnabled) {
      isPlaying = true;
      notifyListeners();
    }
  }

  Future<void> playPrevious() async {
    if (playbackMode == PlaybackMode.shuffle) {
      await _playShufflePrevious();
      return;
    }
    await _playOffset(-1);
  }

  Future<void> playNext({bool autoAdvance = false}) async {
    if (autoAdvance && playbackMode == PlaybackMode.repeatOne) {
      final song = currentSong;
      if (song != null) await playSong(song, fromQueue: queue);
      return;
    }
    await _playOffset(1, autoAdvance: autoAdvance);
  }

  Future<void> _playOffset(int offset, {bool autoAdvance = false}) async {
    if (playbackMode == PlaybackMode.shuffle && offset > 0) {
      await _playShuffleNext();
      return;
    }
    final song = currentSong;
    if (song == null || queue.isEmpty) return;
    final currentIndex = queue.indexWhere((item) => item.id == song.id);
    if (currentIndex < 0) return;
    var sourceIndex = currentIndex;
    for (var attempt = 0; attempt < queue.length; attempt++) {
      final targetIndex = _targetIndex(sourceIndex, offset, autoAdvance);
      if (targetIndex == null) {
        await _stopAtQueueEnd();
        return;
      }
      final requestEpoch = _playRequestEpoch + 1;
      final played = await playSong(queue[targetIndex], fromQueue: queue);
      if (requestEpoch != _playRequestEpoch) return;
      if (played) return;
      if (autoAdvance) {
        final errorMsg = errorText ?? '';
        final isCopyrightIssue =
            errorMsg.contains('版权') ||
            errorMsg.contains('付费') ||
            errorMsg.contains('无版权');
        if (!isCopyrightIssue) {
          // 网络超时等非版权错误，停留在当前歌曲等待用户重试，不擅自连续跳歌
          return;
        }
      }
      sourceIndex = targetIndex;
    }
    await _stopAtQueueEnd();
  }

  Future<void> _stopAtQueueEnd() async {
    await audioService.pause();
    _nearEndTimer?.cancel();
    isPlaying = false;
    position = duration;
    _syncProgress();
    _hasOpenSource = false;
    _schedulePlaybackStateSave(immediate: true);
    notifyListeners();
  }

  Future<void> _playShuffleNext() async {
    final current = currentSong;
    if (current == null || queue.length <= 1) return;
    _sanitizeShufflePath();
    if (_shuffleUpcoming.isEmpty) {
      _refillShuffleUpcoming(excluding: current.id);
    }
    if (_shuffleUpcoming.isEmpty) return;
    while (_shuffleUpcoming.isNotEmpty) {
      final targetId = _shuffleUpcoming.removeAt(0);
      final target = _songForId(targetId);
      if (target == null) continue;
      final requestEpoch = _playRequestEpoch + 1;
      // Record the listening path when the user chooses the target, not after
      // its network source finishes opening. A superseded rapid request is
      // still a real navigation step and must remain available to Previous.
      _shuffleHistory.add(current.id);
      final played = await playSong(
        target,
        fromQueue: queue,
        preserveShufflePath: true,
      );
      if (requestEpoch != _playRequestEpoch) return;
      if (!played) {
        if (_shuffleHistory.isNotEmpty && _shuffleHistory.last == current.id) {
          _shuffleHistory.removeLast();
        }
        continue;
      }
      return;
    }
    await _stopAtQueueEnd();
  }

  Future<void> _playShufflePrevious() async {
    final current = currentSong;
    if (current == null || _shuffleHistory.isEmpty) return;
    _sanitizeShufflePath();
    if (_shuffleHistory.isEmpty) return;
    final targetId = _shuffleHistory.removeLast();
    final target = _songForId(targetId);
    if (target == null) {
      await _playShufflePrevious();
      return;
    }
    _shuffleUpcoming
      ..remove(targetId)
      ..remove(current.id)
      ..insert(0, current.id);
    final requestEpoch = _playRequestEpoch + 1;
    final played = await playSong(
      target,
      fromQueue: queue,
      preserveShufflePath: true,
    );
    if (requestEpoch != _playRequestEpoch) return;
    if (!played) _shuffleHistory.add(targetId);
  }

  int? _targetIndex(int currentIndex, int offset, bool autoAdvance) {
    if (queue.length == 1) {
      return playbackMode == PlaybackMode.repeatAll ||
              playbackMode == PlaybackMode.repeatOne
          ? 0
          : null;
    }
    final raw = currentIndex + offset;
    if (raw >= 0 && raw < queue.length) return raw;
    if (playbackMode == PlaybackMode.repeatAll || !autoAdvance) {
      return (raw + queue.length) % queue.length;
    }
    return null;
  }

  Future<void> seekByRatio(double ratio) async {
    final safeRatio = ratio.clamp(0.0, 1.0);
    final target = duration * safeRatio;
    await seek(target);
  }

  Future<void> seek(Duration target) async {
    final safeTarget = duration > Duration.zero && target > duration
        ? duration
        : target;
    position = safeTarget < Duration.zero ? Duration.zero : safeTarget;
    _syncProgress();
    _schedulePlaybackStateSave();
    notifyListeners();
    if (audioService.isCompleted && currentSong != null) {
      await playSong(
        currentSong!,
        fromQueue: queue.isEmpty ? [currentSong!] : queue,
        startPosition: position,
        preserveShufflePath: playbackMode == PlaybackMode.shuffle,
      );
      return;
    }
    await audioService.seek(position);
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if ((volume - clamped).abs() < 0.0001) return;
    volume = clamped;
    notifyListeners();
    await audioService.setVolume(volume);
    _schedulePlaybackStateSave();
  }

  Future<void> setPlaybackSpeed(double value) async {
    final clamped = value.clamp(0.5, 2.0).toDouble();
    if (playbackSpeed == clamped) return;
    playbackSpeed = clamped;
    notifyListeners();
    await audioService.setSpeed(clamped);
    _schedulePlaybackStateSave(immediate: true);
  }

  void _schedulePlaybackStateSave({bool immediate = false}) {
    if (playbackStateService == null) return;
    if (!immediate && (_savePlaybackTimer?.isActive ?? false)) return;
    if (immediate) _savePlaybackTimer?.cancel();
    final delay = immediate ? Duration.zero : const Duration(seconds: 2);
    _savePlaybackTimer = Timer(delay, () {
      unawaited(_savePlaybackState());
    });
  }

  Future<void> flushPlaybackState() async {
    _savePlaybackTimer?.cancel();
    await _savePlaybackState();
  }

  Future<void> _savePlaybackState() async {
    try {
      await playbackStateService?.save(
        PlaybackSnapshot(
          queue: queue,
          currentSong: currentSong,
          position: position,
          playbackMode: playbackMode,
          shuffleHistory: List.unmodifiable(_shuffleHistory),
          shuffleUpcoming: List.unmodifiable(_shuffleUpcoming),
          playbackSpeed: playbackSpeed,
          volume: volume,
        ),
      );
    } catch (error, stackTrace) {
      await PlaybackLogService.write('playback-state', error, stackTrace);
    }
  }

  void updateSongFavorite(Song song, bool liked) {
    bool sameSong(Song item) {
      if (item.id.isNotEmpty &&
          item.id.toLowerCase() == song.id.toLowerCase()) {
        return true;
      }
      if (item.isCloud && song.isCloud) {
        if (item.fileId != null && song.fileId != null) {
          return item.fileId == song.fileId;
        }
        return false;
      }
      final itemHash = item.hash?.trim().toLowerCase();
      final songHash = song.hash?.trim().toLowerCase();
      if (itemHash != null &&
          itemHash.isNotEmpty &&
          songHash != null &&
          songHash.isNotEmpty &&
          itemHash == songHash) {
        return true;
      }
      final itemCat = item.catalogHash?.trim().toLowerCase();
      final songCat = song.catalogHash?.trim().toLowerCase();
      if (itemCat != null &&
          itemCat.isNotEmpty &&
          songCat != null &&
          songCat.isNotEmpty &&
          itemCat == songCat) {
        return true;
      }
      if (itemCat != null &&
          itemCat.isNotEmpty &&
          songHash != null &&
          songHash.isNotEmpty &&
          itemCat == songHash) {
        return true;
      }
      if (songCat != null &&
          songCat.isNotEmpty &&
          itemHash != null &&
          itemHash.isNotEmpty &&
          songCat == itemHash) {
        return true;
      }
      if (item.albumAudioId != null &&
          item.albumAudioId != 0 &&
          song.albumAudioId != null &&
          song.albumAudioId != 0 &&
          item.albumAudioId == song.albumAudioId) {
        return true;
      }
      return item.title.trim().toLowerCase() ==
              song.title.trim().toLowerCase() &&
          item.artist.trim().toLowerCase() == song.artist.trim().toLowerCase();
    }

    if (currentSong != null && sameSong(currentSong!)) {
      currentSong = currentSong!.copyWith(liked: liked);
    }
    queue = List.unmodifiable([
      for (final item in queue)
        sameSong(item) ? item.copyWith(liked: liked) : item,
    ]);
    for (var index = 0; index < recentSongs.length; index++) {
      if (sameSong(recentSongs[index])) {
        recentSongs[index] = recentSongs[index].copyWith(liked: liked);
      }
    }
    notifyListeners();
  }

  void _startShufflePath({String? anchorId}) {
    _clearShufflePath();
    if (playbackMode != PlaybackMode.shuffle || queue.length <= 1) return;
    _refillShuffleUpcoming(excluding: anchorId);
  }

  void _recordManualShuffleSelection(String targetId) {
    final current = currentSong;
    if (current != null && current.id != targetId) {
      _shuffleHistory.add(current.id);
    }
    _shuffleUpcoming
      ..clear()
      ..addAll(queue.map((song) => song.id).where((id) => id != targetId));
    _shuffleUpcoming.shuffle(_random);
  }

  void _refillShuffleUpcoming({String? excluding}) {
    _shuffleUpcoming
      ..clear()
      ..addAll(queue.map((song) => song.id).where((id) => id != excluding));
    _shuffleUpcoming.shuffle(_random);
  }

  void _sanitizeShufflePath() {
    final validIds = queue.map((song) => song.id).toSet();
    _shuffleHistory.removeWhere((id) => !validIds.contains(id));
    _shuffleUpcoming.removeWhere((id) => !validIds.contains(id));
    final currentId = currentSong?.id;
    if (currentId != null) _shuffleUpcoming.remove(currentId);
  }

  void _clearShufflePath() {
    _shuffleHistory.clear();
    _shuffleUpcoming.clear();
  }

  Song? _songForId(String id) {
    for (final song in queue) {
      if (song.id == id) return song;
    }
    return null;
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _noticeTimer?.cancel();
    _nearEndTimer?.cancel();
    _savePlaybackTimer?.cancel();
    unawaited(_savePlaybackState());
    progress.dispose();
    audioService.dispose();
    super.dispose();
  }
}

List<Song> _dedupeSongs(List<Song> songs) {
  final seen = <String>{};
  return [
    for (final song in songs)
      if (seen.add(song.id)) song,
  ];
}

Duration _safeStartPosition(Duration value, Duration duration) {
  if (value <= Duration.zero) return Duration.zero;
  if (duration <= Duration.zero) return value;
  final latestSafe = duration - const Duration(seconds: 2);
  if (latestSafe <= Duration.zero) return Duration.zero;
  return value > latestSafe ? latestSafe : value;
}
