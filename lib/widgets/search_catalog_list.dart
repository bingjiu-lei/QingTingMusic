import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../models/search_catalog_item.dart';
import '../theme/app_theme.dart';

class SearchCatalogList extends StatefulWidget {
  const SearchCatalogList({
    super.key,
    required this.items,
    required this.emptyText,
    required this.onSelected,
    this.storageKey,
    this.canLoadMore = false,
    this.loadingMore = false,
    this.loadMoreError,
    this.onLoadMore,
    this.onRetryLoadMore,
  });

  final List<SearchCatalogItem> items;
  final String emptyText;
  final ValueChanged<SearchCatalogItem> onSelected;
  final PageStorageKey<String>? storageKey;
  final bool canLoadMore;
  final bool loadingMore;
  final String? loadMoreError;
  final VoidCallback? onLoadMore;
  final VoidCallback? onRetryLoadMore;

  @override
  State<SearchCatalogList> createState() => _SearchCatalogListState();
}

class _SearchCatalogListState extends State<SearchCatalogList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
  }

  @override
  void didUpdateWidget(covariant SearchCatalogList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.canLoadMore && widget.items.length != oldWidget.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleScroll());
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!mounted ||
        !widget.canLoadMore ||
        widget.loadingMore ||
        _scrollController.positions.length != 1) {
      return;
    }
    if (_scrollController.position.extentAfter < 600) {
      widget.onLoadMore?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return Center(
        child: Text(
          widget.emptyText,
          style: TextStyle(color: AppColors.faint, fontSize: 13),
        ),
      );
    }

    final showFooter = widget.loadingMore || widget.loadMoreError != null;
    return ListView.separated(
      key: widget.storageKey,
      controller: _scrollController,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
      scrollCacheExtent: const ScrollCacheExtent.pixels(720),
      itemCount: widget.items.length + (showFooter ? 1 : 0),
      separatorBuilder: (_, index) {
        if (index >= widget.items.length - 1) return const SizedBox.shrink();
        return Divider(
          height: 1,
          thickness: 0.5,
          color: AppColors.divider.withValues(
            alpha: AppColors.isDark ? 0.72 : 0.8,
          ),
        );
      },
      itemBuilder: (context, index) {
        if (index >= widget.items.length) {
          if (widget.loadingMore) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: TextButton(
                onPressed: widget.onRetryLoadMore,
                child: Text(widget.loadMoreError!),
              ),
            ),
          );
        }
        return _CatalogTile(
          item: widget.items[index],
          onSelected: widget.onSelected,
        );
      },
    );
  }
}

class _CatalogTile extends StatefulWidget {
  const _CatalogTile({required this.item, required this.onSelected});

  final SearchCatalogItem item;
  final ValueChanged<SearchCatalogItem> onSelected;

  @override
  State<_CatalogTile> createState() => _CatalogTileState();
}

class _CatalogTileState extends State<_CatalogTile> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = AppColors.isDark;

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
        onTap: () => widget.onSelected(item),
        child: AnimatedScale(
          scale: _pressed
              ? 0.98
              : _hovered
              ? 1.01
              : 1.0,
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.curve,
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _hovered
                  ? AppColors.primary.withValues(alpha: isDark ? 0.08 : 0.04)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              children: [
                _CatalogImage(item: item),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Tooltip(
                        message: item.title,
                        waitDuration: const Duration(milliseconds: 450),
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _hovered
                                ? AppColors.primaryPressed
                                : AppColors.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (item.category != SearchCategory.artist ||
                          (item.subtitle.isNotEmpty &&
                              item.subtitle != '歌手')) ...[
                        const SizedBox(height: 3),
                        Text(
                          (item.category == SearchCategory.album &&
                                  item.formattedReleaseDate != null)
                              ? (item.subtitle == '未知歌手' ||
                                        item.subtitle.isEmpty
                                    ? item.formattedReleaseDate!
                                    : '${item.subtitle}  ·  ${item.formattedReleaseDate}')
                              : item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                AnimatedSlide(
                  offset: _hovered ? const Offset(0.15, 0) : Offset.zero,
                  duration: AppMotion.fast,
                  curve: AppMotion.curve,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: _hovered ? AppColors.primary : AppColors.faint,
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CatalogImage extends StatelessWidget {
  const _CatalogImage({required this.item});

  final SearchCatalogItem item;

  @override
  Widget build(BuildContext context) {
    final imageUrl = item.imageUrl?.trim();
    final icon = switch (item.category) {
      SearchCategory.album => Icons.album_rounded,
      SearchCategory.artist => Icons.person_rounded,
      SearchCategory.playlist => Icons.queue_music_rounded,
      SearchCategory.song => Icons.music_note_rounded,
      SearchCategory.mv => Icons.smart_display_rounded,
      SearchCategory.bilibili => Icons.tv_rounded,
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(
        item.category == SearchCategory.artist ? 24 : AppRadius.sm,
      ),
      child: Container(
        width: 44,
        height: 44,
        color: AppColors.surfaceMuted,
        child: imageUrl == null || imageUrl.isEmpty
            ? Icon(icon, color: AppColors.muted, size: 22)
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    Icon(icon, color: AppColors.muted, size: 22),
              ),
      ),
    );
  }
}

class SearchCatalogSkeleton extends StatefulWidget {
  const SearchCatalogSkeleton({
    super.key,
    this.circularThumb = false,
    this.rowCount = 7,
  });

  final bool circularThumb;
  final int rowCount;

  @override
  State<SearchCatalogSkeleton> createState() => _SearchCatalogSkeletonState();
}

class _SearchCatalogSkeletonState extends State<SearchCatalogSkeleton>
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
    final primaryBar = AppColors.text.withValues(alpha: isDark ? 0.085 : 0.065);
    final secondaryBar = AppColors.text.withValues(
      alpha: isDark ? 0.055 : 0.042,
    );
    final coverFill = AppColors.primary.withValues(alpha: isDark ? 0.10 : 0.06);

    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return Opacity(opacity: 0.58 + 0.42 * t, child: child);
      },
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
        itemCount: widget.rowCount,
        itemExtent: 65.0,
        itemBuilder: (context, index) {
          final titleWidth = 140.0 + ((index * 31) % 88);
          final subtitleWidth = 84.0 + ((index * 23) % 64);
          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: coverFill,
                          borderRadius: BorderRadius.circular(
                            widget.circularThumb ? 24 : AppRadius.sm,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: titleWidth,
                              height: 12,
                              decoration: BoxDecoration(
                                color: primaryBar,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: subtitleWidth,
                              height: 9.5,
                              decoration: BoxDecoration(
                                color: secondaryBar,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: secondaryBar,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
              Divider(
                height: 1,
                thickness: 0.5,
                color: AppColors.divider.withValues(alpha: isDark ? 0.72 : 0.8),
              ),
            ],
          );
        },
      ),
    );
  }
}
