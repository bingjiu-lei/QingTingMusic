import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/music_library_controller.dart';
import '../models/music_playlist.dart';
import '../models/search_catalog_item.dart';
import '../models/song.dart';
import '../theme/app_theme.dart';
import '../widgets/glass.dart';
import '../widgets/search_catalog_list.dart';
import '../widgets/song_panel.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.controller,
    required this.recentSongs,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
    required this.onPlayAll,
    required this.onLike,
    required this.onAddToPlaylist,
    required this.onOpenArtist,
    required this.onOpenAlbum,
    required this.onOpenPlaylist,
    required this.onOpenCatalog,
    required this.onLogin,
    required this.onCreatePlaylist,
    required this.selectedTab,
    required this.onTabChanged,
    this.enableMvFeature = true,
    this.enableBilibiliFeature = false,
    this.onDeleteCloudSong,
  });

  final MusicLibraryController controller;
  final List<Song> recentSongs;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;
  final ValueChanged<List<Song>> onPlayAll;
  final ValueChanged<Song> onLike;
  final ValueChanged<Song> onAddToPlaylist;
  final ValueChanged<Song> onOpenArtist;
  final ValueChanged<Song> onOpenAlbum;
  final ValueChanged<MusicPlaylist> onOpenPlaylist;
  final ValueChanged<SearchCatalogItem> onOpenCatalog;
  final VoidCallback onLogin;
  final VoidCallback onCreatePlaylist;
  final int selectedTab;
  final ValueChanged<int> onTabChanged;
  final bool enableMvFeature;
  final bool enableBilibiliFeature;
  final ValueChanged<Song>? onDeleteCloudSong;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final TextEditingController _filterController = TextEditingController();
  final FocusNode _filterFocusNode = FocusNode();
  String _filterText = '';
  bool _filterExpanded = false;
  bool _reversed = false;
  bool _headerHovered = false;

  @override
  void dispose() {
    _filterController.dispose();
    _filterFocusNode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedTab >= tabs.length) {
      widget.onTabChanged(0);
    }
  }

  List<(String, LibrarySection)> get tabs => [
    ('歌曲', LibrarySection.songs),
    ('歌单', LibrarySection.playlists),
    ('专辑', LibrarySection.albums),
    ('歌手', LibrarySection.artists),
    ('云盘', LibrarySection.cloud),
    if (widget.enableMvFeature) ('MV', LibrarySection.mv),
    if (widget.enableBilibiliFeature) ('其他', LibrarySection.bilibili),
    ('最近播放', LibrarySection.recent),
  ];

  int get _safeSelectedTab {
    final maxIndex = tabs.length - 1;
    if (widget.selectedTab < 0 || widget.selectedTab > maxIndex) {
      return 0;
    }
    return widget.selectedTab;
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final headerActions = _currentSectionSongs == null
        ? null
        : SongHeaderActions(
            songs: _currentSectionSongs!,
            showPlayAll: false,
            onPlayAll: _currentSectionSongs!.isEmpty
                ? null
                : () => widget.onPlayAll(_currentSectionSongs!),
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
            onRefresh:
                tabs[_safeSelectedTab].$2 == LibrarySection.cloud ||
                    tabs[_safeSelectedTab].$2 == LibrarySection.songs ||
                    tabs[_safeSelectedTab].$2 == LibrarySection.mv ||
                    tabs[_safeSelectedTab].$2 == LibrarySection.bilibili
                ? () => widget.controller.ensureLoaded(
                    tabs[_safeSelectedTab].$2,
                    refresh: true,
                  )
                : null,
            isRefreshing: widget.controller.isLoading(
              tabs[_safeSelectedTab].$2,
            ),
          );
    return Padding(
      padding: isMobile
          ? const EdgeInsets.fromLTRB(12, 4, 12, 8)
          : const EdgeInsets.fromLTRB(8, 6, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MouseRegion(
            onEnter: isMobile
                ? null
                : (_) => setState(() => _headerHovered = true),
            onExit: isMobile
                ? null
                : (_) => setState(() => _headerHovered = false),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  '我的音乐',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: isMobile ? 22 : 25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_currentSectionSongs != null &&
                    _currentSectionSongs!.isNotEmpty) ...[
                  const SizedBox(width: 14),
                  AnimatedOpacity(
                    opacity: (isMobile || _headerHovered) ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    child: IgnorePointer(
                      ignoring: !isMobile && !_headerHovered,
                      child: PlayAllHeaderButton(
                        onTap: () => widget.onPlayAll(_currentSectionSongs!),
                        songCount: _currentSectionSongs!.length,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: isMobile ? 8 : 12),
          if (isMobile) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: GlassTabBar(
                tabs: [for (final tab in tabs) tab.$1],
                selectedIndex: _safeSelectedTab,
                onChanged: (index) {
                  widget.onTabChanged(index);
                  widget.controller.ensureLoaded(tabs[index].$2);
                },
                onReselect: (index) {
                  widget.controller.ensureLoaded(tabs[index].$2, refresh: true);
                },
              ),
            ),
            if (headerActions != null) ...[
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: headerActions),
            ],
          ] else
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: GlassTabBar(
                      tabs: [for (final tab in tabs) tab.$1],
                      selectedIndex: _safeSelectedTab,
                      onChanged: (index) {
                        widget.onTabChanged(index);
                        widget.controller.ensureLoaded(tabs[index].$2);
                      },
                      onReselect: (index) {
                        widget.controller.ensureLoaded(
                          tabs[index].$2,
                          refresh: true,
                        );
                      },
                    ),
                  ),
                ),
                if (headerActions != null) ...[
                  const SizedBox(width: 12),
                  headerActions,
                ],
              ],
            ),
          SizedBox(height: isMobile ? 10 : 16),
          Expanded(child: ClipRect(child: _content())),
        ],
      ),
    );
  }

  List<Song>? get _currentSectionSongs {
    final section = tabs[_safeSelectedTab].$2;
    return switch (section) {
      LibrarySection.songs => widget.controller.sortedFavorites,
      LibrarySection.cloud => widget.controller.sortedCloudSongs,
      LibrarySection.mv => widget.controller.favoriteMvs,
      LibrarySection.bilibili => widget.controller.favoriteBilibiliSongs,
      LibrarySection.recent => widget.recentSongs,
      _ => null,
    };
  }

  Widget _content() {
    final controller = widget.controller;
    final section = tabs[_safeSelectedTab].$2;
    final content = switch (section) {
      LibrarySection.songs => _songs(
        '歌曲',
        controller.sortedFavorites,
        '还没有收藏的歌曲',
        storageKey: const PageStorageKey('library-songs-scroll'),
      ),
      LibrarySection.playlists => _PlaylistGroups(
        created: controller.createdPlaylists,
        collected: controller.collectedPlaylists,
        onOpen: widget.onOpenPlaylist,
        onCreate: widget.onCreatePlaylist,
        storageKey: const PageStorageKey('library-playlists-scroll'),
      ),
      LibrarySection.albums => _PlaylistGrid(
        playlists: controller.sortedAlbums,
        onOpen: widget.onOpenPlaylist,
        emptyText: '还没有收藏的专辑',
        storageKey: const PageStorageKey('library-albums-scroll'),
      ),
      LibrarySection.artists => SearchCatalogList(
        items: controller.followedArtists,
        emptyText: '还没有收藏的歌手',
        onSelected: widget.onOpenCatalog,
        storageKey: const PageStorageKey('library-artists-scroll'),
      ),
      LibrarySection.cloud => _songs(
        '云盘歌曲',
        controller.sortedCloudSongs,
        '云盘中还没有歌曲',
        storageKey: const PageStorageKey('library-cloud-scroll'),
        onRemove: widget.onDeleteCloudSong,
        removeTooltip: '从云盘删除',
      ),
      LibrarySection.mv => _songs(
        'MV',
        controller.favoriteMvs,
        '还没有收藏的MV',
        storageKey: const PageStorageKey('library-mv-scroll'),
      ),
      LibrarySection.bilibili => _songs(
        '其他',
        controller.favoriteBilibiliSongs,
        '还没有收藏的其他音源歌曲',
        storageKey: const PageStorageKey('library-bilibili-scroll'),
        disableMetaLinks: true,
      ),
      LibrarySection.recent => _songs(
        '最近播放',
        widget.recentSongs,
        '还没有播放记录',
        storageKey: const PageStorageKey('library-recent-scroll'),
      ),
    };

    final error = controller.errors[section];
    final isGridSection =
        section == LibrarySection.playlists ||
        section == LibrarySection.albums ||
        section == LibrarySection.artists;
    final Widget activeChild;
    if (error != null && !controller.hasData(section)) {
      activeChild = GlassSurface(
        key: ValueKey('${section.name}:error'),
        radius: AppRadius.xl,
        tint: AppColors.surface.withValues(
          alpha: AppColors.isDark ? 0.72 : 0.80,
        ),
        shadows: AppColors.isDark ? null : AppShadows.soft,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error, style: TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () =>
                    controller.ensureLoaded(section, refresh: true),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    } else if (controller.isLoading(section) && !controller.hasData(section)) {
      activeChild = isGridSection
          ? _GridSectionSkeleton(key: ValueKey('${section.name}:loading'))
          : SongPanelSkeleton(key: ValueKey('${section.name}:loading'));
    } else {
      activeChild = KeyedSubtree(
        key: ValueKey('${section.name}:data'),
        child: content,
      );
    }
    return Stack(
      children: [
        SmoothViewSwitcher(
          duration: const Duration(milliseconds: 175),
          reverseDuration: const Duration(milliseconds: 75),
          child: activeChild,
        ),
        if (controller.isLoading(section) && controller.hasData(section))
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }

  Widget _songs(
    String title,
    List<Song> songs,
    String emptyText, {
    PageStorageKey<String>? storageKey,
    ValueChanged<Song>? onRemove,
    String removeTooltip = '从歌单移除',
    bool disableMetaLinks = false,
  }) {
    return SongPanel(
      key: storageKey,
      filterText: _filterText,
      reversed: _reversed,
      title: title,
      songs: songs,
      currentSong: widget.currentSong,
      isPlaying: widget.isPlaying,
      compactRows: true,
      emptyText: emptyText,
      onPlay: widget.onPlay,
      onLike: widget.onLike,
      onAddToPlaylist: disableMetaLinks ? null : widget.onAddToPlaylist,
      onRemoveFromPlaylist: onRemove,
      removeTooltip: removeTooltip,
      onArtist: disableMetaLinks ? null : widget.onOpenArtist,
      onAlbum: disableMetaLinks ? null : widget.onOpenAlbum,
    );
  }
}

class _PlaylistGroups extends StatelessWidget {
  const _PlaylistGroups({
    required this.created,
    required this.collected,
    required this.onOpen,
    required this.onCreate,
    required this.storageKey,
  });

  final List<MusicPlaylist> created;
  final List<MusicPlaylist> collected;
  final ValueChanged<MusicPlaylist> onOpen;
  final VoidCallback onCreate;
  final PageStorageKey<String> storageKey;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      key: storageKey,
      clipBehavior: Clip.none,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          sliver: SliverToBoxAdapter(
            child: _PlaylistSectionTitle('创建', onCreate: onCreate),
          ),
        ),
        if (created.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            sliver: _PlaylistSliver(playlists: created, onOpen: onOpen),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 22)),
        ] else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  '创建一个歌单，整理你想留下的音乐',
                  style: TextStyle(color: AppColors.faint),
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ],
        if (collected.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            sliver: const SliverToBoxAdapter(child: _SectionTitle('收藏')),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            sliver: _PlaylistSliver(playlists: collected, onOpen: onOpen),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 20)),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Text(
            text,
            style: AppTypography.style(17, 700, color: AppColors.text),
          ),
        ],
      ),
    );
  }
}

