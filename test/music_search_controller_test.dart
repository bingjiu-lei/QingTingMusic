import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/controllers/music_search_controller.dart';
import 'package:qing_ting_music/data/demo_music_repository.dart';
import 'package:qing_ting_music/models/search_catalog_item.dart';
import 'package:qing_ting_music/models/song.dart';
import 'package:qing_ting_music/services/music_search_cache_service.dart';
import 'package:qing_ting_music/services/search_history_service.dart';

class _MemoryHistoryService extends SearchHistoryService {
  List<String> _items = const [];

  @override
  Future<List<String>> load() async => _items;

  @override
  Future<void> save(List<String> history) async {
    _items = List.of(history);
  }
}

class _MemorySearchCacheService extends MusicSearchCacheService {
  MusicSearchCache stored = const MusicSearchCache();
  int saveCalls = 0;

  @override
  Future<MusicSearchCache> load() async => stored;

  @override
  Future<void> save(
    Map<String, List<Song>> songs,
    Map<String, List<SearchCatalogItem>> catalogs,
  ) async {
    saveCalls++;
    stored = MusicSearchCache(
      songs: {
        for (final entry in songs.entries) entry.key: List.of(entry.value),
      },
      catalogs: {
        for (final entry in catalogs.entries) entry.key: List.of(entry.value),
      },
    );
  }
}

class _PagedSearchRepository extends DemoMusicRepository {
  final List<int> songPagesRequested = [];
  final List<String> songQueriesRequested = [];
  final List<int> catalogPagesRequested = [];
  final List<int> neteasePagesRequested = [];
  bool failNextSongPage2 = false;

  Song _song(String id, String hash) => Song(
    id: id,
    title: id,
    artist: 'Artist',
    album: 'Album',
    duration: const Duration(minutes: 3),
    audioUrl: '',
    hash: hash,
    coverUrl: 'https://example.com/$id.jpg',
  );

  @override
  Future<List<String>> searchSuggestions(String keyword) async => [
    '$keyword suggestion',
  ];

  @override
  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    songPagesRequested.add(page);
    songQueriesRequested.add(keyword);
    if (page == 1) {
      return List.generate(pageSize, (i) => _song('song-$i', 'hash-$i'));
    }
    if (page == 2) {
      if (failNextSongPage2) {
        failNextSongPage2 = false;
        throw Exception('temporary network error');
      }
      return [
        // Duplicate from page 1 should be deduped.
        _song('song-0', 'hash-0'),
        ...List.generate(pageSize, (i) => _song('song-p2-$i', 'hash-p2-$i')),
      ];
    }
    if (page == 3) {
      return [_song('song-p3-0', 'hash-p3-0')];
    }
    return const [];
  }

  @override
  Future<List<Song>> searchNeteaseSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    neteasePagesRequested.add(page);
    if (page == 1) {
      return List.generate(
        10,
        (i) => Song(
          id: 'netease-$i',
          title: 'Netease $i',
          artist: 'Artist',
          album: 'Album',
          duration: const Duration(minutes: 3),
          audioUrl: '',
          coverUrl: 'https://example.com/n$i.jpg',
          playbackSource: 'netease',
        ),
      );
    }
    if (page == 2) {
      return const [
        Song(
          id: 'netease-extra',
          title: 'Netease Extra',
          artist: 'Artist',
          album: 'Album',
          duration: Duration(minutes: 3),
          audioUrl: '',
          coverUrl: 'https://example.com/extra.jpg',
          playbackSource: 'netease',
        ),
      ];
    }
    return const [];
  }

  @override
  Future<List<SearchCatalogItem>> searchCatalog(
    String keyword,
    SearchCategory category, {
    int page = 1,
    int pageSize = 30,
  }) async {
    if (category == SearchCategory.artist) {
      return const [];
    }
    catalogPagesRequested.add(page);
    if (page == 1) {
      return List.generate(
        pageSize,
        (i) => SearchCatalogItem(
          id: 'pl-$i',
          title: 'Playlist $i',
          subtitle: '10首',
          category: category,
        ),
      );
    }
    if (page == 2) {
      return [
        SearchCatalogItem(
          id: 'pl-p2-0',
          title: 'Playlist P2 0',
          subtitle: '20首',
          category: category,
        ),
      ];
    }
    return const [];
  }
}

class _ControllableSearchRepository extends DemoMusicRepository {
  Completer<List<Song>>? pendingBilibili;
  Completer<List<SearchCatalogItem>>? pendingAlbum;
  Completer<List<SearchCatalogItem>>? pendingArtist;
  bool failBilibili = false;

