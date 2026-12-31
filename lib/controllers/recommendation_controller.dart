import 'package:flutter/foundation.dart';

import '../data/music_repository.dart';
import 'dart:async';

import '../models/artist_directory.dart';
import '../models/personal_fm_batch.dart';
import '../models/rank_chart_item.dart';
import '../models/song.dart';
import '../services/app_preferences_service.dart';
import '../services/kugou_api_client.dart';

class RecommendationController extends ChangeNotifier {
  RecommendationController(
    this.repository, {
    AppPreferencesService? preferences,
  }) : _preferences = preferences ?? AppPreferencesService();

  final MusicRepository repository;
  final AppPreferencesService _preferences;

  static const String _prefSelectedRankId = 'selected_rank_id';
  static const int _defaultRankId = 8888; // TOP500

  int selectedTab = 0;
  int artistType = 0;
  int artistSexType = 0;
  String artistLetter = '全部';
  ArtistDirectory? artistDirectory;
  bool loadingArtists = false;
  String? artistError;
  int _artistRequestVersion = 0;

  void selectTab(int tab) {
    if (selectedTab == tab) return;
    selectedTab = tab;
    notifyListeners();
    if (tab == 1 && artistDirectory == null) loadArtists();
  }

  void selectArtistType(int value) {
    if (artistType == value) return;
    artistType = value;
    artistLetter = '全部';
    loadArtists();
  }

  void selectArtistSexType(int value) {
    if (artistSexType == value) return;
    artistSexType = value;
    artistLetter = '全部';
    loadArtists();
  }

  void selectArtistLetter(String letter) {
    if (artistLetter == letter) return;
    artistLetter = letter;
    notifyListeners();
  }

  final Map<String, ArtistDirectory> _artistCache = {};

  String get _currentCacheKey => '$artistType:$artistSexType';

  void invalidateArtistDirectory() {
    _artistRequestVersion++;
    _artistCache.clear();
    artistDirectory = null;
    artistError = null;
    loadingArtists = false;
    if (selectedTab == 1) {
      loadArtists(refresh: true);
    } else {
      notifyListeners();
    }
  }

  Future<void> loadArtists({bool refresh = false}) async {
    final cacheKey = _currentCacheKey;
    if (!refresh && _artistCache.containsKey(cacheKey)) {
      artistDirectory = _artistCache[cacheKey];
      artistError = null;
      loadingArtists = false;
      notifyListeners();
      return;
    }
    final request = ++_artistRequestVersion;
    loadingArtists = true;
    artistError = null;
    notifyListeners();
    try {
      final result = await repository.getArtistDirectory(
        type: artistType,
        sexType: artistSexType,
      );
      if (request != _artistRequestVersion) return;
      _artistCache[cacheKey] = result;
      artistDirectory = result;
      if (result.groups.isEmpty) artistError = '暂时没有找到歌手';
    } catch (_) {
      if (request != _artistRequestVersion) return;
      artistError = '歌手列表加载失败，请稍后重试';
    } finally {
      if (request == _artistRequestVersion) {
        loadingArtists = false;
        notifyListeners();
      }
    }
  }

  List<RankChartItem> allRanks = const [];
  RankChartItem? activeRank;
  List<Song> activeRankSongs = const [];
  bool loadingActiveRank = false;
  String? activeRankError;
  int _activeRankRequestVersion = 0;
  String? _rankLoadedDate;

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  List<RankChartItem> get featuredRanks => allRanks;
  bool get loadingRanks => loadingActiveRank;
  String? get ranksError => activeRankError;

