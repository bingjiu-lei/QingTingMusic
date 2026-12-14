import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/music_repository.dart';
import '../models/song.dart';
import '../models/search_catalog_item.dart';
import '../services/kugou_api_client.dart';
import '../services/search_history_service.dart';
import '../services/music_search_cache_service.dart';

enum OtherSourceSubCategory {
  bilibili('B站'),
  netease('云音乐');

  const OtherSourceSubCategory(this.label);
  final String label;
}

class MusicSearchController extends ChangeNotifier {
  MusicSearchController({
    required this.repository,
    required this.historyService,
    MusicSearchCacheService? cacheService,
  }) : cacheService = cacheService ?? MusicSearchCacheService();

  final MusicRepository repository;
  final SearchHistoryService historyService;
  final MusicSearchCacheService cacheService;

  String keyword = '';
  List<String> history = const [];
  List<String> suggestions = const [];
  List<Song> results = const [];
  List<SearchCatalogItem> catalogResults = const [];
  SearchCategory category = SearchCategory.song;
  OtherSourceSubCategory otherSource = OtherSourceSubCategory.bilibili;
  bool enableMvFeature = true;
  bool hasSearched = false;
  bool isLoading = false;
  String? errorText;
  bool requiresLogin = false;
  int _suggestionRequest = 0;
  int _searchRequest = 0;
  final Map<String, List<Song>> _songCache = {};
  final Map<String, List<SearchCatalogItem>> _catalogCache = {};
  final Map<String, Future<List<SearchCatalogItem>>> _catalogRequests = {};

  static final _normalizePattern = RegExp(r'[\s\-·•._()（）]+');

  /// 单曲搜索结果顶部展示的高相关度歌手（复用已预取的歌手搜索结果）。
  SearchCatalogItem? get matchedArtist {
    final query = keyword.trim();
    if (!hasSearched ||
        category != SearchCategory.song ||
        query.isEmpty ||
        results.isEmpty) {
      return null;
    }
    final candidates = _catalogCache['${SearchCategory.artist.name}:$query'];
    if (candidates == null || candidates.isEmpty) return null;
    final topArtist = candidates.first;
    return _isRelevantArtistMatch(query, topArtist.title, results)
        ? topArtist
        : null;
  }

  static String _normalizeMatchText(String value) {
    return value.trim().toLowerCase().replaceAll(_normalizePattern, '');
  }

  static bool _songMatchesArtist(Song song, String normalizedArtist) {
    if (normalizedArtist.isEmpty) return false;
    if (song.artists.isNotEmpty) {
      for (final artist in song.artists) {
        if (_normalizeMatchText(artist.name) == normalizedArtist) {
          return true;
        }
      }
    }
    final songArtist = _normalizeMatchText(song.artist);
    return songArtist == normalizedArtist ||
        songArtist.contains(normalizedArtist);
  }

  static bool _isRelevantArtistMatch(
    String query,
    String artistTitle,
    List<Song> songs,
  ) {
    final normQuery = _normalizeMatchText(query);
    final normTitle = _normalizeMatchText(artistTitle);
    if (normQuery.isEmpty || normTitle.isEmpty) return false;

    final topTenMatches = songs
        .take(10)
        .where((song) => _songMatchesArtist(song, normTitle))
        .length;
    if (normTitle == normQuery) {
      return topTenMatches >= 1;
    }

    final topFiveMatches = songs
        .take(5)
        .where((song) => _songMatchesArtist(song, normTitle))
        .length;
    if (topFiveMatches >= 2) {
      return true;
    }

    final partialNameMatch =
        normQuery.length >= 2 &&
        (normTitle.contains(normQuery) ||
            (normTitle.length >= 2 && normQuery.contains(normTitle)));
    return partialNameMatch && topFiveMatches >= 1;
  }

  Future<void> initialize() async {
    final values = await Future.wait<Object>([
      historyService.load(),
      cacheService.load(),
    ]);
    history = values[0] as List<String>;
    final cache = values[1] as MusicSearchCache;
    _songCache.addAll(cache.songs);
    _catalogCache.addAll(cache.catalogs);
    notifyListeners();
  }