  @override
  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    return List.generate(
      pageSize,
      (i) => Song(
        id: 'song-$i',
        title: 'Song $i',
        artist: 'Artist',
        album: 'Album',
        duration: const Duration(minutes: 3),
        audioUrl: '',
        hash: 'hash-$i',
        coverUrl: 'https://example.com/song-$i.jpg',
      ),
    );
  }

  @override
  Future<List<Song>> searchBilibiliSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    if (failBilibili) {
      throw Exception('bilibili error');
    }
    if (pendingBilibili != null) {
      return pendingBilibili!.future;
    }
    return const [];
  }

  @override
  Future<List<Song>> searchNeteaseSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    return const [
      Song(
        id: 'netease-0',
        title: 'Netease 0',
        artist: 'Artist',
        album: 'Album',
        duration: Duration(minutes: 3),
        audioUrl: '',
        coverUrl: 'https://example.com/n0.jpg',
        playbackSource: 'netease',
      ),
    ];
  }

  @override
  Future<List<SearchCatalogItem>> searchCatalog(
    String keyword,
    SearchCategory category, {
    int page = 1,
    int pageSize = 30,
  }) async {
    if (category == SearchCategory.artist) {
      if (pendingArtist != null) {
        return pendingArtist!.future;
      }
      return const [];
    }
    if (category == SearchCategory.playlist) {
      return const [
        SearchCatalogItem(
          id: 'pl-0',
          title: 'Playlist 0',
          subtitle: '10首',
          category: SearchCategory.playlist,
        ),
      ];
    }
    if (category == SearchCategory.album && pendingAlbum != null) {
      return pendingAlbum!.future;
    }
    return const [];
  }
}