  Future<void> initActiveRank({bool refresh = false}) async {
    final today = _todayKey();
    final shouldRefresh = refresh || _rankLoadedDate != today;
    if (activeRank != null && !shouldRefresh && activeRankSongs.isNotEmpty) {
      return;
    }
    final request = ++_activeRankRequestVersion;
    loadingActiveRank = true;
    activeRankError = null;
    notifyListeners();

    try {
      if (allRanks.isEmpty || shouldRefresh) {
        allRanks = await repository.getAllRanks();
      }

      int targetRankId = _defaultRankId;
      final stored = await _preferences.read(_prefSelectedRankId);
      if (stored is int) {
        targetRankId = stored;
      } else if (stored is String) {
        targetRankId = int.tryParse(stored) ?? _defaultRankId;
      }

      RankChartItem? matched;
      for (final r in allRanks) {
        if (r.rankId == targetRankId) {
          matched = r;
          break;
        }
      }
      if (matched == null && allRanks.isNotEmpty) {
        matched = allRanks.first;
      }
      activeRank = matched;

      if (matched != null) {
        final songs = await repository.getRankSongs(
          matched.rankId,
          pageSize: 50,
        );
        if (request != _activeRankRequestVersion) return;
        activeRankSongs = songs;
        if (songs.isNotEmpty) _rankLoadedDate = today;
      } else {
        activeRankSongs = const [];
      }
    } catch (_) {
      if (request != _activeRankRequestVersion) return;
      activeRankError = '榜单歌曲加载失败，请稍后重试';
    } finally {
      if (request == _activeRankRequestVersion) {
        loadingActiveRank = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectRank(RankChartItem rank) async {
    activeRank = rank;
    await _preferences.write(_prefSelectedRankId, rank.rankId);
    final request = ++_activeRankRequestVersion;
    loadingActiveRank = true;
    activeRankError = null;
    notifyListeners();

    try {
      final songs = await repository.getRankSongs(rank.rankId, pageSize: 50);
      if (request != _activeRankRequestVersion) return;
      activeRankSongs = songs;
    } catch (_) {
      if (request != _activeRankRequestVersion) return;
      activeRankError = '榜单歌曲加载失败，请稍后重试';
    } finally {
      if (request == _activeRankRequestVersion) {
        loadingActiveRank = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadFeaturedRanks({bool refresh = false}) =>
      initActiveRank(refresh: refresh);

  Future<List<Song>> getRankSongs(int rankId) =>
      repository.getRankSongs(rankId);

  List<Song> dailySongs = const [];
  List<Song> fmSongs = const [];
  bool loadingDaily = false;
  bool loadingFm = false;
  String? dailyError;
  String? fmError;
  String fmMode = 'normal';
  int fmSongPoolId = 0;
  int _fmRequestVersion = 0;
  String? _dailyLoadedDate;
  String _fmMarkList = '';
  int _fmSyncPoint = 0;
  final Map<String, String> _fmCurMarks = {};
  final List<String> _fmLikedHashes = [];
  final Set<String> _fmSeenKeys = {};
  final Set<String> _fmDislikedKeys = {};
  bool _fmHasLoggedIn = false;

  static const int _maxFmSeenKeys = 300;
  static const int _maxFmCurMarks = 240;

  Future<void> loadDaily({bool refresh = false}) async {
    final today = _todayKey();
    final shouldRefresh = refresh || _dailyLoadedDate != today;
    unawaited(initActiveRank(refresh: shouldRefresh));
    if (loadingDaily || (!shouldRefresh && dailySongs.isNotEmpty)) return;
    loadingDaily = true;
    dailyError = null;
    notifyListeners();
    try {
      dailySongs = await repository.getDailyRecommendations();
      if (dailySongs.isEmpty) {
        dailyError = '今天的推荐暂时还没准备好';
      } else {
        _dailyLoadedDate = today;
      }
    } on AuthenticationRequiredException {
      dailyError = '登录后即可获取每日推荐';
    } catch (_) {
      dailyError = '获取每日推荐失败，请稍后重试';
    } finally {
      loadingDaily = false;
      notifyListeners();
    }
  }

  Future<Song?> startFm({Song? contextSong, String? action}) async {
    if (loadingFm) return null;
    final requestVersion = ++_fmRequestVersion;
    final effectiveAction =
        action ?? (!_fmHasLoggedIn || fmSongs.isEmpty ? 'login' : 'play');
    loadingFm = true;
    fmError = null;
    notifyListeners();
    try {
      final batch = await repository.getPersonalFmBatch(
        action: effectiveAction,
        contextSong: contextSong,
        mode: fmMode,
        songPoolId: fmSongPoolId,
        remainSongCount: fmSongs.length,
        curMark: contextSong == null
            ? null
            : _fmCurMarks[_songKey(contextSong)],
        markList: _fmMarkList.isNotEmpty ? _fmMarkList : null,
        newSyncPoint: effectiveAction == 'login' && _fmSyncPoint > 0
            ? _fmSyncPoint
            : null,
        hashLikeList: List.unmodifiable(_fmLikedHashes),
      );
      if (requestVersion != _fmRequestVersion) return null;
      _fmHasLoggedIn = true;
      _applyFmBatchSync(batch);
      final additions = _mergeIncomingFmSongs(
        batch.songs,
        allowSeenFallback: true,
      );
      if (fmSongs.isEmpty || effectiveAction == 'garbage') {
        fmSongs = additions;
      } else {
        fmSongs = [...fmSongs, ...additions];
      }
      if (fmSongs.isEmpty) fmError = '暂时没有可播放的私人 FM';
      return fmSongs.isEmpty ? null : fmSongs.first;
    } on AuthenticationRequiredException {
      fmError = '登录后即可开启私人 FM';
      return null;
    } catch (_) {
      fmError = '私人 FM 暂时不可用，请稍后重试';
      return null;
    } finally {
      if (requestVersion == _fmRequestVersion) {
        loadingFm = false;
        notifyListeners();
      }
    }
  }

  Future<Song?> dislikeFm(Song current, {int playtimeSeconds = 0}) async {
    final currentKey = _songKey(current);
    _fmDislikedKeys.add(currentKey);
    _recordFmSeenKey(currentKey);
    fmSongs = fmSongs.where((song) => song.id != current.id).toList();
    final requestVersion = ++_fmRequestVersion;
    loadingFm = true;
    fmError = null;
    notifyListeners();
    try {
      final batch = await repository.getPersonalFmBatch(
        action: 'garbage',
        contextSong: current,
        playtimeSeconds: playtimeSeconds,
        mode: fmMode,
        songPoolId: fmSongPoolId,
        remainSongCount: fmSongs.length,
        curMark: _fmCurMarks[currentKey],
        markList: _fmMarkList.isNotEmpty ? _fmMarkList : null,
        hashLikeList: List.unmodifiable(_fmLikedHashes),
      );
      if (requestVersion != _fmRequestVersion) return null;
      _applyFmBatchSync(batch);
      final additions = _mergeIncomingFmSongs(
        batch.songs,
        allowSeenFallback: fmSongs.isEmpty,
      );
      fmSongs = [...fmSongs, ...additions];
      if (fmSongs.isEmpty) fmError = '暂时没有可播放的私人 FM';
      return fmSongs.isEmpty ? null : fmSongs.first;
    } on AuthenticationRequiredException {
      fmError = '登录后即可开启私人 FM';
      return fmSongs.isEmpty ? null : fmSongs.first;
    } catch (_) {
      fmError = '私人 FM 暂时不可用，请稍后重试';
      return fmSongs.isEmpty ? null : fmSongs.first;
    } finally {
      if (requestVersion == _fmRequestVersion) {
        loadingFm = false;
        notifyListeners();
      }
    }
  }

  Future<void> reportFmLikeFeedback(Song song, {required bool liked}) async {
    if (!isFmSong(song)) return;
    final hash = song.hash?.trim().toLowerCase() ?? '';
    if (hash.isNotEmpty) {
      if (liked) {
        if (!_fmLikedHashes.contains(hash)) _fmLikedHashes.add(hash);
      } else {
        _fmLikedHashes.remove(hash);
      }
    }
    try {
      final batch = await repository.getPersonalFmBatch(
        action: liked ? 'click_red' : 'cancel_red',
        contextSong: song,
        mode: fmMode,
        songPoolId: fmSongPoolId,
        remainSongCount: fmSongs.length,
        curMark: _fmCurMarks[_songKey(song)],
        markList: _fmMarkList.isNotEmpty ? _fmMarkList : null,
        hashLikeList: List.unmodifiable(_fmLikedHashes),
      );
      _applyFmBatchSync(batch);
    } catch (_) {
      // 红心同步属于推荐画像增强，不打断用户当前操作。
    }
  }

  Future<Song?> nextFm(Song? current, {bool dislike = false}) async {
    if (current != null) {
      if (dislike) {
        return dislikeFm(current);
      }
      _recordFmSeenKey(_songKey(current));
      fmSongs = fmSongs.where((song) => song.id != current.id).toList();
      notifyListeners();
    }
    if (fmSongs.isNotEmpty) return fmSongs.first;
    return startFm(contextSong: current, action: 'play');
  }

  Future<Song?> restartFm() async {
    _fmRequestVersion++;
    fmSongs = const [];
    fmError = null;
    loadingFm = false;
    _fmHasLoggedIn = false;
    notifyListeners();
    return startFm(action: 'login');
  }

  bool isFmSong(Song song) => fmSongs.any((item) => item.id == song.id);

  Future<List<Song>> syncFmPlayback(
    Song current, {
    Song? previousSong,
    int playtimeSeconds = 0,
    bool isOverplay = false,
  }) async {
    _recordFmSeenKey(_songKey(current));
    if (previousSong != null) {
      _recordFmSeenKey(_songKey(previousSong));
    }
    final index = fmSongs.indexWhere((song) => song.id == current.id);
    if (index < 0) return const [];
    if (index > 0) {
      fmSongs = fmSongs.sublist(index);
      notifyListeners();
    }
    if (fmSongs.length > 2 || loadingFm) return const [];

    final requestVersion = ++_fmRequestVersion;
    final contextSong = previousSong ?? current;
    loadingFm = true;
    notifyListeners();
    try {
      final batch = await repository.getPersonalFmBatch(
        action: 'play',
        contextSong: contextSong,
        playtimeSeconds: playtimeSeconds,
        isOverplay: isOverplay,
        mode: fmMode,
        songPoolId: fmSongPoolId,
        remainSongCount: fmSongs.length,
        curMark: _fmCurMarks[_songKey(contextSong)],
        markList: _fmMarkList.isNotEmpty ? _fmMarkList : null,
        hashLikeList: List.unmodifiable(_fmLikedHashes),
      );
      if (requestVersion != _fmRequestVersion) return const [];
      _applyFmBatchSync(batch);
      final additions = _mergeIncomingFmSongs(
        batch.songs,
        allowSeenFallback: fmSongs.length <= 1,
      );
      if (additions.isNotEmpty) {
        fmSongs = [...fmSongs, ...additions];
      }
      return additions;
    } catch (_) {
      return const [];
    } finally {
      if (requestVersion == _fmRequestVersion) {
        loadingFm = false;
        notifyListeners();
      }
    }
  }

  Future<Song?> selectFmProfile({
    required String mode,
    required int songPoolId,
  }) async {
    if (fmMode == mode && fmSongPoolId == songPoolId) return null;
    final poolOnlyChange =
        fmMode == mode && fmSongPoolId != songPoolId && _fmHasLoggedIn;
    final contextSong = poolOnlyChange && fmSongs.isNotEmpty
        ? fmSongs.first
        : null;
    _fmRequestVersion++;
    fmMode = mode;
    fmSongPoolId = songPoolId;
    _fmMarkList = '';
    _fmSyncPoint = 0;
    _fmLikedHashes.clear();
    fmSongs = const [];
    fmError = null;
    loadingFm = false;
    notifyListeners();
    return startFm(
      contextSong: contextSong,
      action: poolOnlyChange ? 'change_song_pool' : 'login',
    );
  }

  void restoreFmSession({
    required List<Song> songs,
    Iterable<Song> seenSongs = const [],
    String mode = 'normal',
    int songPoolId = 0,
  }) {
    if (songs.isEmpty) return;
    _fmRequestVersion++;
    fmMode = mode;
    fmSongPoolId = songPoolId;
    fmSongs = List<Song>.from(songs);
    fmError = null;
    loadingFm = false;
    _fmHasLoggedIn = true;
    for (final song in seenSongs) {
      _recordFmSeenKey(_songKey(song));
    }
    for (final song in songs) {
      _recordFmSeenKey(_songKey(song));
    }
    notifyListeners();
  }

  void clearAccountState() {
    _fmRequestVersion++;
    _dailyLoadedDate = null;
    _rankLoadedDate = null;
    dailySongs = const [];
    fmSongs = const [];
    dailyError = null;
    fmError = null;
    fmMode = 'normal';
    fmSongPoolId = 0;
    _fmMarkList = '';
    _fmSyncPoint = 0;
    _fmCurMarks.clear();
    _fmLikedHashes.clear();
    _fmSeenKeys.clear();
    _fmDislikedKeys.clear();
    _fmHasLoggedIn = false;
    loadingDaily = false;
    loadingFm = false;
    notifyListeners();
  }

  void _applyFmBatchSync(PersonalFmBatch batch) {
    if (batch.markList.isNotEmpty) {
      _fmMarkList = batch.markList;
    }
    if (batch.syncPoint > 0) {
      _fmSyncPoint = batch.syncPoint;
    }
    if (batch.curMarks.isNotEmpty) {
      _fmCurMarks.addAll(batch.curMarks);
      while (_fmCurMarks.length > _maxFmCurMarks) {
        _fmCurMarks.remove(_fmCurMarks.keys.first);
      }
    }
  }

  List<Song> _mergeIncomingFmSongs(
    List<Song> incoming, {
    required bool allowSeenFallback,
  }) {
    final queuedKeys = <String>{...fmSongs.map(_songKey)};
    final strictSeen = <String>{...queuedKeys, ..._fmSeenKeys};
    final result = <Song>[];
    for (final song in incoming) {
      final key = _songKey(song);
      if (_fmDislikedKeys.contains(key)) continue;
      if (!strictSeen.add(key)) continue;
      result.add(song);
    }

    final effective = result.isEmpty && allowSeenFallback && fmSongs.isEmpty
        ? _fallbackNonDislikedSongs(incoming, queuedKeys)
        : result;

    for (final song in effective) {
      _recordFmSeenKey(_songKey(song));
    }
    return effective;
  }

  List<Song> _fallbackNonDislikedSongs(
    List<Song> incoming,
    Set<String> queuedKeys,
  ) {
    final seen = <String>{...queuedKeys};
    final fallback = <Song>[];
    for (final song in incoming) {
      final key = _songKey(song);
      if (_fmDislikedKeys.contains(key)) continue;
      if (!seen.add(key)) continue;
      fallback.add(song);
    }
    return fallback;
  }

  void _recordFmSeenKey(String key) {
    if (key.isEmpty) return;
    _fmSeenKeys.remove(key);
    _fmSeenKeys.add(key);
    if (_fmSeenKeys.length <= _maxFmSeenKeys) return;
    final queued = fmSongs.map(_songKey).toSet();
    final iterator = _fmSeenKeys.toList();
    for (final candidate in iterator) {
      if (_fmSeenKeys.length <= _maxFmSeenKeys) break;
      if (queued.contains(candidate)) continue;
      _fmSeenKeys.remove(candidate);
    }
  }

  String _songKey(Song song) {
    final hash = song.hash?.trim().toLowerCase() ?? '';
    return hash.isNotEmpty ? hash : song.id;
  }
}
