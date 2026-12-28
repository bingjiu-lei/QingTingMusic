import 'package:flutter/material.dart';

import '../models/song.dart';
import '../models/search_catalog_item.dart';
import '../models/music_playlist.dart';
import '../models/rank_chart_item.dart';
import '../theme/app_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/glass.dart';
import '../widgets/rank_picker_dialog.dart';
import '../widgets/search_catalog_list.dart';
import '../widgets/song_panel.dart';

enum CollectionDetailKind { playlist, artist, album }

class CollectionDetailPage extends StatefulWidget {
  const CollectionDetailPage({
    super.key,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.songs,
    required this.relatedItems,
    required this.similarArtists,
    required this.relatedItemsLoadingMore,
    required this.relatedItemsCanLoadMore,
    required this.isLoading,
    this.artistMvs = const [],
    this.artistMvsLoadingMore = false,
    this.artistMvsCanLoadMore = false,
    this.onLoadMoreArtistMvs,
    this.songsLoadingMore = false,
    this.songsCanLoadMore = false,
    this.onLoadMoreSongs,
    required this.onBack,
    this.onOpenHeaderArtist,
    required this.onPlay,
    required this.onPlayAll,
    required this.onLike,
    required this.onAddToPlaylist,
    required this.onOpenArtist,
    required this.onOpenAlbum,
    required this.onOpenCatalog,
    required this.onLoadMoreRelatedItems,
    required this.selectedTab,
    required this.onTabChanged,
    required this.storageKeyPrefix,
    required this.isCollected,
    this.openedFromArtist = false,
    this.onRemoveFromPlaylist,
    this.onToggleCollection,
    this.onDeletePlaylist,
    this.collectionItem,
    this.currentSong,
    this.isPlaying = false,
    this.releaseDate,
    this.enableMvFeature = true,
    this.onRefresh,
    this.currentRank,
    this.allRanks,
    this.onSwitchRank,
    this.contentEntranceOffset = Offset.zero,
  });

  final CollectionDetailKind kind;
  final String title;
  final String subtitle;
  final String? imageUrl;
  final List<Song> songs;
  final List<SearchCatalogItem> relatedItems;
  final List<SearchCatalogItem> similarArtists;
  final bool relatedItemsLoadingMore;
  final bool relatedItemsCanLoadMore;
  final bool isLoading;
  final VoidCallback? onRefresh;
  final List<Song> artistMvs;
  final bool artistMvsLoadingMore;
  final bool artistMvsCanLoadMore;
  final VoidCallback? onLoadMoreArtistMvs;
  final bool songsLoadingMore;
  final bool songsCanLoadMore;
  final VoidCallback? onLoadMoreSongs;
  final VoidCallback onBack;
  final VoidCallback? onOpenHeaderArtist;
  final SongPlayRequest onPlay;
  final ValueChanged<List<Song>> onPlayAll;
  final ValueChanged<Song> onLike;
  final ValueChanged<Song> onAddToPlaylist;
  final ValueChanged<Song>? onRemoveFromPlaylist;
  final ValueChanged<Song>? onOpenArtist;
  final ValueChanged<Song> onOpenAlbum;
  final ValueChanged<SearchCatalogItem> onOpenCatalog;
  final VoidCallback onLoadMoreRelatedItems;
  final int selectedTab;
  final ValueChanged<int> onTabChanged;
  final String storageKeyPrefix;
  final bool isCollected;
  final bool openedFromArtist;
  final Song? currentSong;
  final bool isPlaying;
  final SearchCatalogItem? collectionItem;
  final Offset contentEntranceOffset;
  final VoidCallback? onToggleCollection;
  final VoidCallback? onDeletePlaylist;
  final String? releaseDate;
  final bool enableMvFeature;
  final RankChartItem? currentRank;
  final List<RankChartItem>? allRanks;
  final ValueChanged<RankChartItem>? onSwitchRank;

  List<String> get tabs => switch (kind) {
    CollectionDetailKind.playlist => const ['歌曲'],
    CollectionDetailKind.artist => [
      '歌曲',
      '专辑',
      if (enableMvFeature) 'MV',
      '相似歌手',
    ],
    CollectionDetailKind.album => const ['歌曲'],
  };