  Future<void> updateKeyword(String value) async {
    keyword = value;
    hasSearched = false;
    isLoading = false;
    results = const [];
    catalogResults = const [];
    errorText = null;
    requiresLogin = false;
    // 关键词已变化，作废仍在途的搜索请求，避免旧搜索完成后回写结果，
    // 造成界面状态(未搜索)与数据(旧结果)不一致。
    _searchRequest++;
    final query = value.trim();
    final request = ++_suggestionRequest;
    if (query.isEmpty) {
      suggestions = const [];
      notifyListeners();
      return;
    }

    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (request != _suggestionRequest) return;
    try {
      final next = await repository.searchSuggestions(query);
      if (request != _suggestionRequest) return;
      suggestions = next;
    } catch (_) {
      if (request != _suggestionRequest) return;
      suggestions = const [];
    }
    notifyListeners();
  }

  Future<void> search([String? value]) async {
    final query = (value ?? keyword).trim();
    if (query.isEmpty) return;

    keyword = query;
    suggestions = const [];
    hasSearched = true;
    isLoading = true;
    errorText = null;
    requiresLogin = false;
    notifyListeners();
    final request = ++_searchRequest;

    try {
      if (category == SearchCategory.song ||
          category == SearchCategory.bilibili) {
        final cacheKey = category == SearchCategory.bilibili
            ? '${otherSource.name}:$query'
            : query;
        Future<List<SearchCatalogItem>?>? artistFuture;
        if (category == SearchCategory.song) {
          final artistKey = '${SearchCategory.artist.name}:$query';
          if (!_catalogCache.containsKey(artistKey)) {
            artistFuture = _loadCatalog(query, SearchCategory.artist)
                .then<List<SearchCatalogItem>?>((items) {
                  _catalogCache[artistKey] = items;
                  if (request == _searchRequest &&
                      !isLoading &&
                      category == SearchCategory.song &&
                      keyword.trim() == query &&
                      hasSearched) {
                    notifyListeners();
                  }
                  return items;
                })
                .catchError((_) => null);
          }
        }
        final cached = _songCache[cacheKey];
        final songs = _usableSongCache(cached)
            ? cached!
            : (category == SearchCategory.bilibili
                  ? (otherSource == OtherSourceSubCategory.netease
                        ? await repository.searchNeteaseSongs(query)
                        : await repository.searchBilibiliSongs(query))
                  : await repository.searchSongs(query));
        if (artistFuture != null) {
          await artistFuture.timeout(
            const Duration(milliseconds: 350),
            onTimeout: () => null,
          );
        }
        // 请求已被更新的搜索作废时不回写，避免先发后至覆盖新结果。
        if (request != _searchRequest) return;
        results = songs;
        if (results.isNotEmpty) _songCache[cacheKey] = results;
        unawaited(cacheService.save(_songCache, _catalogCache));
        catalogResults = const [];
      } else {
        final key = '${category.name}:$query';
        final cached = _catalogCache[key];
        final items = cached != null && cached.isNotEmpty
            ? cached
            : await _loadCatalog(query, category);
        if (request != _searchRequest) return;
        catalogResults = items;
        if (catalogResults.isNotEmpty) _catalogCache[key] = catalogResults;
        unawaited(cacheService.save(_songCache, _catalogCache));
        results = const [];
      }
    } on AuthenticationRequiredException {
      if (request != _searchRequest) return;
      results = const [];
      requiresLogin = true;
      errorText = '登录后即可搜索完整歌曲';
    } on KugouApiException catch (error) {
      if (request != _searchRequest) return;
      results = const [];
      errorText = error.message;
    } catch (_) {
      if (request != _searchRequest) return;
      results = const [];
      errorText = '搜索失败，请稍后重试';
    } finally {
      if (request == _searchRequest) isLoading = false;
    }

    if (request != _searchRequest) return;
    history = [
      query,
      ...history.where((item) => item != query),
    ].take(SearchHistoryService.maxItems).toList();
    notifyListeners();
    unawaited(historyService.save(history));
    if (category == SearchCategory.song && errorText == null) {
      unawaited(_prefetchCatalog(query));
    }
  }

