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

  /// 当前已展示搜索结果对应的查询词；已有结果后继续编辑输入框但未提交时，与 [keyword] 保持分离。
  String activeQuery = '';
  List<String> history = const [];
  List<String> suggestions = const [];
  List<Song> results = const [];
  List<SearchCatalogItem> catalogResults = const [];
  SearchCategory category = SearchCategory.song;
  OtherSourceSubCategory otherSource = OtherSourceSubCategory.bilibili;
  bool enableMvFeature = true;
  static const int _pageSize = 30;
  bool hasSearched = false;
  bool isLoading = false;
  bool isLoadingMore = false;
  String? loadMoreError;
  DateTime? _nextLoadMoreRetryAt;
  String? errorText;
  bool requiresLogin = false;
  int _suggestionRequest = 0;
  int _searchRequest = 0;
  // 持久化缓存始终只保存第 1 页；当前会话翻页合并结果放在独立内存 Map，避免重启后页码失真。
  final Map<String, List<Song>> _songCache = {};
  final Map<String, List<Song>> _sessionSongResults = {};
  final Map<String, int> _songPages = {};
  final Map<String, bool> _songHasMore = {};
  final Map<String, List<SearchCatalogItem>> _catalogCache = {};
  final Map<String, List<SearchCatalogItem>> _sessionCatalogResults = {};
  final Map<String, int> _catalogPages = {};
  final Map<String, bool> _catalogHasMore = {};
  final Map<String, Future<List<SearchCatalogItem>>> _catalogRequests = {};

  bool get canLoadMore {
    final query = activeQuery.trim();
    if (!hasSearched ||
        isLoading ||
        isLoadingMore ||
        errorText != null ||
        query.isEmpty) {
      return false;
    }
    if (category == SearchCategory.song ||
        category == SearchCategory.bilibili) {
      final cacheKey = _activeSongCacheKey(query);
      return results.isNotEmpty && (_songHasMore[cacheKey] ?? false);
    }
    final key = '${category.name}:$query';
    return catalogResults.isNotEmpty && (_catalogHasMore[key] ?? false);
  }

  String _activeSongCacheKey(String query) =>
      category == SearchCategory.bilibili
      ? '${otherSource.name}:$query'
      : query;

  bool _initialHasMoreForSongs(SearchCategory cat, List<Song> songs) {
    if (songs.isEmpty) return false;
    return cat == SearchCategory.bilibili
        ? songs.isNotEmpty
        : songs.length >= _pageSize;
  }

  bool _initialHasMoreForCatalog(List<SearchCatalogItem> items) =>
      items.length >= _pageSize;

  static final _normalizePattern = RegExp(r'[\s\-·•._()（）]+');

  /// 单曲搜索结果顶部展示的高相关度歌手（复用已预取的歌手搜索结果）。
  SearchCatalogItem? get matchedArtist {
    final query = activeQuery.trim();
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
    final query = value.trim();
    final request = ++_suggestionRequest;
    if (query.isEmpty) {
      activeQuery = '';
      hasSearched = false;
      isLoading = false;
      isLoadingMore = false;
      loadMoreError = null;
      _nextLoadMoreRetryAt = null;
      results = const [];
      catalogResults = const [];
      errorText = null;
      requiresLogin = false;
      // 关键词已清空，作废仍在途的搜索请求，避免旧搜索完成后回写结果。
      _searchRequest++;
      suggestions = const [];
      notifyListeners();
      return;
    }

    // 已有搜索结果时继续改词不折叠、不清空结果，仅更新联想词供浮层展示。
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

  Future<void> search([String? value, bool preserveKeyword = false]) async {
    final query = (value ?? keyword).trim();
    if (query.isEmpty) return;

    final isSongCategory =
        category == SearchCategory.song || category == SearchCategory.bilibili;
    if (isSongCategory) {
      final cacheKey = category == SearchCategory.bilibili
          ? '${otherSource.name}:$query'
          : query;
      final sessionSongs = _sessionSongResults[cacheKey];
      final cached = _usableSongCache(sessionSongs)
          ? sessionSongs
          : _songCache[cacheKey];
      if (_usableSongCache(cached)) {
        final songs = cached!;
        _suggestionRequest++;
        if (!preserveKeyword) {
          keyword = query;
        }
        activeQuery = query;
        suggestions = const [];
        hasSearched = true;
        isLoading = false;
        isLoadingMore = false;
        loadMoreError = null;
        _nextLoadMoreRetryAt = null;
        errorText = null;
        requiresLogin = false;
        _searchRequest++;
        results = songs;
        catalogResults = const [];
        _songPages.putIfAbsent(cacheKey, () => 1);
        _songHasMore.putIfAbsent(
          cacheKey,
          () => _initialHasMoreForSongs(category, songs),
        );
        _sessionSongResults.putIfAbsent(cacheKey, () => songs);
        history = [
          query,
          ...history.where((item) => item != query),
        ].take(SearchHistoryService.maxItems).toList();
        notifyListeners();
        unawaited(historyService.save(history));
        if (category == SearchCategory.song) {
          unawaited(_prefetchCatalog(query));
        }
        return;
      }
    } else {
      final key = '${category.name}:$query';
      final sessionCatalog = _sessionCatalogResults[key];
      final cached = (sessionCatalog != null && sessionCatalog.isNotEmpty)
          ? sessionCatalog
          : _catalogCache[key];
      if (cached != null && cached.isNotEmpty) {
        _suggestionRequest++;
        if (!preserveKeyword) {
          keyword = query;
        }
        activeQuery = query;
        suggestions = const [];
        hasSearched = true;
        isLoading = false;
        isLoadingMore = false;
        loadMoreError = null;
        _nextLoadMoreRetryAt = null;
        errorText = null;
        requiresLogin = false;
        _searchRequest++;
        catalogResults = cached;
        results = const [];
        _catalogPages.putIfAbsent(key, () => 1);
        _catalogHasMore.putIfAbsent(
          key,
          () => _initialHasMoreForCatalog(cached),
        );
        _sessionCatalogResults.putIfAbsent(key, () => cached);
        history = [
          query,
          ...history.where((item) => item != query),
        ].take(SearchHistoryService.maxItems).toList();
        notifyListeners();
        unawaited(historyService.save(history));
        return;
      }
    }

    _suggestionRequest++;
    if (!preserveKeyword) {
      keyword = query;
    }
    activeQuery = query;
    suggestions = const [];
    hasSearched = true;
    isLoading = true;
    isLoadingMore = false;
    loadMoreError = null;
    _nextLoadMoreRetryAt = null;
    errorText = null;
    requiresLogin = false;
    notifyListeners();
    final request = ++_searchRequest;

    try {
      if (isSongCategory) {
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
                      activeQuery == query &&
                      hasSearched) {
                    notifyListeners();
                  }
                  return items;
                })
                .catchError((_) => null);
          }
        }
        final songs = category == SearchCategory.bilibili
            ? (otherSource == OtherSourceSubCategory.netease
                  ? await repository.searchNeteaseSongs(
                      query,
                      page: 1,
                      pageSize: _pageSize,
                    )
                  : await repository.searchBilibiliSongs(
                      query,
                      page: 1,
                      pageSize: _pageSize,
                    ))
            : await repository.searchSongs(query, page: 1, pageSize: _pageSize);
        if (artistFuture != null) {
          await artistFuture.timeout(
            const Duration(milliseconds: 350),
            onTimeout: () => null,
          );
        }
        // 请求已被更新的搜索作废时不回写，避免先发后至覆盖新结果。
        if (request != _searchRequest) return;
        results = songs;
        _songPages[cacheKey] = 1;
        _songHasMore[cacheKey] = _initialHasMoreForSongs(category, songs);
        if (results.isNotEmpty) {
          _songCache[cacheKey] = results;
          _sessionSongResults[cacheKey] = results;
          unawaited(cacheService.save(_songCache, _catalogCache));
        }
        catalogResults = const [];
      } else {
        final key = '${category.name}:$query';
        final items = await _loadCatalog(query, category);
        if (request != _searchRequest) return;
        catalogResults = items;
        _catalogPages[key] = 1;
        _catalogHasMore[key] = _initialHasMoreForCatalog(items);
        if (catalogResults.isNotEmpty) {
          _catalogCache[key] = catalogResults;
          _sessionCatalogResults[key] = catalogResults;
          unawaited(cacheService.save(_songCache, _catalogCache));
        }
        results = const [];
      }
    } on AuthenticationRequiredException {
      if (request != _searchRequest) return;
      results = const [];
      catalogResults = const [];
      requiresLogin = true;
      errorText = '登录后即可搜索完整歌曲';
    } on KugouApiException catch (error) {
      if (request != _searchRequest) return;
      results = const [];
      catalogResults = const [];
      errorText = error.message;
    } catch (_) {
      if (request != _searchRequest) return;
      results = const [];
      catalogResults = const [];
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

  Future<void> loadMore({bool manual = false}) async {
    if (!canLoadMore) return;
    if (!manual &&
        _nextLoadMoreRetryAt != null &&
        DateTime.now().isBefore(_nextLoadMoreRetryAt!)) {
      return;
    }
    final query = activeQuery.trim();
    final activeCategory = category;
    final activeOtherSource = otherSource;
    final request = _searchRequest;
    loadMoreError = null;
    _nextLoadMoreRetryAt = null;
    isLoadingMore = true;
    notifyListeners();
    try {
      if (activeCategory == SearchCategory.song ||
          activeCategory == SearchCategory.bilibili) {
        final cacheKey = activeCategory == SearchCategory.bilibili
            ? '${activeOtherSource.name}:$query'
            : query;
        final nextPage = (_songPages[cacheKey] ?? 1) + 1;
        final more = activeCategory == SearchCategory.bilibili
            ? (activeOtherSource == OtherSourceSubCategory.netease
                  ? await repository.searchNeteaseSongs(
                      query,
                      page: nextPage,
                      pageSize: _pageSize,
                    )
                  : await repository.searchBilibiliSongs(
                      query,
                      page: nextPage,
                      pageSize: _pageSize,
                    ))
            : await repository.searchSongs(
                query,
                page: nextPage,
                pageSize: _pageSize,
              );
        if (request != _searchRequest ||
            activeQuery != query ||
            category != activeCategory ||
            otherSource != activeOtherSource) {
          return;
        }
        final merged = <Song>[...results];
        final seen = <String>{
          for (final song in results)
            song.hash?.isNotEmpty == true ? song.hash! : song.id,
        };
        var added = 0;
        for (final song in more) {
          final key = song.hash?.isNotEmpty == true ? song.hash! : song.id;
          if (key.isEmpty || !seen.add(key)) continue;
          merged.add(song);
          added++;
        }
        final hasMore = activeCategory == SearchCategory.bilibili
            ? more.isNotEmpty && added > 0
            : more.length >= _pageSize && added > 0;
        _songPages[cacheKey] = nextPage;
        _songHasMore[cacheKey] = hasMore;
        results = merged;
        if (added > 0) {
          _sessionSongResults[cacheKey] = merged;
        }
      } else {
        final key = '${activeCategory.name}:$query';
        final nextPage = (_catalogPages[key] ?? 1) + 1;
        final more = await repository.searchCatalog(
          query,
          activeCategory,
          page: nextPage,
          pageSize: _pageSize,
        );
        if (request != _searchRequest ||
            activeQuery != query ||
            category != activeCategory) {
          return;
        }
        final merged = <SearchCatalogItem>[...catalogResults];
        final seen = <String>{
          for (final item in catalogResults)
            item.id.isNotEmpty ? item.id : item.title,
        };
        var added = 0;
        for (final item in more) {
          final itemKey = item.id.isNotEmpty ? item.id : item.title;
          if (itemKey.isEmpty || !seen.add(itemKey)) continue;
          merged.add(item);
          added++;
        }
        _catalogPages[key] = nextPage;
        _catalogHasMore[key] = more.length >= _pageSize && added > 0;
        catalogResults = merged;
        if (added > 0) {
          _sessionCatalogResults[key] = merged;
        }
      }
    } catch (_) {
      if (request != _searchRequest ||
          activeQuery != query ||
          category != activeCategory ||
          otherSource != activeOtherSource) {
        return;
      }
      // 瞬时网络异常保留 hasMore，支持手动或冷却后重试。
      loadMoreError = '加载更多失败，点击重试';
      _nextLoadMoreRetryAt = DateTime.now().add(const Duration(seconds: 3));
    } finally {
      if (request == _searchRequest) {
        isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectCategory(SearchCategory value) async {
    if (category == value) return;
    category = value;
    _searchRequest++;
    isLoading = false;
    isLoadingMore = false;
    loadMoreError = null;
    _nextLoadMoreRetryAt = null;
    errorText = null;
    requiresLogin = false;
    if (hasSearched && activeQuery.trim().isNotEmpty) {
      final query = activeQuery.trim();
      if (value == SearchCategory.song || value == SearchCategory.bilibili) {
        final cacheKey = value == SearchCategory.bilibili
            ? '${otherSource.name}:$query'
            : query;
        final cached = _usableSongCache(_sessionSongResults[cacheKey])
            ? _sessionSongResults[cacheKey]
            : _songCache[cacheKey];
        if (_usableSongCache(cached)) {
          _songPages.putIfAbsent(cacheKey, () => 1);
          _songHasMore.putIfAbsent(
            cacheKey,
            () => _initialHasMoreForSongs(value, cached!),
          );
          _sessionSongResults.putIfAbsent(cacheKey, () => cached!);
          results = cached!;
          catalogResults = const [];
          notifyListeners();
          return;
        }
        results = const [];
        catalogResults = const [];
        await search(query, true);
        return;
      }
      final key = '${value.name}:$query';
      final cached = (_sessionCatalogResults[key]?.isNotEmpty == true)
          ? _sessionCatalogResults[key]
          : _catalogCache[key];
      if (cached != null && cached.isNotEmpty) {
        _catalogPages.putIfAbsent(key, () => 1);
        _catalogHasMore.putIfAbsent(
          key,
          () => _initialHasMoreForCatalog(cached),
        );
        _sessionCatalogResults.putIfAbsent(key, () => cached);
        catalogResults = cached;
        results = const [];
        notifyListeners();
        return;
      }
      results = const [];
      catalogResults = const [];
      await search(query, true);
    } else {
      notifyListeners();
    }
  }

  /// 切换“其他”分类下的子音源（B站、云音乐）
  void selectOtherSource(OtherSourceSubCategory source) {
    if (otherSource == source) return;
    otherSource = source;
    _searchRequest++;
    isLoading = false;
    isLoadingMore = false;
    loadMoreError = null;
    _nextLoadMoreRetryAt = null;
    errorText = null;
    requiresLogin = false;
    if (category == SearchCategory.bilibili) {
      final query = activeQuery.trim();
      if (hasSearched && query.isNotEmpty) {
        final cacheKey = '${otherSource.name}:$query';
        final cached = _usableSongCache(_sessionSongResults[cacheKey])
            ? _sessionSongResults[cacheKey]
            : _songCache[cacheKey];
        if (_usableSongCache(cached)) {
          _songPages.putIfAbsent(cacheKey, () => 1);
          _songHasMore.putIfAbsent(
            cacheKey,
            () => _initialHasMoreForSongs(SearchCategory.bilibili, cached!),
          );
          _sessionSongResults.putIfAbsent(cacheKey, () => cached!);
          results = cached!;
          catalogResults = const [];
          notifyListeners();
          return;
        }
        results = const [];
        catalogResults = const [];
        unawaited(search(query, true));
        return;
      }
    }
    notifyListeners();
  }

  Future<void> _prefetchCatalog(String query) async {
    var updated = false;
    for (final value in [
      SearchCategory.artist,
      SearchCategory.playlist,
      SearchCategory.album,
      if (enableMvFeature) SearchCategory.mv,
    ]) {
      final key = '${value.name}:$query';
      if (_catalogCache.containsKey(key)) continue;
      try {
        final items = await _loadCatalog(query, value);
        _catalogCache[key] = items;
        _catalogPages[key] = 1;
        _catalogHasMore[key] = _initialHasMoreForCatalog(items);
        updated = true;
        if (activeQuery == query && hasSearched) {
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
    if (updated) {
      unawaited(cacheService.save(_songCache, _catalogCache));
    }
  }

  Future<List<SearchCatalogItem>> _loadCatalog(
    String query,
    SearchCategory value,
  ) {
    final key = '${value.name}:$query';
    return _catalogRequests.putIfAbsent(key, () async {
      try {
        return await repository.searchCatalog(
          query,
          value,
          page: 1,
          pageSize: _pageSize,
        );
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
    _searchRequest++;
    _songCache.clear();
    _sessionSongResults.clear();
    _songPages.clear();
    _songHasMore.clear();
    _catalogCache.clear();
    _sessionCatalogResults.clear();
    _catalogPages.clear();
    _catalogHasMore.clear();
    _catalogRequests.clear();
    isLoading = false;
    isLoadingMore = false;
    loadMoreError = null;
    _nextLoadMoreRetryAt = null;
    if (hasSearched) {
      results = const [];
      catalogResults = const [];
      errorText = null;
      requiresLogin = false;
    }
    notifyListeners();
  }

  void clearAccountState() {
    _suggestionRequest++;
    _searchRequest++;
    keyword = '';
    activeQuery = '';
    suggestions = const [];
    results = const [];
    catalogResults = const [];
    hasSearched = false;
    isLoading = false;
    isLoadingMore = false;
    loadMoreError = null;
    _nextLoadMoreRetryAt = null;
    errorText = null;
    requiresLogin = false;
    _songCache.clear();
    _sessionSongResults.clear();
    _songPages.clear();
    _songHasMore.clear();
    _catalogCache.clear();
    _sessionCatalogResults.clear();
    _catalogPages.clear();
    _catalogHasMore.clear();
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