  @override
  State<CollectionDetailPage> createState() => _CollectionDetailPageState();
}

class _CollectionDetailPageState extends State<CollectionDetailPage> {
  final TextEditingController _filterController = TextEditingController();
  final FocusNode _filterFocusNode = FocusNode();
  String _filterText = '';
  bool _filterExpanded = false;
  bool _reversed = false;

  @override
  void dispose() {
    _filterController.dispose();
    _filterFocusNode.dispose();
    super.dispose();
  }

  List<String> get tabs => widget.tabs;

  @override
  void didUpdateWidget(covariant CollectionDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldTabName = oldWidget.selectedTab < oldWidget.tabs.length
        ? oldWidget.tabs[oldWidget.selectedTab]
        : null;
    if (oldTabName == 'MV' && !tabs.contains('MV')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onTabChanged(0);
      });
    } else if (widget.selectedTab >= tabs.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onTabChanged(0);
      });
    }
  }

  int get selectedTab =>
      widget.selectedTab >= tabs.length ? 0 : widget.selectedTab;

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: isMobile
          ? const EdgeInsets.fromLTRB(12, 6, 12, 8)
          : const EdgeInsets.fromLTRB(8, 6, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              AppIconButton.filled(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回',
                onPressed: widget.onBack,
                size: isMobile ? 40 : 42,
                iconSize: isMobile ? 20 : 22,
                hoverIconColor: AppColors.primary,
                shadowColor: AppColors.primary,
              ),
              SizedBox(width: isMobile ? 10 : 12),
              AlbumArt(
                size: isMobile ? 64 : 80,
                imageUrl:
                    (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                    ? widget.imageUrl
                    : (widget.songs.isNotEmpty
                          ? widget.songs.first.coverUrl
                          : null),
              ),
              SizedBox(width: isMobile ? 12 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: AppTypography.pageTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Builder(
                      builder: (context) {
                        if (widget.kind == CollectionDetailKind.playlist) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.subtitle.isNotEmpty &&
                                    !widget.subtitle.contains('首'))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: widget.onOpenHeaderArtist != null
                                        ? MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: GestureDetector(
                                              onTap: widget.onOpenHeaderArtist,
                                              child: Text(
                                                widget.subtitle,
                                                style: TextStyle(
                                                  color: AppColors.primary,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                          )
                                        : Text(
                                            widget.subtitle,
                                            style: TextStyle(
                                              color: AppColors.muted,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                  ),
                                Text(
                                  _songCountLabel(),
                                  style: TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        if (widget.kind == CollectionDetailKind.artist) {
                          if (widget.subtitle.isNotEmpty &&
                              widget.subtitle != '歌手') {
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                widget.subtitle,
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            );
                          }
                          return const SizedBox.shrink();
                        }
                        if (widget.kind == CollectionDetailKind.album) {
                          final formattedDate = formatReleaseDate(
                            widget.releaseDate,
                          );
                          final textStr = formattedDate != null
                              ? '$formattedDate  ·  ${_songCountLabel()}'
                              : _songCountLabel();
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              textStr,
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 36),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (_activeTabSongs.isNotEmpty)
                                PlayAllHeaderButton(
                                  onTap: () =>
                                      widget.onPlayAll(_activeTabSongs),
                                  songCount: _activeTabSongs.length,
                                  size: 36,
                                ),
                              if (widget.currentRank != null &&
                                  widget.onSwitchRank != null)
                                _RankSelectorButton(
                                  rank: widget.currentRank!,
                                  onTap: () => showRankPickerDialog(
                                    context: context,
                                    ranks: widget.allRanks ?? const [],
                                    selectedRank: widget.currentRank,
                                    onSelect: widget.onSwitchRank!,
                                  ),
                                ),
                              if (widget.collectionItem != null)
                                AppIconButton.filled(
                                  icon: widget.isCollected
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  tooltip: widget.isCollected ? '取消收藏' : '收藏',
                                  onPressed: widget.onToggleCollection,
                                  size: 36,
                                  iconSize: 18,
                                  iconColor: widget.isCollected
                                      ? AppColors.favorite
                                      : AppColors.muted,
                                  hoverIconColor: AppColors.favorite,
                                  hoverBackgroundColor: AppColors.favorite
                                      .withValues(
                                        alpha: AppColors.isDark ? 0.18 : 0.10,
                                      ),
                                  shadowColor: AppColors.favorite,
                                ),
                              if (widget.onDeletePlaylist != null)
                                AppIconButton.filled(
                                  icon: Icons.delete_outline_rounded,
                                  tooltip: '删除歌单',
                                  onPressed: widget.onDeletePlaylist,
                                  size: 36,
                                  iconSize: 18,
                                  iconColor: AppColors.muted,
                                  hoverIconColor: AppColors.danger,
                                  hoverBackgroundColor: AppColors.danger
                                      .withValues(
                                        alpha: AppColors.isDark ? 0.18 : 0.10,
                                      ),
                                  shadowColor: AppColors.danger,
                                ),
                            ],
                          ),
                          if (!isMobile &&
                              tabs.length <= 1 &&
                              (_songsForDisplay().isNotEmpty ||
                                  widget.onRefresh != null)) ...[
                            const Spacer(),
                            SongHeaderActions(
                              songs: _songsForDisplay(),
                              showPlayAll: false,
                              onPlayAll: null,
                              filterController: _filterController,
                              filterFocusNode: _filterFocusNode,
                              filterExpanded: _filterExpanded,
                              hasFilter: _filterText.trim().isNotEmpty,
                              onExpandFilter: () {
                                setState(() => _filterExpanded = true);
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted) _filterFocusNode.requestFocus();
                                });
                              },
                              onChangedFilter: (val) =>
                                  setState(() => _filterText = val),
                              onClearFilter: () {
                                _filterController.clear();
                                setState(() {
                                  _filterText = '';
                                  _filterExpanded = false;
                                });
                                _filterFocusNode.unfocus();
                              },
                              reversed: _reversed,
                              onToggleSort: () =>
                                  setState(() => _reversed = !_reversed),
                              onRefresh: widget.onRefresh,
                              isRefreshing: widget.isLoading,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isMobile &&
              tabs.length <= 1 &&
              (_songsForDisplay().isNotEmpty || widget.onRefresh != null)) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: SongHeaderActions(
                songs: _songsForDisplay(),
                showPlayAll: false,
                onPlayAll: null,
                filterController: _filterController,
                filterFocusNode: _filterFocusNode,
                filterExpanded: _filterExpanded,
                hasFilter: _filterText.trim().isNotEmpty,
                onExpandFilter: () {
                  setState(() => _filterExpanded = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _filterFocusNode.requestFocus();
                  });
                },
                onChangedFilter: (val) => setState(() => _filterText = val),
                onClearFilter: () {
                  _filterController.clear();
                  setState(() {
                    _filterText = '';
                    _filterExpanded = false;
                  });
                  _filterFocusNode.unfocus();
                },
                reversed: _reversed,
                onToggleSort: () => setState(() => _reversed = !_reversed),
                onRefresh: widget.onRefresh,
                isRefreshing: widget.isLoading,
              ),
            ),
          ],
          if (tabs.length > 1) ...[
            SizedBox(height: isMobile ? 10 : 14),
            if (isMobile) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: GlassTabBar(
                    tabs: tabs,
                    selectedIndex: selectedTab,
                    onChanged: widget.onTabChanged,
                  ),
                ),
              ),
              if (tabs[selectedTab] == '歌曲' || tabs[selectedTab] == 'MV') ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: SongHeaderActions(
                    songs: _activeTabSongs,
                    showPlayAll: false,
                    onPlayAll: _activeTabSongs.isEmpty
                        ? null
                        : () => widget.onPlayAll(_activeTabSongs),
                    filterController: _filterController,
                    filterFocusNode: _filterFocusNode,
                    filterExpanded: _filterExpanded,
                    hasFilter: _filterText.trim().isNotEmpty,
                    onExpandFilter: () {
                      setState(() => _filterExpanded = true);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _filterFocusNode.requestFocus();
                      });
                    },
                    onChangedFilter: (val) => setState(() => _filterText = val),
                    onClearFilter: () {
                      _filterController.clear();
                      setState(() {
                        _filterText = '';
                        _filterExpanded = false;
                      });
                      _filterFocusNode.unfocus();
                    },
                    reversed: _reversed,
                    onToggleSort: () => setState(() => _reversed = !_reversed),
                    onRefresh: widget.onRefresh,
                    isRefreshing: widget.isLoading,
                  ),
                ),
              ],
            ] else
              Row(
                children: [
                  GlassTabBar(
                    tabs: tabs,
                    selectedIndex: selectedTab,
                    onChanged: widget.onTabChanged,
                  ),
                  const Spacer(),
                  if (tabs[selectedTab] == '歌曲' || tabs[selectedTab] == 'MV')
                    SongHeaderActions(
                      songs: _activeTabSongs,
                      showPlayAll: false,
                      onPlayAll: _activeTabSongs.isEmpty
                          ? null
                          : () => widget.onPlayAll(_activeTabSongs),
                      filterController: _filterController,
                      filterFocusNode: _filterFocusNode,
                      filterExpanded: _filterExpanded,
                      hasFilter: _filterText.trim().isNotEmpty,
                      onExpandFilter: () {
                        setState(() => _filterExpanded = true);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _filterFocusNode.requestFocus();
                        });
                      },
                      onChangedFilter: (val) =>
                          setState(() => _filterText = val),
                      onClearFilter: () {
                        _filterController.clear();
                        setState(() {
                          _filterText = '';
                          _filterExpanded = false;
                        });
                        _filterFocusNode.unfocus();
                      },
                      reversed: _reversed,
                      onToggleSort: () =>
                          setState(() => _reversed = !_reversed),
                      onRefresh: widget.onRefresh,
                      isRefreshing: widget.isLoading,
                    ),
                ],
              ),
          ],
          const SizedBox(height: 16),
          Expanded(
            child: ClipRect(
              child: SmoothContentEntrance(
                beginOffset: widget.contentEntranceOffset,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    SmoothViewSwitcher(
                      duration: const Duration(milliseconds: 180),
                      reverseDuration: const Duration(milliseconds: 75),
                      child: (widget.isLoading && !_hasActiveTabData)
                          ? SongPanelSkeleton(
                              key: ValueKey(
                                '${widget.storageKeyPrefix}:skeleton:$selectedTab',
                              ),
                              showAlbum:
                                  widget.kind != CollectionDetailKind.album,
                            )
                          : KeyedSubtree(
                              key: ValueKey(
                                '${widget.storageKeyPrefix}:content:$selectedTab',
                              ),
                              child: _content(),
                            ),
                    ),
                    if (widget.isLoading && _hasActiveTabData)
                      const Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _songCountLabel() {
    if (widget.songs.isNotEmpty) {
      return '${widget.songs.length} 首';
    }
    final match = RegExp(r'(\d+)\s*首').firstMatch(widget.subtitle);
    if (match != null) {
      final parsed = int.tryParse(match.group(1)!) ?? 0;
      if (parsed > 0) return '$parsed 首';
    }
    if (widget.isLoading) {
      return '正在加载曲目…';
    }
    return '0 首';
  }

  bool get _hasActiveTabData {
    final tab = tabs[selectedTab];
    if (tab == '歌曲') return widget.songs.isNotEmpty;
    if (widget.kind == CollectionDetailKind.artist && tab == 'MV') {
      return widget.artistMvs.isNotEmpty;
    }
    if (tab == '专辑') return widget.relatedItems.isNotEmpty;
    if (tab == '相似歌手') return widget.similarArtists.isNotEmpty;
    return widget.songs.isNotEmpty;
  }

  List<Song> get _activeTabSongs {
    if (widget.kind == CollectionDetailKind.artist &&
        selectedTab < tabs.length &&
        tabs[selectedTab] == 'MV') {
      return widget.artistMvs;
    }
    return _songsForDisplay();
  }

  Widget _content() {
    final tab = tabs[selectedTab];
    final songs = _songsForDisplay();
    if (tab == '歌曲') {
      return SongPanel(
        key: PageStorageKey('${widget.storageKeyPrefix}:songs'),
        title: '歌曲',
        songs: songs,
        currentSong: widget.currentSong,
        isPlaying: widget.isPlaying,
        compactRows: true,
        filterText: _filterText,
        reversed: _reversed,
        onPlay: widget.onPlay,
        onLike: widget.onLike,
        onAddToPlaylist: widget.onAddToPlaylist,
        onRemoveFromPlaylist: widget.onRemoveFromPlaylist,
        onArtist: _enableArtistLinks ? widget.onOpenArtist : null,
        onAlbum: widget.kind == CollectionDetailKind.album
            ? null
            : widget.onOpenAlbum,
        showAlbum: widget.kind != CollectionDetailKind.album,
        emptyText: '暂无歌曲',
        canLoadMore: widget.songsCanLoadMore,
        loadingMore: widget.songsLoadingMore,
        onLoadMore: widget.onLoadMoreSongs,
      );
    }
    if (widget.kind == CollectionDetailKind.artist && tab == 'MV') {
      return SongPanel(
        key: PageStorageKey('${widget.storageKeyPrefix}:artist-mvs'),
        title: 'MV',
        songs: widget.artistMvs,
        currentSong: widget.currentSong,
        isPlaying: widget.isPlaying,
        compactRows: true,
        filterText: _filterText,
        reversed: _reversed,
        onPlay: widget.onPlay,
        onLike: widget.onLike,
        onAddToPlaylist: null,
        onRemoveFromPlaylist: null,
        onArtist: null,
        onAlbum: null,
        showAlbum: true,
        emptyText: '暂无MV',
        canLoadMore: widget.artistMvsCanLoadMore,
        loadingMore: widget.artistMvsLoadingMore,
        onLoadMore: widget.onLoadMoreArtistMvs,
      );
    }
    if (widget.kind == CollectionDetailKind.artist &&
        tab == '专辑' &&
        widget.relatedItems.isNotEmpty) {
      return _CatalogGrid(
        storageKey: PageStorageKey('${widget.storageKeyPrefix}:artist-albums'),
        items: widget.relatedItems,
        onTap: widget.onOpenCatalog,
        canLoadMore: widget.relatedItemsCanLoadMore,
        loadingMore: widget.relatedItemsLoadingMore,
        onLoadMore: widget.onLoadMoreRelatedItems,
      );
    }
    if (widget.kind == CollectionDetailKind.artist && tab == '相似歌手') {
      if (widget.similarArtists.isEmpty) {
        return Center(
          child: Text('暂无相似歌手', style: TextStyle(color: AppColors.muted)),
        );
      }
      return SearchCatalogList(
        storageKey: PageStorageKey(
          '${widget.storageKeyPrefix}:similar-artists',
        ),
        items: widget.similarArtists,
        emptyText: '暂无相似歌手',
        onSelected: widget.onOpenCatalog,
      );
    }
    return _FacetGrid(
      songs: songs,
      artists: tab == '歌手',
      storageKey: PageStorageKey('${widget.storageKeyPrefix}:facet:$tab'),
      onTap: tab == '歌手' ? widget.onOpenArtist : widget.onOpenAlbum,
    );
  }

  bool get _enableArtistLinks =>
      widget.onOpenArtist != null &&
      widget.kind != CollectionDetailKind.artist &&
      !widget.openedFromArtist;

  List<Song> _songsForDisplay() {
    // Keep the complete artist metadata returned by the API. Replacing it with
    // the current artist used to hide collaborators on artist detail pages.
    return widget.songs;
  }
}

class _CatalogGrid extends StatefulWidget {
  const _CatalogGrid({
    required this.items,
    required this.onTap,
    required this.storageKey,
    required this.canLoadMore,
    required this.loadingMore,
    required this.onLoadMore,
  });

  final List<SearchCatalogItem> items;
  final ValueChanged<SearchCatalogItem> onTap;
  final PageStorageKey<String> storageKey;
  final bool canLoadMore;
  final bool loadingMore;
  final VoidCallback onLoadMore;

  @override
  State<_CatalogGrid> createState() => _CatalogGridState();
}

class _CatalogGridState extends State<_CatalogGrid> {
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
  }

  @override
  void didUpdateWidget(covariant _CatalogGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.canLoadMore && widget.items.length != oldWidget.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
    }
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!widget.canLoadMore || widget.loadingMore || !_controller.hasClients) {
      return;
    }
    final position = _controller.position;
    if (position.extentAfter < 900) {
      widget.onLoadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      key: widget.storageKey,
      controller: _controller,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 230,
              mainAxisExtent: 76,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = widget.items[index];
              return _CatalogGridTile(item: item, onTap: widget.onTap);
            }, childCount: widget.items.length),
          ),
        ),
        SliverToBoxAdapter(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: widget.loadingMore
                ? Padding(
                    key: const ValueKey('album-loading'),
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.divider),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                '正在加载更多专辑',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey('album-loading-empty')),
          ),
        ),
      ],
    );
  }
}