class _PlaylistSectionTitle extends StatefulWidget {
  const _PlaylistSectionTitle(this.text, {required this.onCreate});

  final String text;
  final VoidCallback onCreate;

  @override
  State<_PlaylistSectionTitle> createState() => _PlaylistSectionTitleState();
}

class _PlaylistSectionTitleState extends State<_PlaylistSectionTitle> {
  Timer? _hideTimer;
  var _visible = false;

  void _show() {
    _hideTimer?.cancel();
    if (!_visible) setState(() => _visible = true);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return MouseRegion(
      onEnter: isMobile ? null : (_) => _show(),
      onExit: isMobile ? null : (_) => _scheduleHide(),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Text(
              widget.text,
              style: AppTypography.style(17, 700, color: AppColors.text),
            ),
            const SizedBox(width: 8),
            IgnorePointer(
              ignoring: !isMobile && !_visible,
              child: AnimatedOpacity(
                opacity: (isMobile || _visible) ? 1 : 0,
                duration: AppMotion.fast,
                child: AppIconButton.filled(
                  tooltip: '新建歌单',
                  icon: Icons.add_rounded,
                  size: 26,
                  iconSize: 17,
                  onPressed: widget.onCreate,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistSliver extends StatelessWidget {
  const _PlaylistSliver({required this.playlists, required this.onOpen});

  final List<MusicPlaylist> playlists;
  final ValueChanged<MusicPlaylist> onOpen;

  @override
  Widget build(BuildContext context) {
    return SliverGrid(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 260,
        mainAxisExtent: 80,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) =>
            _PlaylistTile(playlist: playlists[index], onOpen: onOpen),
        childCount: playlists.length,
      ),
    );
  }
}

class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid({
    required this.playlists,
    required this.onOpen,
    required this.storageKey,
    this.emptyText = '还没有歌单',
  });

  final List<MusicPlaylist> playlists;
  final ValueChanged<MusicPlaylist> onOpen;
  final PageStorageKey<String> storageKey;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (playlists.isEmpty) {
      return Center(
        child: Text(emptyText, style: TextStyle(color: AppColors.faint)),
      );
    }
    return GridView.builder(
      key: storageKey,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 260,
        mainAxisExtent: 80,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: playlists.length,
      itemBuilder: (context, index) =>
          _PlaylistTile(playlist: playlists[index], onOpen: onOpen),
    );
  }
}

class _PlaylistTile extends StatefulWidget {
  const _PlaylistTile({required this.playlist, required this.onOpen});

  final MusicPlaylist playlist;
  final ValueChanged<MusicPlaylist> onOpen;

  @override
  State<_PlaylistTile> createState() => _PlaylistTileState();
}

class _PlaylistTileState extends State<_PlaylistTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final playlist = widget.playlist;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final isDark = AppColors.isDark;

    final hasOverflow = playlist.name.characters.length > 10;
    final child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onOpen(playlist),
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
                        width: 52,
                        height: 52,
                        color: AppColors.surfaceMuted,
                        child: playlist.coverUrl == null
                            ? Icon(
                                playlist.kind == MusicPlaylistKind.album
                                    ? Icons.album_rounded
                                    : Icons.queue_music_rounded,
                                color: AppColors.muted,
                              )
                            : Image.network(
                                playlist.coverUrl!,
                                fit: BoxFit.cover,
                                cacheWidth: (52 * pixelRatio).round(),
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.queue_music_rounded,
                                  color: AppColors.muted,
                                ),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _hovered
                                ? AppColors.primaryPressed
                                : AppColors.text,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${playlist.songCount} 首',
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

    if (!hasOverflow) return child;

    return Tooltip(
      message: playlist.name,
      waitDuration: const Duration(milliseconds: 650),
      child: child,
    );
  }
}

class _GridSectionSkeleton extends StatefulWidget {
  const _GridSectionSkeleton({super.key});

  @override
  State<_GridSectionSkeleton> createState() => _GridSectionSkeletonState();
}

class _GridSectionSkeletonState extends State<_GridSectionSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final barColor = AppColors.text.withValues(alpha: isDark ? 0.07 : 0.05);
    final thumbColor = AppColors.primary.withValues(
      alpha: isDark ? 0.10 : 0.06,
    );

    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return Opacity(opacity: 0.58 + 0.42 * t, child: child);
      },
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 260,
          mainAxisExtent: 74,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: 12,
        itemBuilder: (_, index) => GlassSurface(
          radius: AppRadius.lg,
          tint: AppColors.surface.withValues(alpha: isDark ? 0.72 : 0.85),
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: thumbColor,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 96.0 + ((index * 19) % 44),
                      height: 11,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 48,
                      height: 9,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