  Future<void> selectCategory(SearchCategory value) async {
    if (category == value) return;
    category = value;
    if (hasSearched && keyword.trim().isNotEmpty) {
      final query = keyword.trim();
      if (value == SearchCategory.song || value == SearchCategory.bilibili) {
        final cacheKey = value == SearchCategory.bilibili
            ? '${otherSource.name}:$query'
            : query;
        if (_songCache.containsKey(cacheKey)) {
          final cached = _songCache[cacheKey]!;
          if (_usableSongCache(cached)) {
            results = cached;
            catalogResults = const [];
            notifyListeners();
            return;
          }
        }
      }
      final key = '${value.name}:$query';
      if (_catalogCache.containsKey(key)) {
        final cached = _catalogCache[key]!;
        if (cached.isNotEmpty) {
          catalogResults = cached;
          results = const [];
          notifyListeners();
          return;
        }
      }
      await search();
    } else {
      notifyListeners();
    }
  }

  /// 切换“其他”分类下的子音源（B站、云音乐）
  void selectOtherSource(OtherSourceSubCategory source) {
    if (otherSource == source) return;
    otherSource = source;
    if (category == SearchCategory.bilibili) {
      final query = keyword.trim();
      if (hasSearched && query.isNotEmpty) {
        final cacheKey = '${otherSource.name}:$query';
        final cached = _songCache[cacheKey];
        if (_usableSongCache(cached)) {
          results = cached!;
          catalogResults = const [];
          notifyListeners();
          return;
        }
        unawaited(search(query));
        return;
      }
    }
    notifyListeners();
  }

  Future<void> _prefetchCatalog(String query) async {
    for (final value in [
      SearchCategory.artist,
      SearchCategory.playlist,
      SearchCategory.album,
      if (enableMvFeature) SearchCategory.mv,
    ]) {
      final key = '${value.name}:$query';
      if (_catalogCache.containsKey(key)) continue;
      try {
        _catalogCache[key] = await _loadCatalog(query, value);
        unawaited(cacheService.save(_songCache, _catalogCache));
        if (keyword.trim() == query && hasSearched) {
          if (category == value) {
            catalogResults = _catalogCache[key]!;
            isLoading = false;
            notifyListeners();
          } else if (value == SearchCategory.artist &&
              category == SearchCategory.song) {
            notifyListeners();
          }
        }
      } catch (_) {}
    }
  }

  Future<List<SearchCatalogItem>> _loadCatalog(
    String query,
    SearchCategory value,
  ) {
    final key = '${value.name}:$query';
    return _catalogRequests.putIfAbsent(key, () async {
      try {
        return await repository.searchCatalog(query, value);
      } finally {
        _catalogRequests.remove(key);
      }
    });
  }

  bool _usableSongCache(List<Song>? songs) {
    if (songs == null || songs.isEmpty) return false;
    return songs.any(
      (song) => song.coverUrl != null && song.coverUrl!.isNotEmpty,
    );
  }

  void clearError() {
    errorText = null;
    requiresLogin = false;
    notifyListeners();
  }

  void invalidateCachedResults() {
    _songCache.clear();
    _catalogCache.clear();
    _catalogRequests.clear();
    if (hasSearched) {
      results = const [];
      catalogResults = const [];
      errorText = null;
      requiresLogin = false;
    }
    notifyListeners();
  }

  void clearAccountState() {
    keyword = '';
    suggestions = const [];
    results = const [];
    catalogResults = const [];
    hasSearched = false;
    isLoading = false;
    errorText = null;
    requiresLogin = false;
    _songCache.clear();
    _catalogCache.clear();
    _catalogRequests.clear();
    notifyListeners();
  }

  Future<void> useHistory(String value) async {
    // 直接搜索，跳过 updateKeyword 的联想防抖链路(250ms 延迟 + 联想请求)；
    // 同时作废在途联想请求，防止其结果在搜索后回显。
    _suggestionRequest++;
    keyword = value;
    suggestions = const [];
    await search(value);
  }

  Future<void> removeHistory(String value) async {
    history = history.where((item) => item != value).toList();
    await historyService.save(history);
    notifyListeners();
  }

  Future<void> clearHistory() async {
    history = const [];
    await historyService.save(history);
    notifyListeners();
  }
}