class _CatalogGridTile extends StatefulWidget {
  const _CatalogGridTile({required this.item, required this.onTap});

  final SearchCatalogItem item;
  final ValueChanged<SearchCatalogItem> onTap;

  @override
  State<_CatalogGridTile> createState() => _CatalogGridTileState();
}

class _CatalogGridTileState extends State<_CatalogGridTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final isDark = AppColors.isDark;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onTap(item),
        child: HoverFloatBuilder(
          hovered: _hovered,
          hoverOffsetY: -2.0,
          hoverScale: 1.014,
          builder: (context, t) {
            final hoverBg = Color.alphaBlend(
              AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.07),
              AppGlass.surface,
            );
            final hoverBorder = AppColors.primary.withValues(
              alpha: isDark ? 0.36 : 0.24,
            );
            return Container(
              decoration: BoxDecoration(
                color: Color.lerp(AppGlass.surface, hoverBg, t),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(
                  color: Color.lerp(AppGlass.border, hoverBorder, t)!,
                ),
                boxShadow: t > 0
                    ? [
                        BoxShadow(
                          color: AppColors.primary.withValues(
                            alpha: (isDark ? 0.16 : 0.12) * t,
                          ),
                          blurRadius: 14,
                          offset: Offset(0, 5 * t),
                        ),
                      ]
                    : (isDark ? null : AppShadows.soft),
              ),
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Transform.scale(
                      scale: 1.0 + 0.03 * t,
                      child: Container(
                        width: 50,
                        height: 50,
                        color: AppColors.surfaceMuted,
                        child: item.imageUrl == null
                            ? Icon(Icons.album_rounded, color: AppColors.muted)
                            : Image.network(
                                item.imageUrl!,
                                fit: BoxFit.cover,
                                cacheWidth: (50 * pixelRatio).round(),
                                gaplessPlayback: true,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _hovered
                                ? AppColors.primaryPressed
                                : AppColors.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.formattedReleaseDate ?? item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FacetGrid extends StatelessWidget {
  const _FacetGrid({
    required this.songs,
    required this.artists,
    required this.storageKey,
    required this.onTap,
  });

  final List<Song> songs;
  final bool artists;
  final PageStorageKey<String> storageKey;
  final ValueChanged<Song>? onTap;

  @override
  Widget build(BuildContext context) {
    final unique = <String, Song>{};
    for (final song in songs) {
      final artistLabel = _facetArtistLabel(song.artist);
      if (artists && artistLabel == '群星') continue;
      final key = artists ? artistLabel : '${song.albumId}:${song.album}';
      if (key.trim().isNotEmpty && key != '未知歌手' && key != 'null:未知专辑') {
        unique.putIfAbsent(
          key,
          () => artists ? song.copyWith(artist: artistLabel) : song,
        );
      }
    }
    final values = unique.values.toList();
    if (values.isEmpty) {
      return Center(
        child: Text(
          artists ? '暂无歌手信息' : '暂无专辑信息',
          style: TextStyle(color: AppColors.faint),
        ),
      );
    }
    return GridView.builder(
      key: storageKey,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 230,
        mainAxisExtent: 76,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: values.length,
      itemBuilder: (context, index) {
        final song = values[index];
        return _FacetGridTile(
          song: song,
          artists: artists,
          onTap: onTap == null ? null : () => onTap!(song),
        );
      },
    );
  }
}

class _FacetGridTile extends StatefulWidget {
  const _FacetGridTile({
    required this.song,
    required this.artists,
    required this.onTap,
  });

  final Song song;
  final bool artists;
  final VoidCallback? onTap;

  @override
  State<_FacetGridTile> createState() => _FacetGridTileState();
}

class _FacetGridTileState extends State<_FacetGridTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final clickable = widget.onTap != null;
    final song = widget.song;

    return MouseRegion(
      cursor: clickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: clickable ? (_) => setState(() => _hovered = true) : null,
      onExit: clickable ? (_) => setState(() => _hovered = false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: HoverFloatBuilder(
          hovered: clickable && _hovered,
          hoverOffsetY: -2.0,
          hoverScale: 1.014,
          builder: (context, t) {
            final hoverBg = Color.alphaBlend(
              AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.07),
              AppGlass.surface,
            );
            final hoverBorder = AppColors.primary.withValues(
              alpha: isDark ? 0.36 : 0.24,
            );
            return Container(
              decoration: BoxDecoration(
                color: Color.lerp(AppGlass.surface, hoverBg, t),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(
                  color: Color.lerp(AppGlass.border, hoverBorder, t)!,
                ),
                boxShadow: t > 0
                    ? [
                        BoxShadow(
                          color: AppColors.primary.withValues(
                            alpha: (isDark ? 0.16 : 0.12) * t,
                          ),
                          blurRadius: 14,
                          offset: Offset(0, 5 * t),
                        ),
                      ]
                    : (isDark ? null : AppShadows.soft),
              ),
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      widget.artists ? 25 : AppRadius.sm,
                    ),
                    child: Transform.scale(
                      scale: 1.0 + 0.03 * t,
                      child: Container(
                        width: 50,
                        height: 50,
                        color: AppColors.surfaceMuted,
                        child: widget.artists
                            ? Icon(Icons.person_rounded, color: AppColors.muted)
                            : song.coverUrl == null
                            ? Icon(Icons.album_rounded, color: AppColors.muted)
                            : Image.network(
                                song.coverUrl!,
                                fit: BoxFit.cover,
                                cacheWidth: (50 * pixelRatio).round(),
                                gaplessPlayback: true,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      widget.artists ? song.artist : song.album,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: (clickable && _hovered)
                            ? AppColors.primaryPressed
                            : AppColors.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

String _facetArtistLabel(String value) {
  final cleaned = value
      .replaceAll(RegExp(r'^[\s/\\|,，、]+|[\s/\\|,，、]+$'), '')
      .trim();
  final hasText = RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(cleaned);
  if (!hasText) return '群星';
  final lower = cleaned.toLowerCase();
  if (lower == '未知歌手' ||
      lower == 'unknown' ||
      lower == 'unknown artist' ||
      lower == 'null') {
    return '群星';
  }
  return cleaned;
}

class _RankSelectorButton extends StatefulWidget {
  const _RankSelectorButton({required this.rank, required this.onTap});

  final RankChartItem rank;
  final VoidCallback onTap;

  @override
  State<_RankSelectorButton> createState() => _RankSelectorButtonState();
}

class _RankSelectorButtonState extends State<_RankSelectorButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _hovered
                ? AppColors.primary.withValues(alpha: isDark ? 0.18 : 0.10)
                : AppColors.primary.withValues(alpha: isDark ? 0.08 : 0.045),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: _hovered
                  ? AppColors.primary.withValues(alpha: isDark ? 0.38 : 0.22)
                  : AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.10),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.leaderboard_rounded,
                size: 15,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  widget.rank.cleanName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _hovered ? AppColors.primaryPressed : AppColors.text,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: _hovered ? AppColors.primary : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