void main() {
  test('loads next pages for song search and deduplicates items', () async {
    final repo = _PagedSearchRepository();
    final cache = _MemorySearchCacheService();
    final controller = MusicSearchController(
      repository: repo,
      historyService: _MemoryHistoryService(),
      cacheService: cache,
    );

    await controller.search('test');
    expect(controller.results.length, 30);
    expect(controller.canLoadMore, isTrue);

    await controller.loadMore();
    expect(repo.songPagesRequested, [1, 2]);
    expect(controller.results.length, 60);
    expect(controller.canLoadMore, isTrue);

    await controller.loadMore();
    expect(repo.songPagesRequested, [1, 2, 3]);
    expect(controller.results.length, 61);
    expect(controller.canLoadMore, isFalse);

    // Persisted cache stays page-1-only so restarts never skip page 3+.
    expect(cache.stored.songs['test']?.length, 30);
  });

  test(
    'restores persisted page-1 cache cleanly and still loads pages 2 and 3',
    () async {
      final repo = _PagedSearchRepository();
      final cache = _MemorySearchCacheService();
      final firstSession = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: cache,
      );

      await firstSession.search('persist');
      await firstSession.loadMore();
      expect(firstSession.results.length, 60);

      // Trigger another cache save in the same session (e.g. searching another keyword).
      await firstSession.search('other');
      expect(cache.stored.songs['persist']?.length, 30);

      // Simulate app restart with persisted cache.
      final restartedRepo = _PagedSearchRepository();
      final restarted = MusicSearchController(
        repository: restartedRepo,
        historyService: _MemoryHistoryService(),
        cacheService: cache,
      );
      await restarted.initialize();
      await restarted.search('persist');
      expect(restarted.results.length, 30);
      expect(restarted.canLoadMore, isTrue);

      await restarted.loadMore();
      await restarted.loadMore();
      expect(restartedRepo.songPagesRequested, [2, 3]);
      expect(restarted.results.length, 61);
    },
  );

  test('keeps session multi-page results when switching tabs', () async {
    final repo = _PagedSearchRepository();
    final controller = MusicSearchController(
      repository: repo,
      historyService: _MemoryHistoryService(),
      cacheService: _MemorySearchCacheService(),
    );

    await controller.search('tabs');
    await controller.loadMore();
    expect(controller.results.length, 60);

    await controller.selectCategory(SearchCategory.playlist);
    await controller.selectCategory(SearchCategory.song);
    expect(controller.results.length, 60);
    expect(controller.canLoadMore, isTrue);
  });

  test(
    'keeps hasMore and allows manual retry after transient failure',
    () async {
      final repo = _PagedSearchRepository()..failNextSongPage2 = true;
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      await controller.search('retry');
      await controller.loadMore();
      expect(controller.results.length, 30);
      expect(controller.canLoadMore, isTrue);
      expect(controller.loadMoreError, isNotNull);

      // Auto retry immediately is throttled by cooldown.
      await controller.loadMore();
      expect(repo.songPagesRequested, [1, 2]);

      // Manual retry bypasses cooldown and succeeds.
      await controller.loadMore(manual: true);
      expect(repo.songPagesRequested, [1, 2, 2]);
      expect(controller.loadMoreError, isNull);
      expect(controller.results.length, 60);
    },
  );

  test(
    'loads next page for netease even when page 1 has fewer than 30 items',
    () async {
      final repo = _PagedSearchRepository();
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );
      controller.category = SearchCategory.bilibili;
      controller.otherSource = OtherSourceSubCategory.netease;

      await controller.search('men i trust');
      expect(controller.results.length, 10);
      expect(controller.canLoadMore, isTrue);

      await controller.loadMore();
      expect(repo.neteasePagesRequested, [1, 2]);
      expect(controller.results.length, 11);
      expect(controller.canLoadMore, isTrue);

      await controller.loadMore();
      expect(repo.neteasePagesRequested, [1, 2, 3]);
      expect(controller.canLoadMore, isFalse);
    },
  );

  test('loads next page for catalog search categories', () async {
    final repo = _PagedSearchRepository();
    final controller = MusicSearchController(
      repository: repo,
      historyService: _MemoryHistoryService(),
      cacheService: _MemorySearchCacheService(),
    );
    controller.category = SearchCategory.playlist;

    await controller.search('chill');
    expect(controller.catalogResults.length, 30);
    expect(controller.canLoadMore, isTrue);

    await controller.loadMore();
    expect(repo.catalogPagesRequested, [1, 2]);
    expect(controller.catalogResults.length, 31);
    expect(controller.canLoadMore, isFalse);
  });

  test(
    'keeps active results and query when editing keyword before submitting',
    () async {
      final repo = _PagedSearchRepository();
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      await controller.search('original');
      expect(controller.activeQuery, 'original');
      expect(controller.results.length, 30);

      // Editing keyword without clearing keeps displayed results intact.
      await controller.updateKeyword('original draft');
      expect(controller.hasSearched, isTrue);
      expect(controller.keyword, 'original draft');
      expect(controller.activeQuery, 'original');
      expect(controller.results.length, 30);
      expect(controller.canLoadMore, isTrue);

      // Pagination still loads for activeQuery, not the unsubmitted draft.
      await controller.loadMore();
      expect(repo.songQueriesRequested, ['original', 'original']);
      expect(controller.results.length, 60);

      // Clearing keyword resets search state.
      await controller.updateKeyword('');
      expect(controller.hasSearched, isFalse);
      expect(controller.activeQuery, isEmpty);
      expect(controller.results, isEmpty);
    },
  );

  test(
    'switching category preserves unsubmitted keyword and cancels stale loadMore',
    () async {
      final repo = _PagedSearchRepository();
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      await controller.search('alpha');
      expect(controller.results.length, 30);
      expect(controller.canLoadMore, isTrue);

      // Edit draft without submitting.
      await controller.updateKeyword('alpha draft');
      expect(controller.keyword, 'alpha draft');
      expect(controller.activeQuery, 'alpha');

      // Start loadMore on old category, then immediately switch category.
      final staleLoadMore = controller.loadMore();
      expect(controller.isLoadingMore, isTrue);

      await controller.selectCategory(SearchCategory.playlist);
      await staleLoadMore;

      // Draft keyword must remain intact for TextField consistency,
      // and stale song loadMore must not append into catalog results.
      expect(controller.keyword, 'alpha draft');
      expect(controller.activeQuery, 'alpha');
      expect(controller.category, SearchCategory.playlist);
      expect(controller.catalogResults.length, 30);
      expect(controller.isLoadingMore, isFalse);
    },
  );

  test(
    'switching back to cached song tab clears stuck isLoading and stale results',
    () async {
      final repo = _ControllableSearchRepository();
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      await controller.search('idle');
      expect(controller.results.length, 30);
      expect(controller.isLoading, isFalse);
      expect(controller.canLoadMore, isTrue);

      // Switch to uncached bilibili with pending request: clears old songs immediately.
      final pendingBili = Completer<List<Song>>();
      repo.pendingBilibili = pendingBili;
      final biliSwitch = controller.selectCategory(SearchCategory.bilibili);
      expect(controller.isLoading, isTrue);
      expect(controller.results, isEmpty);

      // Switch back to cached song before bilibili completes.
      await controller.selectCategory(SearchCategory.song);
      expect(controller.isLoading, isFalse);
      expect(controller.canLoadMore, isTrue);
      expect(controller.results.length, 30);
      expect(controller.results.first.id, 'song-0');

      // Completing the cancelled bilibili request must not overwrite songs or re-stick isLoading.
      pendingBili.complete(const [
        Song(
          id: 'stale-bili',
          title: 'Stale Bili',
          artist: 'UP',
          album: 'Bilibili',
          duration: Duration(minutes: 2),
          audioUrl: '',
          coverUrl: 'https://example.com/bili.jpg',
          playbackSource: 'bilibili',
        ),
      ]);
      await biliSwitch;
      expect(controller.isLoading, isFalse);
      expect(controller.canLoadMore, isTrue);
      expect(controller.results.length, 30);
      expect(controller.results.first.id, 'song-0');
    },
  );

  test(
    'switching between catalog tabs clears old catalog results while loading',
    () async {
      final repo = _ControllableSearchRepository();
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      controller.category = SearchCategory.playlist;
      await controller.search('idle');
      expect(controller.catalogResults.length, 1);
      expect(controller.catalogResults.first.id, 'pl-0');

      final pendingAlbum = Completer<List<SearchCatalogItem>>();
      repo.pendingAlbum = pendingAlbum;
      final albumSwitch = controller.selectCategory(SearchCategory.album);
      expect(controller.isLoading, isTrue);
      expect(controller.catalogResults, isEmpty);

      pendingAlbum.complete(const [
        SearchCatalogItem(
          id: 'album-0',
          title: 'Album 0',
          subtitle: 'Artist',
          category: SearchCategory.album,
        ),
      ]);
      await albumSwitch;
      expect(controller.isLoading, isFalse);
      expect(controller.catalogResults.length, 1);
      expect(controller.catalogResults.first.id, 'album-0');
    },
  );

  test(
    'switching to cached category or other source clears error and loading state',
    () async {
      final repo = _ControllableSearchRepository();
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      await controller.search('idle');
      expect(controller.results.length, 30);

      // Fail on bilibili tab -> switch back to cached song clears errorText.
      repo.failBilibili = true;
      await controller.selectCategory(SearchCategory.bilibili);
      expect(controller.errorText, isNotNull);

      await controller.selectCategory(SearchCategory.song);
      expect(controller.errorText, isNull);
      expect(controller.requiresLogin, isFalse);
      expect(controller.isLoading, isFalse);
      expect(controller.results.length, 30);

      // Prime netease cache under bilibili category.
      repo.failBilibili = false;
      controller.category = SearchCategory.bilibili;
      controller.otherSource = OtherSourceSubCategory.netease;
      await controller.search('idle', true);
      expect(controller.results.first.id, 'netease-0');

      // Switch to bilibili with a pending request, then switch back to cached netease.
      final pendingBili = Completer<List<Song>>();
      repo.pendingBilibili = pendingBili;
      controller.selectOtherSource(OtherSourceSubCategory.bilibili);
      await Future<void>.delayed(Duration.zero);
      expect(controller.isLoading, isTrue);
      expect(controller.results, isEmpty);

      controller.selectOtherSource(OtherSourceSubCategory.netease);
      expect(controller.isLoading, isFalse);
      expect(controller.errorText, isNull);
      expect(controller.requiresLogin, isFalse);
      expect(controller.results.first.id, 'netease-0');

      // Failing or completing stale bilibili request does not pollute netease tab.
      pendingBili.complete(const []);
      await Future<void>.delayed(Duration.zero);
      expect(controller.isLoading, isFalse);
      expect(controller.errorText, isNull);
      expect(controller.results.first.id, 'netease-0');
    },
  );

  test(
    'cache hit via useHistory completes immediately without loading flash, artist blocking, or redundant save',
    () async {
      final repo = _ControllableSearchRepository();
      final pendingArtist = Completer<List<SearchCatalogItem>>();
      repo.pendingArtist = pendingArtist;
      final cache = _MemorySearchCacheService()
        ..stored = const MusicSearchCache(
          songs: {
            'hit artist': [
              Song(
                id: 'hit-0',
                title: 'Hit Song',
                artist: 'Hit Artist',
                album: 'Hit Album',
                duration: Duration(minutes: 3),
                audioUrl: '',
                hash: 'hit-hash-0',
                coverUrl: 'https://example.com/hit.jpg',
              ),
            ],
          },
        );
      final controller = MusicSearchController(
        repository: repo,
        historyService: _MemoryHistoryService(),
        cacheService: cache,
      );
      await controller.initialize();

      final loadingStates = <bool>[];
      var notifyCount = 0;
      controller.addListener(() {
        notifyCount++;
        loadingStates.add(controller.isLoading);
      });

      final savesBefore = cache.saveCalls;
      // Must finish without waiting for pendingArtist.
      await controller.useHistory('hit artist');

      expect(controller.hasSearched, isTrue);
      expect(controller.activeQuery, 'hit artist');
      expect(controller.results.length, 1);
      expect(controller.results.first.id, 'hit-0');
      expect(loadingStates, [false]);
      expect(cache.saveCalls, savesBefore);
      expect(controller.matchedArtist, isNull);

      final notifiesBeforeArtist = notifyCount;
      pendingArtist.complete(const [
        SearchCatalogItem(
          id: 'artist-hit',
          title: 'Hit Artist',
          subtitle: '歌手',
          category: SearchCategory.artist,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(controller.matchedArtist?.id, 'artist-hit');
      expect(notifyCount, greaterThan(notifiesBeforeArtist));
    },
  );
}
