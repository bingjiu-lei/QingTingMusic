import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/recommendation_controller.dart';
import '../models/rank_chart_item.dart';
import '../models/search_catalog_item.dart';
import '../models/song.dart';
import '../theme/app_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/glass.dart';
import '../widgets/preparing_dots.dart';
import '../widgets/rank_picker_dialog.dart';
import '../widgets/song_panel.dart';

const double _recommendationMaxWidth = 1080;
const double _heroHeight = 198;

class _AlphabetRail extends StatelessWidget {
  const _AlphabetRail({required this.selectedLetter, required this.onSelect});

  final String selectedLetter;
  final ValueChanged<String> onSelect;

  static const _letters = [
    '全部',
    'A',
    'B',
    'C',
    'D',
    'E',
    'F',
    'G',
    'H',
    'I',
    'J',
    'K',
    'L',
    'M',
    'N',
    'O',
    'P',
    'Q',
    'R',
    'S',
    'T',
    'U',
    'V',
    'W',
    'X',
    'Y',
    'Z',
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    return Container(
      width: 36,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.035)
            : Colors.black.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.04),
        ),
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final letter in _letters) _buildLetterItem(letter, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLetterItem(String letter, bool isDark) {
    final isSelected = selectedLetter == letter;
    final isAll = letter == '全部';
    final displayText = isAll ? '全' : letter;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(letter),
        child: Container(
          width: 28,
          height: 22,
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.35),
                      blurRadius: 4,
                      offset: const Offset(0, 1.5),
                    ),
                  ]
                : null,
          ),
          child: Text(
            displayText,
            style: TextStyle(
              fontSize: isAll ? 11.5 : 12.5,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? Colors.white : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ArtistDirectoryView extends StatelessWidget {
  const _ArtistDirectoryView({
    required this.controller,
    required this.onOpenArtist,
  });

  final RecommendationController controller;
  final ValueChanged<SearchCatalogItem> onOpenArtist;

  static const double _railWidth = 36;
  static const double _columnGap = 14;

  @override
  Widget build(BuildContext context) {
    final artists =
        controller.artistDirectory?.artistsFor(controller.artistLetter) ??
        const <SearchCatalogItem>[];

    const typeOptions = [(0, '全部'), (1, '华语'), (2, '欧美'), (5, '日本'), (6, '韩国')];
    final typeIndex = typeOptions.indexWhere(
      (opt) => opt.$1 == controller.artistType,
    );
    final safeTypeIndex = typeIndex >= 0 ? typeIndex : 0;

    const sexOptions = [(0, '全部'), (1, '男歌手'), (2, '女歌手'), (3, '乐队组合')];
    final sexIndex = sexOptions.indexWhere(
      (opt) => opt.$1 == controller.artistSexType,
    );
    final safeSexIndex = sexIndex >= 0 ? sexIndex : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: _railWidth,
                    child: Center(
                      child: Text(
                        '地区',
                        style: AppTypography.style(
                          11,
                          600,
                          color: AppColors.faint,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: _columnGap),
                  GlassTabBar(
                    tabs: const ['全部', '华语', '欧美', '日本', '韩国'],
                    selectedIndex: safeTypeIndex,
                    onChanged: (index) =>
                        controller.selectArtistType(typeOptions[index].$1),
                    dense: true,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: _railWidth,
                    child: Center(
                      child: Text(
                        '分类',
                        style: AppTypography.style(
                          11,
                          600,
                          color: AppColors.faint,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: _columnGap),
                  GlassTabBar(
                    tabs: const ['全部', '男歌手', '女歌手', '乐队组合'],
                    selectedIndex: safeSexIndex,
                    onChanged: (index) =>
                        controller.selectArtistSexType(sexOptions[index].$1),
                    dense: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _railWidth,
                child: _AlphabetRail(
                  selectedLetter: controller.artistLetter,
                  onSelect: controller.selectArtistLetter,
                ),
              ),
              const SizedBox(width: _columnGap),
              Expanded(
                child: SmoothViewSwitcher(
                  duration: const Duration(milliseconds: 165),
                  reverseDuration: const Duration(milliseconds: 70),
                  child: CustomScrollView(
                    key: ValueKey(
                      'artist-dir-${controller.artistType}-${controller.artistSexType}-${controller.artistLetter}-${controller.loadingArtists}',
                    ),
                    slivers: [
                      if (controller.loadingArtists)
                        SliverFillRemaining(
                          child: Center(
                            child: PreparingDots(color: AppColors.primary),
                          ),
                        )
                      else if (controller.artistError != null)
                        SliverFillRemaining(
                          child: Center(
                            child: TextButton.icon(
                              onPressed: () =>
                                  controller.loadArtists(refresh: true),
                              icon: const Icon(Icons.refresh_rounded),
                              label: Text(controller.artistError!),
                            ),
                          ),
                        )
                      else if (artists.isEmpty)
                        SliverFillRemaining(
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  controller.artistLetter == '全部'
                                      ? '这里暂时没有歌手'
                                      : '未找到首字母为 “${controller.artistLetter}” 的歌手',
                                  style: AppTypography.pageSubtitle,
                                ),
                                if (controller.artistLetter != '全部') ...[
                                  const SizedBox(height: 12),
                                  TextButton(
                                    onPressed: () =>
                                        controller.selectArtistLetter('全部'),
                                    child: const Text('查看全部'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
                          sliver: SliverGrid(
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 220,
                                  mainAxisExtent: 64,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                ),
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => _ArtistTile(
                                artist: artists[index],
                                onTap: () => onOpenArtist(artists[index]),
                              ),
                              childCount: artists.length,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ArtistTile extends StatefulWidget {
  const _ArtistTile({required this.artist, required this.onTap});

  final SearchCatalogItem artist;
  final VoidCallback onTap;

  @override
  State<_ArtistTile> createState() => _ArtistTileState();
}

class _ArtistTileState extends State<_ArtistTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final artist = widget.artist;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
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
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  ClipOval(
                    child: Transform.scale(
                      scale: 1.0 + 0.03 * t,
                      child: Container(
                        width: 46,
                        height: 46,
                        color: AppColors.surfaceMuted,
                        child:
                            (artist.imageUrl == null ||
                                artist.imageUrl!.isEmpty)
                            ? Icon(
                                Icons.person_rounded,
                                color: AppColors.muted,
                                size: 24,
                              )
                            : Image.network(
                                artist.imageUrl!,
                                fit: BoxFit.cover,
                                cacheWidth: (46 * pixelRatio).round(),
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.person_rounded,
                                  color: AppColors.muted,
                                  size: 24,
                                ),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      artist.title,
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

class RecommendationPage extends StatelessWidget {
  const RecommendationPage({
    super.key,
    required this.controller,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
    required this.onPlayFm,
    required this.onOpenDaily,
    required this.onOpenArtist,
    required this.onOpenRank,
  });

  final RecommendationController controller;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;
  final SongPlayRequest onPlayFm;
  final VoidCallback onOpenDaily;
  final ValueChanged<SearchCatalogItem> onOpenArtist;
  final ValueChanged<RankChartItem> onOpenRank;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _recommendationMaxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, headerConstraints) {
                  final compact = headerConstraints.maxWidth < 560;
                  final titleBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('推荐', style: AppTypography.pageTitle),
                      const SizedBox(height: 4),
                      Text(
                        '今天听点喜欢的，也遇见一点新鲜',
                        style: AppTypography.pageSubtitle,
                      ),
                    ],
                  );
                  final tabs = GlassTabBar(
                    tabs: const ['个性推荐', '热门歌手'],
                    selectedIndex: controller.selectedTab,
                    onChanged: controller.selectTab,
                    dense: true,
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [titleBlock, const SizedBox(height: 12), tabs],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 16),
                      tabs,
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Expanded(
                child: SmoothViewSwitcher(
                  duration: const Duration(milliseconds: 175),
                  reverseDuration: const Duration(milliseconds: 75),
                  child: controller.selectedTab == 0
                      ? KeyedSubtree(
                          key: const ValueKey('rec-tab-0'),
                          child: _PersonalRecommendationView(
                            controller: controller,
                            currentSong: currentSong,
                            isPlaying: isPlaying,
                            onPlay: onPlay,
                            onPlayFm: onPlayFm,
                            onOpenDaily: onOpenDaily,
                            onOpenRank: onOpenRank,
                          ),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('rec-tab-1'),
                          child: _ArtistDirectoryView(
                            controller: controller,
                            onOpenArtist: onOpenArtist,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PersonalRecommendationView extends StatelessWidget {
  const _PersonalRecommendationView({
    required this.controller,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
    required this.onPlayFm,
    required this.onOpenDaily,
    required this.onOpenRank,
  });

  final RecommendationController controller;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;
  final SongPlayRequest onPlayFm;
  final VoidCallback onOpenDaily;
  final ValueChanged<RankChartItem> onOpenRank;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const PageStorageKey('recommendation-personal'),
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, heroConstraints) {
            final stacked = heroConstraints.maxWidth < 760;
            final daily = _DailyHero(
              songs: controller.dailySongs,
              loading: controller.loadingDaily,
              error: controller.dailyError,
              onOpen: controller.dailySongs.isEmpty
                  ? () => controller.loadDaily(refresh: true)
                  : onOpenDaily,
              onPlayAll: controller.dailySongs.isEmpty
                  ? () => controller.loadDaily(refresh: true)
                  : () => onPlay(
                      controller.dailySongs.first,
                      controller.dailySongs,
                    ),
            );
            final fm = _FmHero(
              controller: controller,
              currentSong: currentSong,
              isPlaying: isPlaying,
              onPlay: onPlayFm,
            );
            if (stacked) {
              return Column(children: [daily, const SizedBox(height: 14), fm]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: daily),
                const SizedBox(width: 14),
                Expanded(child: fm),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        _RankPreviewSection(
          controller: controller,
          currentSong: currentSong,
          isPlaying: isPlaying,
          onPlay: onPlay,
          onOpenRank: onOpenRank,
        ),
      ],
    ),
  );
}

class _RankPreviewSection extends StatelessWidget {
  const _RankPreviewSection({
    required this.controller,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
    required this.onOpenRank,
  });

  final RecommendationController controller;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;
  final ValueChanged<RankChartItem> onOpenRank;

  @override
  Widget build(BuildContext context) {
    final rank = controller.activeRank;
    final songs = controller.activeRankSongs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '精选榜',
              style: AppTypography.style(17, 750, color: AppColors.text),
            ),
            if (rank != null) ...[
              const SizedBox(width: 8),
              _RankPillSelector(
                rank: rank,
                onTap: () => showRankPickerDialog(
                  context: context,
                  ranks: controller.allRanks,
                  selectedRank: rank,
                  onSelect: (selected) => controller.selectRank(selected),
                ),
              ),
            ],
            const Spacer(),
            if (controller.loadingActiveRank)
              PreparingDots(color: AppColors.primary)
            else if (controller.activeRankError != null)
              TextButton.icon(
                onPressed: () => controller.initActiveRank(refresh: true),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('重试', style: TextStyle(fontSize: 12)),
              )
            else if (rank != null)
              _TextLinkButton(label: '查看全部', onTap: () => onOpenRank(rank)),
          ],
        ),
        const SizedBox(height: 10),
        if (controller.loadingActiveRank && songs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: PreparingDots(color: AppColors.primary)),
          )
        else if (songs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                controller.activeRankError ?? '暂无歌曲',
                style: AppTypography.style(12, 500, color: AppColors.muted),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final previewSongs = songs.take(6).toList();
              if (width < 680) {
                return Column(
                  children: [
                    for (var i = 0; i < previewSongs.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _RankSongCard(
                        index: i + 1,
                        song: previewSongs[i],
                        isCurrent: currentSong?.id == previewSongs[i].id,
                        isPlaying:
                            currentSong?.id == previewSongs[i].id && isPlaying,
                        onTap: () => onPlay(previewSongs[i], songs),
                      ),
                    ],
                  ],
                );
              }

              final rowCount = (previewSongs.length / 2).ceil();
              return Column(
                children: [
                  for (var row = 0; row < rowCount; row++) ...[
                    if (row > 0) const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _RankSongCard(
                            index: row * 2 + 1,
                            song: previewSongs[row * 2],
                            isCurrent:
                                currentSong?.id == previewSongs[row * 2].id,
                            isPlaying:
                                currentSong?.id == previewSongs[row * 2].id &&
                                isPlaying,
                            onTap: () => onPlay(previewSongs[row * 2], songs),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: row * 2 + 1 < previewSongs.length
                              ? _RankSongCard(
                                  index: row * 2 + 2,
                                  song: previewSongs[row * 2 + 1],
                                  isCurrent:
                                      currentSong?.id ==
                                      previewSongs[row * 2 + 1].id,
                                  isPlaying:
                                      currentSong?.id ==
                                          previewSongs[row * 2 + 1].id &&
                                      isPlaying,
                                  onTap: () =>
                                      onPlay(previewSongs[row * 2 + 1], songs),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }
}

class _RankPillSelector extends StatefulWidget {
  const _RankPillSelector({required this.rank, required this.onTap});

  final RankChartItem rank;
  final VoidCallback onTap;

  @override
  State<_RankPillSelector> createState() => _RankPillSelectorState();
}

class _RankPillSelectorState extends State<_RankPillSelector> {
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
          curve: Curves.easeOutQuad,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                size: 13,
                color: AppColors.primary,
              ),
              const SizedBox(width: 5),
              Text(
                widget.rank.cleanName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _hovered ? AppColors.primaryPressed : AppColors.text,
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: _hovered ? AppColors.primary : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RankSongCard extends StatefulWidget {
  const _RankSongCard({
    required this.index,
    required this.song,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final int index;
  final Song song;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  State<_RankSongCard> createState() => _RankSongCardState();
}

class _RankSongCardState extends State<_RankSongCard> {
  bool _hovered = false;
  bool _pressed = false;

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final isTopThree = widget.index <= 3;
    final active = widget.isCurrent;
    final meta = widget.song.album.isNotEmpty
        ? '${widget.song.artist} · ${widget.song.album}'
        : widget.song.artist;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: HoverFloatBuilder(
          hovered: _hovered && !_pressed,
          hoverOffsetY: -1.5,
          hoverScale: 1.008,
          builder: (context, t) {
            final hoverBg = Color.alphaBlend(
              AppColors.primary.withValues(alpha: isDark ? 0.11 : 0.055),
              AppGlass.surface,
            );
            final tint = Color.lerp(AppGlass.surface, hoverBg, t);
            return GlassSurface(
              radius: AppRadius.xl,
              tint: active
                  ? Color.alphaBlend(
                      AppColors.primary.withValues(alpha: isDark ? 0.12 : 0.06),
                      AppGlass.surface,
                    )
                  : tint,
              shadows: t > 0 ? AppShadows.card : AppShadows.soft,
              child: SizedBox(
                height: 58,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          widget.index.toString().padLeft(2, '0'),
                          style:
                              AppTypography.timeCode(
                                12.5,
                                color: isTopThree
                                    ? AppColors.primary
                                    : AppColors.faint,
                              ).copyWith(
                                fontWeight: isTopThree
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      AlbumArt(size: 42, imageUrl: widget.song.coverUrl),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.style(
                                13.5,
                                active ? 700 : 680,
                                color: active || _hovered
                                    ? AppColors.primaryPressed
                                    : AppColors.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.style(
                                11.5,
                                500,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (widget.song.duration > Duration.zero)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            _formatDuration(widget.song.duration),
                            style: AppTypography.timeCode(
                              11.5,
                              color: AppColors.faint,
                            ),
                          ),
                        ),
                      AnimatedOpacity(
                        duration: AppMotion.fast,
                        opacity: _hovered || active ? 1.0 : 0.42,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: _hovered || active
                                ? AppColors.primary.withValues(
                                    alpha: isDark ? 0.20 : 0.12,
                                  )
                                : Colors.transparent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            widget.isPlaying
                                ? Icons.graphic_eq_rounded
                                : Icons.play_arrow_rounded,
                            color: AppColors.primary,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DailyHero extends StatelessWidget {
  const _DailyHero({
    required this.songs,
    required this.loading,
    required this.error,
    required this.onOpen,
    required this.onPlayAll,
  });

  final List<Song> songs;
  final bool loading;
  final String? error;
  final VoidCallback onOpen;
  final VoidCallback onPlayAll;

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    return GlassSurface(
      radius: AppRadius.xxl,
      shadows: AppShadows.card,
      child: SizedBox(
        height: _heroHeight,
        child: Stack(
          children: [
            Positioned(
              right: -46,
              top: -62,
              child: _AuroraBlob(
                size: 168,
                color: AppColors.primary,
                alpha: dark ? 0.10 : 0.06,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const _DateBadge(),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '每日推荐',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.style(
                                      19,
                                      780,
                                      color: AppColors.text,
                                    ),
                                  ),
                                  Text(
                                    songs.isEmpty
                                        ? '每天为你更新'
                                        : '${songs.length} 首 · 为你定制',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.style(
                                      12,
                                      600,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Text(
                          loading ? '正在准备今天的音乐…' : error ?? '从熟悉的声音开始，也留一点未知',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.style(
                            12.5,
                            500,
                            color: error == null
                                ? AppColors.muted
                                : AppColors.danger,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _GlassRoundButton(
                              loading: loading && songs.isEmpty,
                              size: 40,
                              tooltip: '播放每日推荐',
                              onPressed: onPlayAll,
                            ),
                            const SizedBox(width: 10),
                            _DailyListButton(
                              loading: loading && songs.isEmpty,
                              onPressed: onOpen,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: 152, child: _CoverStack(songs: songs)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyListButton extends StatefulWidget {
  const _DailyListButton({required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback onPressed;

  @override
  State<_DailyListButton> createState() => _DailyListButtonState();
}

class _DailyListButtonState extends State<_DailyListButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final disabled = widget.loading;
    return MouseRegion(
      cursor: disabled ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: disabled ? null : widget.onPressed,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _hovered && !disabled
                ? AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.10)
                : AppGlass.surfaceSoft.withValues(alpha: isDark ? 0.52 : 0.66),
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(
              color: _hovered && !disabled
                  ? AppColors.primary.withValues(alpha: isDark ? 0.36 : 0.24)
                  : AppGlass.border.withValues(alpha: isDark ? 0.55 : 0.72),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '查看歌单',
                style: AppTypography.style(
                  12.5,
                  650,
                  color: _hovered && !disabled
                      ? AppColors.primaryPressed
                      : AppColors.text,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: _hovered && !disabled
                    ? AppColors.primary
                    : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateBadge extends StatelessWidget {
  const _DateBadge();

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: isDark ? 0.35 : 0.22),
          width: 1,
        ),
      ),
      child: Text(
        '${DateTime.now().day}',
        style: AppTypography.style(18, 800, color: AppColors.primary),
      ),
    );
  }
}

class _AuroraBlob extends StatelessWidget {
  const _AuroraBlob({
    required this.size,
    required this.color,
    required this.alpha,
  });

  final double size;
  final Color color;
  final double alpha;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
        ),
      ),
    ),
  );
}

class _CoverStack extends StatelessWidget {
  const _CoverStack({required this.songs});

  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    final covers = songs.take(3).toList().reversed.toList();
    if (covers.isEmpty) {
      return Center(
        child: Icon(
          Icons.wb_sunny_rounded,
          color: AppColors.primary.withValues(alpha: 0.42),
          size: 68,
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        for (var index = 0; index < covers.length; index++)
          Transform.translate(
            offset: Offset((index - 1) * 18, (index - 1).abs() * 5),
            child: Transform.rotate(
              angle: (index - 1) * 0.085,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: AppColors.surface, width: 3),
                  boxShadow: AppShadows.card,
                ),
                child: AlbumArt(
                  size: index == covers.length - 1
                      ? 90
                      : (index == 1 ? 92 : 84),
                  imageUrl: covers[index].coverUrl,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FmHero extends StatelessWidget {
  const _FmHero({
    required this.controller,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
  });

  static const _presets = [
    (label: '红心', mode: 'normal', pool: 0),
    (label: '小众', mode: 'small', pool: 1),
    (label: '探索', mode: 'normal', pool: 2),
  ];

  final RecommendationController controller;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;

  Song? get _displaySong {
    if (currentSong != null && controller.isFmSong(currentSong!)) {
      return currentSong;
    }
    return controller.fmSongs.isEmpty ? null : controller.fmSongs.first;
  }

  int get _selectedPresetIndex {
    if (controller.fmMode == 'small') return 1;
    if (controller.fmSongPoolId == 2) return 2;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark;
    final song = _displaySong;
    final isThisFmPlaying =
        song != null && currentSong?.id == song.id && isPlaying;
    final trackMeta = controller.loadingFm
        ? '正在为你匹配下一首…'
        : controller.fmError ??
              (song != null
                  ? (song.album.isNotEmpty
                        ? '${song.artist} · ${song.album}'
                        : song.artist)
                  : '开启属于你的私人电台');

    return GlassSurface(
      radius: AppRadius.xxl,
      shadows: AppShadows.card,
      child: SizedBox(
        height: _heroHeight,
        child: Stack(
          children: [
            Positioned(
              right: -46,
              top: -62,
              child: _AuroraBlob(
                size: 168,
                color: AppColors.primary,
                alpha: dark ? 0.10 : 0.06,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.radio_rounded,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '私人 FM',
                        style: AppTypography.style(
                          19,
                          780,
                          color: AppColors.text,
                        ),
                      ),
                      const Spacer(),
                      IgnorePointer(
                        ignoring: controller.loadingFm,
                        child: AnimatedOpacity(
                          duration: AppMotion.fast,
                          curve: AppMotion.curve,
                          opacity: controller.loadingFm ? 0.6 : 1.0,
                          child: GlassTabBar(
                            dense: true,
                            tabs: const ['红心', '小众', '探索'],
                            selectedIndex: _selectedPresetIndex,
                            onChanged: (index) =>
                                unawaited(_selectPreset(index)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AlbumArt(
                              size: 80,
                              emphasized: song != null,
                              imageUrl: song?.coverUrl,
                            ),
                            Positioned(
                              right: -4,
                              bottom: -4,
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: AppColors.selected,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.surface,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  Icons.graphic_eq_rounded,
                                  size: 13,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song?.title ?? '等待你的第一首歌',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.style(
                                  15.5,
                                  720,
                                  color: AppColors.text,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                trackMeta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.style(
                                  12,
                                  500,
                                  color: controller.fmError == null
                                      ? AppColors.muted
                                      : AppColors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      _GlassRoundButton(
                        loading: controller.loadingFm && song == null,
                        size: 40,
                        icon: isThisFmPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        tooltip: isThisFmPlaying ? '暂停私人 FM' : '播放私人 FM',
                        onPressed: () => unawaited(_playCurrent()),
                      ),
                      const SizedBox(width: 8),
                      _GlassRoundButton(
                        loading: controller.loadingFm,
                        filled: false,
                        size: 34,
                        icon: Icons.skip_next_rounded,
                        tooltip: '换一首',
                        onPressed: () => unawaited(_nextTrack()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectPreset(int index) async {
    final preset = _presets[index];
    final song = await controller.selectFmProfile(
      mode: preset.mode,
      songPoolId: preset.pool,
    );
    if (song != null) onPlay(song, controller.fmSongs);
  }

  Future<void> _playCurrent() async {
    final current = _displaySong;
    if (current != null) {
      onPlay(current, controller.fmSongs);
      return;
    }
    final song = await controller.startFm();
    if (song != null) onPlay(song, controller.fmSongs);
  }

  Future<void> _nextTrack() async {
    final current = _displaySong;
    final next = controller.fmSongs.length > 1
        ? await controller.nextFm(current)
        : await controller.restartFm();
    if (next != null) onPlay(next, controller.fmSongs);
  }
}

class _TextLinkButton extends StatefulWidget {
  const _TextLinkButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_TextLinkButton> createState() => _TextLinkButtonState();
}

class _TextLinkButtonState extends State<_TextLinkButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: AppTypography.style(
                12.5,
                600,
                color: _hovered ? AppColors.primaryPressed : AppColors.muted,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.chevron_right_rounded,
              size: 15,
              color: _hovered ? AppColors.primary : AppColors.muted,
            ),
          ],
        ),
      ),
    ),
  );
}

class _GlassRoundButton extends StatelessWidget {
  const _GlassRoundButton({
    required this.loading,
    required this.tooltip,
    required this.onPressed,
    this.icon = Icons.play_arrow_rounded,
    this.filled = true,
    this.size = 42,
  });

  final bool loading;
  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return AppIconButton.filled(
        tooltip: loading ? '正在准备' : tooltip,
        icon: icon,
        onPressed: loading ? null : onPressed,
        size: size,
        iconSize: 25,
        backgroundColor: AppColors.primary,
        hoverBackgroundColor: AppColors.primaryPressed,
        iconColor: Colors.white,
        hoverIconColor: Colors.white,
        shadowColor: AppColors.primary,
        alwaysGlow: !loading,
        scaleFactor: 1.08,
        child: loading ? const PreparingDots(color: Colors.white) : null,
      );
    }

    return AppIconButton.filled(
      tooltip: tooltip,
      icon: icon,
      onPressed: loading ? null : onPressed,
      size: size,
      iconSize: size * 0.55,
      iconColor: loading ? AppColors.faint : AppColors.primary,
      hoverIconColor: AppColors.primary,
      shadowColor: AppColors.primary,
      scaleFactor: 1.08,
      child: loading ? PreparingDots(color: AppColors.primary) : null,
    );
  }
}
