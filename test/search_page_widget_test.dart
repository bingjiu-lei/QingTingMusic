import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/controllers/music_search_controller.dart';
import 'package:qing_ting_music/data/demo_music_repository.dart';
import 'package:qing_ting_music/models/search_catalog_item.dart';
import 'package:qing_ting_music/models/song.dart';
import 'package:qing_ting_music/pages/search_page.dart';
import 'package:qing_ting_music/services/music_search_cache_service.dart';
import 'package:qing_ting_music/services/search_history_service.dart';
import 'package:qing_ting_music/widgets/search_catalog_list.dart';
import 'package:qing_ting_music/widgets/song_panel.dart';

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
  @override
  Future<MusicSearchCache> load() async => const MusicSearchCache();

  @override
  Future<void> save(
    Map<String, List<Song>> songs,
    Map<String, List<SearchCatalogItem>> catalogs,
  ) async {}
}

class _StubSearchRepository extends DemoMusicRepository {
  @override
  Future<List<String>> searchSuggestions(String keyword) async {
    if (keyword == 'men') {
      return const ['梦醒时分', '梦驼铃'];
    }
    return const [];
  }

  @override
  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    return [
      Song(
        id: 'song-$keyword',
        title: 'Track for $keyword',
        artist: 'Artist $keyword',
        album: 'Album $keyword',
        duration: const Duration(minutes: 3),
        audioUrl: '',
        hash: 'hash-$keyword',
        coverUrl: '',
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
    return const [];
  }
}

Widget _buildTestApp(MusicSearchController controller) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 1200,
        height: 800,
        child: SearchPage(
          controller: controller,
          currentSong: null,
          isPlaying: false,
          onPlay: (_, _) {},
          onPlayAll: (_) {},
          onLogin: () {},
          onOpenCatalog: (_) {},
          onLike: (_) {},
          onAddToPlaylist: (_) {},
          onOpenArtist: (_) {},
          onOpenAlbum: (_) {},
        ),
      ),
    ),
  );
}

class _PendingSearchRepository extends DemoMusicRepository {
  Completer<List<Song>>? pendingSongs;
  Completer<List<SearchCatalogItem>>? pendingCatalog;

  @override
  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async {
    if (pendingSongs != null) {
      return pendingSongs!.future;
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
    if (pendingCatalog != null) {
      return pendingCatalog!.future;
    }
    return const [];
  }
}

void main() {
  testWidgets(
    'loading states use unified breathing skeletons without header spinner',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = _PendingSearchRepository()
        ..pendingSongs = Completer<List<Song>>();
      final controller = MusicSearchController(
        repository: repository,
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );

      await tester.pumpWidget(_buildTestApp(controller));

      // Trigger song search loading with no existing data.
      final songSearchFuture = controller.search('王菲');
      await tester.pump(const Duration(milliseconds: 50));

      final songSkeletonFinder = find.byType(SongPanelSkeleton);
      expect(songSkeletonFinder, findsOneWidget);
      final songSkeleton = tester.widget<SongPanelSkeleton>(songSkeletonFinder);
      expect(songSkeleton.wrapInPanel, isFalse);
      expect(songSkeleton.showAlbum, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      repository.pendingSongs!.complete([
        const Song(
          id: 'song-1',
          title: '红豆',
          artist: '王菲',
          album: '唱游',
          duration: Duration(minutes: 4),
          audioUrl: '',
          hash: 'hash-1',
          coverUrl: '',
        ),
      ]);
      await songSearchFuture;
      await tester.pumpAndSettle();

      // Switch to artist tab with pending request -> SearchCatalogSkeleton(circularThumb: true).
      repository.pendingCatalog = Completer<List<SearchCatalogItem>>();
      controller.selectCategory(SearchCategory.artist);
      await tester.pump(const Duration(milliseconds: 50));

      final artistSkeletonFinder = find.byType(SearchCatalogSkeleton);
      expect(artistSkeletonFinder, findsOneWidget);
      final artistSkeleton = tester.widget<SearchCatalogSkeleton>(
        artistSkeletonFinder,
      );
      expect(artistSkeleton.circularThumb, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      repository.pendingCatalog!.complete(const []);
      await tester.pumpAndSettle();

      // Switch to playlist tab with pending request -> SearchCatalogSkeleton(circularThumb: false).
      repository.pendingCatalog = Completer<List<SearchCatalogItem>>();
      controller.selectCategory(SearchCategory.playlist);
      await tester.pump(const Duration(milliseconds: 50));

      final playlistSkeletonFinder = find.byType(SearchCatalogSkeleton);
      expect(playlistSkeletonFinder, findsOneWidget);
      final playlistSkeleton = tester.widget<SearchCatalogSkeleton>(
        playlistSkeletonFinder,
      );
      expect(playlistSkeleton.circularThumb, isFalse);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      repository.pendingCatalog!.complete(const []);
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'clicking floating suggestion over existing results executes search',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = MusicSearchController(
        repository: _StubSearchRepository(),
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );
      await controller.search('men i trust');

      await tester.pumpWidget(_buildTestApp(controller));
      await tester.pumpAndSettle();
      expect(find.text('Track for men i trust'), findsOneWidget);

      // Edit text field to trigger floating suggestions overlay.
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'men');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('相关搜索'), findsOneWidget);
      expect(find.text('梦醒时分'), findsOneWidget);
      // Existing results stay visible underneath.
      expect(find.text('Track for men i trust'), findsOneWidget);

      // Tap suggestion item using a real pointer down/up sequence.
      await tester.tap(find.text('梦醒时分'));
      await tester.pumpAndSettle();

      expect(controller.activeQuery, '梦醒时分');
      expect(controller.keyword, '梦醒时分');
      expect(find.text('Track for 梦醒时分'), findsOneWidget);
      expect(find.text('相关搜索'), findsNothing);
    },
  );

  testWidgets(
    'tapping outside floating suggestion dismisses overlay and keeps results',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = MusicSearchController(
        repository: _StubSearchRepository(),
        historyService: _MemoryHistoryService(),
        cacheService: _MemorySearchCacheService(),
      );
      await controller.search('men i trust');

      await tester.pumpWidget(_buildTestApp(controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'men');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('相关搜索'), findsOneWidget);

      // Tap outside the search bar and overlay (bottom-right blank space).
      await tester.tapAt(const Offset(1100, 700));
      await tester.pumpAndSettle();

      expect(find.text('相关搜索'), findsNothing);
      expect(controller.activeQuery, 'men i trust');
      expect(find.text('Track for men i trust'), findsOneWidget);
    },
  );
}
