import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../controllers/music_search_controller.dart';
import '../models/search_catalog_item.dart';
import '../models/song.dart';
import '../theme/app_theme.dart';
import '../widgets/glass.dart';
import '../widgets/list_scroll_actions.dart';
import '../widgets/search_catalog_list.dart';
import '../widgets/song_panel.dart';
import '../widgets/song_row.dart';
import '../widgets/smooth_mouse_scroll.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.controller,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
    required this.onPlayAll,
    required this.onLogin,
    required this.onOpenCatalog,
    required this.onLike,
    required this.onAddToPlaylist,
    required this.onOpenArtist,
    required this.onOpenAlbum,
    this.isFavorite,
    this.enableMvFeature = true,
    this.enableBilibiliFeature = false,
  });

  final MusicSearchController controller;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;
  final ValueChanged<List<Song>> onPlayAll;
  final VoidCallback onLogin;
  final ValueChanged<SearchCatalogItem> onOpenCatalog;
  final ValueChanged<Song> onLike;
  final ValueChanged<Song> onAddToPlaylist;
  final ValueChanged<Song> onOpenArtist;
  final ValueChanged<Song> onOpenAlbum;
  final bool Function(Song)? isFavorite;
  final bool enableMvFeature;
  final bool enableBilibiliFeature;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const double _searchBarHeight = 54.0;
  static const double _resultsTop = _searchBarHeight + 16.0;

  late final TextEditingController _textController;
  late final FocusNode _focusNode;
  final Object _searchTapRegionGroup = Object();
  double _lastPromptTopGap = 0.0;
  bool _suppressTextListener = false;
  bool _keepBarPinned = false;
  bool _isFieldFocused = false;
  bool _suppressSuggestionsOverlay = false;

  @override
  void initState() {
    super.initState();
    _keepBarPinned = widget.controller.hasSearched;
    _textController = TextEditingController(text: widget.controller.keyword);
    _textController.addListener(_handleTextControllerChanged);
    _focusNode = FocusNode(debugLabel: 'SearchFieldFocusNode')
      ..addListener(_handleFocusChanged);
  }

  void _handleFocusChanged() {
    final hasFocus = _focusNode.hasFocus;
    if (_isFieldFocused == hasFocus) return;
    setState(() {
      _isFieldFocused = hasFocus;
      if (!hasFocus) {
        _suppressSuggestionsOverlay = true;
      }
    });
  }

  bool get _shouldShowSuggestionsOverlay =>
      widget.controller.hasSearched &&
      widget.controller.keyword.trim().isNotEmpty &&
      widget.controller.suggestions.isNotEmpty &&
      _isFieldFocused &&
      !_suppressSuggestionsOverlay;

  void _dismissSuggestionsOverlay() {
    if (_suppressSuggestionsOverlay) return;
    setState(() => _suppressSuggestionsOverlay = true);
  }

  void _handleEscape() {
    if (_shouldShowSuggestionsOverlay) {
      _dismissSuggestionsOverlay();
      return;
    }
    _clearSearch();
  }

  @override
  void didUpdateWidget(SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enableMvFeature &&
        widget.controller.category == SearchCategory.mv) {
      widget.controller.selectCategory(SearchCategory.song);
    }
    if (!widget.enableBilibiliFeature &&
        widget.controller.category == SearchCategory.bilibili) {
      widget.controller.selectCategory(SearchCategory.song);
    }
  }

  void _setSearchText(String value) {
    _suppressTextListener = true;
    _textController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _suppressTextListener = false;
  }

  void _triggerSearch(Future<void> Function() action, {String? fillText}) {
    final effectiveText = (fillText ?? _textController.text).trim();
    if (effectiveText.isEmpty) return;
    if (fillText != null) {
      _setSearchText(fillText);
    }
    _suppressSuggestionsOverlay = true;
    _keepBarPinned = true;
    setState(() {});
    unawaited(action());
  }

  void _clearSearch() {
    _keepBarPinned = false;
    _suppressSuggestionsOverlay = true;
    _textController.clear();
    if (widget.controller.keyword.isNotEmpty || widget.controller.hasSearched) {
      widget.controller.updateKeyword('');
    }
    _focusNode.requestFocus();
    setState(() {});
  }

  void _handleTextControllerChanged() {
    if (_suppressTextListener) return;
    // IME 正在组词时，TextEditingValue 会带有非空的 composing 区间。
    // 此时不能同步搜索状态：Windows 候选窗仍依赖这次组合输入，
    // 任何搜索状态变更都会让结果区和父级监听器重建，偶发打断候选窗。
    final value = _textController.value;
    final composing = value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    if (value.text == widget.controller.keyword) return;

    _suppressSuggestionsOverlay = value.text.trim().isEmpty;
    widget.controller.updateKeyword(value.text);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _textController.removeListener(_handleTextControllerChanged);
    _textController.dispose();
    _focusNode
      ..removeListener(_handleFocusChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _focusNode.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      },
      child: Builder(
        builder: (context) {
          final searchField = TapRegion(
            groupId: _searchTapRegionGroup,
            onTapOutside: (_) => _dismissSuggestionsOverlay(),
            child: _searchField(),
          );
          final availableHeight = (MediaQuery.sizeOf(context).height - 130)
              .clamp(320.0, 2000.0);
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 14, 12),
            child: AnimatedBuilder(
              animation: widget.controller,
              child: searchField,
              builder: (context, field) {
                const barTransitionDuration = Duration(milliseconds: 220);
                const barTransitionCurve = Curves.easeOutCubic;
                if (widget.controller.hasSearched && !_keepBarPinned) {
                  _keepBarPinned = true;
                }
                final showSearchedLayout =
                    widget.controller.hasSearched || _keepBarPinned;
                final isIdle =
                    !showSearchedLayout &&
                    widget.controller.keyword.trim().isEmpty;
                final idleTopGap = math.min(
                  76.0,
                  math.max(24.0, availableHeight * 0.11),
                );
                final topGap = showSearchedLayout
                    ? 0.0
                    : (isIdle ? idleTopGap : 16.0);
                if (!showSearchedLayout) {
                  _lastPromptTopGap = topGap;
                }
                final showOverlay = _shouldShowSuggestionsOverlay;
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.topCenter,
                  children: [
                    // 底层：结果区固定在最终几何位置，避免随上方搜索框动画逐帧挤压重排。
                    Positioned.fill(
                      top: _resultsTop,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 240),
                            reverseDuration: const Duration(milliseconds: 90),
                            switchInCurve: const Interval(
                              0.22,
                              1.0,
                              curve: Curves.easeOutCubic,
                            ),
                            switchOutCurve: Curves.easeInQuad,
                            layoutBuilder: (currentChild, previousChildren) {
                              return Stack(
                                alignment: Alignment.topCenter,
                                fit: StackFit.expand,
                                children: [...previousChildren, ?currentChild],
                              );
                            },
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.025),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: widget.controller.hasSearched
                                ? _SearchResults(
                                    key: const ValueKey('search-results'),
                                    controller: widget.controller,
                                    currentSong: widget.currentSong,
                                    isPlaying: widget.isPlaying,
                                    onPlay: widget.onPlay,
                                    onPlayAll: widget.onPlayAll,
                                    onLogin: widget.onLogin,
                                    onOpenCatalog: widget.onOpenCatalog,
                                    onLike: widget.onLike,
                                    onAddToPlaylist: widget.onAddToPlaylist,
                                    onOpenArtist: widget.onOpenArtist,
                                    onOpenAlbum: widget.onOpenAlbum,
                                    isFavorite: widget.isFavorite,
                                    enableMvFeature: widget.enableMvFeature,
                                    enableBilibiliFeature:
                                        widget.enableBilibiliFeature,
                                  )
                                : const SizedBox.shrink(
                                    key: ValueKey('search-results-empty'),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    // 中层：历史/空闲态联想在原地淡出，不随搜索框上移跳动。
                    AnimatedPositioned(
                      duration: barTransitionDuration,
                      curve: barTransitionCurve,
                      top: _lastPromptTopGap + _resultsTop,
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        ignoring: showSearchedLayout,
                        child: SmoothViewSwitcher(
                          duration: const Duration(milliseconds: 140),
                          reverseDuration: const Duration(milliseconds: 80),
                          beginOffset: const Offset(0, 0.008),
                          child: _promptContent(showSearchedLayout),
                        ),
                      ),
                    ),
                    // 浮层：已有结果时输入框聚焦后的联想下拉框。
                    Positioned(
                      top: _resultsTop - 8,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        ignoring: !showOverlay,
                        child: AnimatedOpacity(
                          opacity: showOverlay ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 130),
                          curve: Curves.easeOutCubic,
                          child: AnimatedSlide(
                            offset: showOverlay
                                ? Offset.zero
                                : const Offset(0, -0.025),
                            duration: const Duration(milliseconds: 130),
                            curve: Curves.easeOutCubic,
                            child: showOverlay
                                ? TextFieldTapRegion(
                                    child: TapRegion(
                                      groupId: _searchTapRegionGroup,
                                      child: _Suggestions(
                                        values: widget.controller.suggestions,
                                        floating: true,
                                        maxWidth: 900,
                                        onSelected: (value) => _triggerSearch(
                                          () => widget.controller.search(value),
                                          fillText: value,
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                    // 顶层：输入框在 IME 组合期间保持稳定，不随搜索结果、联想状态重建。
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: AnimatedPadding(
                          duration: barTransitionDuration,
                          curve: barTransitionCurve,
                          padding: EdgeInsets.only(top: topGap),
                          child: AnimatedContainer(
                            duration: barTransitionDuration,
                            curve: barTransitionCurve,
                            constraints: BoxConstraints(
                              maxWidth: showSearchedLayout ? 900 : 640,
                            ),
                            child: field,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _searchField() {
    final isDark = AppColors.isDark;
    return SizedBox(
      height: _searchBarHeight,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: isDark ? 0.08 : 0.04),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: isDark ? 0.42 : 0.28),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.07),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: TextField(
          controller: _textController,
          focusNode: _focusNode,
          autofocus: true,
          textAlignVertical: TextAlignVertical.center,
          textInputAction: TextInputAction.search,
          onSubmitted: (value) =>
              _triggerSearch(() => widget.controller.search(value)),
          style: AppTypography.style(15.5, 600, color: AppColors.text),
          decoration: InputDecoration(
            hintText: '搜索歌曲、歌单、歌手或专辑...',
            hintStyle: AppTypography.style(15, 500, color: AppColors.faint),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Icon(
                Icons.search_rounded,
                color: AppColors.primary,
                size: 22,
              ),
            ),
            // 保持右侧结构尺寸恒定，避免首个拼音输入时内部尺寸跳变导致光标位移打断 IME 组合态
            suffixIcon: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: IgnorePointer(
                ignoring: _textController.text.isEmpty,
                child: AnimatedOpacity(
                  opacity: _textController.text.isEmpty ? 0.0 : 1.0,
                  duration: AppMotion.fast,
                  child: IconButton(
                    tooltip: '清空',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: _clearSearch,
                    icon: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: AppGlass.surfaceSoft,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppGlass.border),
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    );
  }

  Widget _promptContent(bool showSearchedLayout) {
    if (showSearchedLayout) {
      return const SizedBox.shrink(key: ValueKey('prompt-hidden'));
    }

    final controller = widget.controller;
    if (controller.keyword.trim().isNotEmpty) {
      return _Suggestions(
        key: const ValueKey('search-suggestions'),
        values: controller.suggestions,
        maxWidth: _keepBarPinned ? 900 : 640,
        onSelected: (value) =>
            _triggerSearch(() => controller.search(value), fillText: value),
      );
    }

    return _SearchHistory(
      key: const ValueKey('search-history'),
      values: controller.history,
      maxWidth: _keepBarPinned ? 900 : 640,
      onSelected: (value) =>
          _triggerSearch(() => controller.useHistory(value), fillText: value),
      onRemove: controller.removeHistory,
      onClear: controller.clearHistory,
    );
  }
}

class _SearchPromptShell extends StatelessWidget {
  const _SearchPromptShell({
    required this.title,
    required this.icon,
    required this.child,
    this.maxWidth = 900,
    this.floating = false,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final double maxWidth;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final surface = GlassSurface(
      radius: AppRadius.xl,
      blur: floating ? 14 : null,
      showBorder: !floating,
      tint: floating
          ? AppColors.surface.withValues(alpha: isDark ? 0.98 : 0.985)
          : null,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      shadows: floating
          ? AppShadows.popover
          : (isDark ? null : AppShadows.soft),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 4, 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: AppTypography.style(14.5, 750, color: AppColors.text),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: floating
            ? DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(
                    color: AppColors.primary.withValues(
                      alpha: isDark ? 0.24 : 0.16,
                    ),
                  ),
                ),
                child: surface,
              )
            : surface,
      ),
    );
  }
}

class _PromptTile extends StatefulWidget {
  const _PromptTile({
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_PromptTile> createState() => _PromptTileState();
}

class _PromptTileState extends State<_PromptTile> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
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
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed
              ? 0.98
              : _hovered
              ? 1.01
              : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOutQuad,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOutQuad,
            height: 46,
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _hovered
                  ? AppColors.primary.withValues(alpha: isDark ? 0.10 : 0.05)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(
                color: _hovered
                    ? AppColors.primary.withValues(alpha: isDark ? 0.25 : 0.15)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 4),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppColors.primary.withValues(
                          alpha: isDark ? 0.25 : 0.14,
                        ),
                        AppColors.accent.withValues(
                          alpha: isDark ? 0.20 : 0.10,
                        ),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: AppColors.primary.withValues(
                        alpha: isDark ? 0.20 : 0.12,
                      ),
                    ),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 16,
                    color: _hovered
                        ? AppColors.primaryPressed
                        : AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.style(
                      14,
                      _hovered ? 700 : 600,
                      color: _hovered
                          ? AppColors.primaryPressed
                          : AppColors.text,
                    ),
                  ),
                ),
                AnimatedSlide(
                  offset: _hovered ? const Offset(0.12, 0) : Offset.zero,
                  duration: AppMotion.fast,
                  curve: AppMotion.curve,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.north_west_rounded,
                      color: _hovered ? AppColors.primary : AppColors.faint,
                      size: 16,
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
}

class _SearchResults extends StatefulWidget {
  const _SearchResults({
    super.key,
    required this.controller,
    required this.currentSong,
    required this.isPlaying,
    required this.onPlay,
    required this.onPlayAll,
    required this.onLogin,
    required this.onOpenCatalog,
    required this.onLike,
    required this.onAddToPlaylist,
    required this.onOpenArtist,
    required this.onOpenAlbum,
    this.isFavorite,
    this.enableMvFeature = true,
    this.enableBilibiliFeature = false,
  });

  final MusicSearchController controller;
  final Song? currentSong;
  final bool isPlaying;
  final SongPlayRequest onPlay;
  final ValueChanged<List<Song>> onPlayAll;
  final VoidCallback onLogin;
  final ValueChanged<SearchCatalogItem> onOpenCatalog;
  final ValueChanged<Song> onLike;
  final ValueChanged<Song> onAddToPlaylist;
  final ValueChanged<Song> onOpenArtist;
  final ValueChanged<Song> onOpenAlbum;
  final bool Function(Song)? isFavorite;
  final bool enableMvFeature;
  final bool enableBilibiliFeature;

  @override
  State<_SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<_SearchResults> {
  final ScrollController _scrollController = ScrollController();

  List<SearchCategory> get _availableCategories => [
    for (final category in SearchCategory.values)
      if ((widget.enableMvFeature || category != SearchCategory.mv) &&
          (widget.enableBilibiliFeature || category != SearchCategory.bilibili))
        category,
  ];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  void _handleScroll() {
    final controller = widget.controller;
    if (!mounted ||
        !controller.canLoadMore ||
        _scrollController.positions.length != 1) {
      return;
    }
    if (_scrollController.position.extentAfter < 600) {
      unawaited(controller.loadMore());
    }
  }

  @override
  void didUpdateWidget(_SearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enableMvFeature &&
        widget.controller.category == SearchCategory.mv) {
      widget.controller.selectCategory(SearchCategory.song);
    }
    if (!widget.enableBilibiliFeature &&
        widget.controller.category == SearchCategory.bilibili) {
      widget.controller.selectCategory(SearchCategory.song);
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  int? get _currentIndex {
    final current = widget.currentSong;
    if (current == null) return null;
    final isMv = widget.controller.category == SearchCategory.mv;
    final results = isMv
        ? widget.controller.catalogResults.map((item) => item.toSong()).toList()
        : widget.controller.results;
    for (var i = 0; i < results.length; i++) {
      if (results[i].id == current.id) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return GlassSurface(
      radius: AppRadius.xl,
      tint: AppGlass.surfaceStrong,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      shadows: AppColors.isDark ? null : AppShadows.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text('搜索结果', style: AppTypography.panelTitle),
                if (((controller.category == SearchCategory.song ||
                            controller.category == SearchCategory.bilibili) &&
                        controller.results.isNotEmpty) ||
                    (controller.category == SearchCategory.mv &&
                        controller.catalogResults.isNotEmpty)) ...[
                  const SizedBox(width: 8),
                  PlayAllHeaderButton(
                    onTap: () {
                      if (controller.category == SearchCategory.song ||
                          controller.category == SearchCategory.bilibili) {
                        widget.onPlayAll(controller.results);
                      } else {
                        final mvSongs = controller.catalogResults
                            .map((item) => item.toSong())
                            .map(
                              (s) => s.copyWith(
                                liked: widget.isFavorite?.call(s) ?? s.liked,
                              ),
                            )
                            .toList();
                        widget.onPlayAll(mvSongs);
                      }
                    },
                    songCount:
                        (controller.category == SearchCategory.song ||
                            controller.category == SearchCategory.bilibili)
                        ? controller.results.length
                        : controller.catalogResults.length,
                    size: 36,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          GlassTabBar(
            dense: true,
            tabs: [for (final category in _availableCategories) category.label],
            selectedIndex: _availableCategories.contains(controller.category)
                ? _availableCategories.indexOf(controller.category)
                : 0,
            onChanged: (index) =>
                controller.selectCategory(_availableCategories[index]),
          ),
          if (controller.category == SearchCategory.bilibili) ...[
            const SizedBox(height: 8),
            GlassTabBar(
              dense: true,
              tabs: [for (final s in OtherSourceSubCategory.values) s.label],
              selectedIndex: OtherSourceSubCategory.values.indexOf(
                controller.otherSource,
              ),
              onChanged: (index) => controller.selectOtherSource(
                OtherSourceSubCategory.values[index],
              ),
            ),
          ],
          const SizedBox(height: 4),
          Expanded(
            child: ClipRect(
              child: Stack(
                children: [
                  Builder(
                    builder: (context) {
                      final bodyState =
                          (controller.isLoading && !_hasVisibleData())
                          ? 'loading'
                          : (controller.errorText != null ? 'error' : 'data');
                      final bodyChild = KeyedSubtree(
                        key: ValueKey(
                          'search-cat-${controller.category.name}-${controller.otherSource.name}-$bodyState',
                        ),
                        child: _body(),
                      );
                      return SmoothViewSwitcher(
                        duration: const Duration(milliseconds: 165),
                        reverseDuration: const Duration(milliseconds: 70),
                        beginOffset: const Offset(0, 0.006),
                        child: _hasVisibleData()
                            ? ShaderMask(
                                key: ValueKey(
                                  'search-mask-${controller.category.name}-${controller.otherSource.name}',
                                ),
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) =>
                                    const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.white,
                                        Colors.white,
                                        Colors.transparent,
                                      ],
                                      stops: [0, 0.022, 0.965, 1],
                                    ).createShader(bounds),
                                child: bodyChild,
                              )
                            : bodyChild,
                      );
                    },
                  ),
                  if (controller.isLoading && _hasVisibleData())
                    const Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (controller.category == SearchCategory.song ||
                      controller.category == SearchCategory.bilibili ||
                      controller.category == SearchCategory.mv)
                    ListScrollActions(
                      controller: _scrollController,
                      currentIndex: _currentIndex,
                      itemExtent: 59.0,
                      scrollPadding: controller.matchedArtist != null
                          ? 8.0 + _MatchedArtistStrip.totalExtent
                          : 8.0,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final controller = widget.controller;
    if (controller.isLoading && !_hasVisibleData()) {
      if (controller.category == SearchCategory.song ||
          controller.category == SearchCategory.mv ||
          controller.category == SearchCategory.bilibili) {
        return SongPanelSkeleton(
          wrapInPanel: false,
          showAlbum: controller.category == SearchCategory.song,
          rowCount: 7,
        );
      }
      return SearchCatalogSkeleton(
        circularThumb: controller.category == SearchCategory.artist,
      );
    }
    if (controller.errorText != null) {
      return _SearchError(
        message: controller.errorText!,
        showLogin: controller.requiresLogin,
        onLogin: widget.onLogin,
      );
    }
    if (controller.category == SearchCategory.song ||
        controller.category == SearchCategory.bilibili ||
        controller.category == SearchCategory.mv) {
      final isMv = controller.category == SearchCategory.mv;
      final isBili = controller.category == SearchCategory.bilibili;
      final songs = isMv
          ? controller.catalogResults
                .map((item) => item.toSong())
                .map(
                  (song) => song.copyWith(
                    liked: widget.isFavorite?.call(song) ?? song.liked,
                  ),
                )
                .toList()
          : controller.results;

      if (songs.isEmpty) {
        return Center(
          child: Text(
            isMv ? '没有找到相关MV' : (isBili ? '没有找到相关内容' : '没有找到相关单曲'),
            style: AppTypography.style(13, 500, color: AppColors.faint),
          ),
        );
      }
      final matchedArtist = controller.matchedArtist;
      final hasMatchedArtist = matchedArtist != null;
      final hasLoadMoreFooter =
          controller.isLoadingMore || controller.loadMoreError != null;
      return SmoothMouseScroll(
        controller: _scrollController,
        child: ListView.separated(
          key: PageStorageKey(
            'search-${controller.category.name}-${controller.activeQuery.trim().toLowerCase()}',
          ),
          controller: _scrollController,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.only(top: hasMatchedArtist ? 14 : 6, bottom: 20),
          scrollCacheExtent: const ScrollCacheExtent.pixels(900),
          itemCount:
              songs.length +
              (hasMatchedArtist ? 1 : 0) +
              (hasLoadMoreFooter ? 1 : 0),
          separatorBuilder: (_, index) {
            if (hasMatchedArtist && index == 0) {
              return const SizedBox.shrink();
            }
            if (hasLoadMoreFooter &&
                index >= songs.length + (hasMatchedArtist ? 1 : 0) - 1) {
              return const SizedBox.shrink();
            }
            return Divider(
              height: 1,
              thickness: 0.5,
              color: AppColors.divider.withValues(
                alpha: AppColors.isDark ? 0.72 : 0.8,
              ),
            );
          },
          itemBuilder: (context, index) {
            if (hasMatchedArtist && index == 0) {
              return _MatchedArtistStrip(
                key: ValueKey('matched-artist-${matchedArtist.id}'),
                artist: matchedArtist,
                onTap: () => widget.onOpenCatalog(matchedArtist),
              );
            }
            final songIndex = hasMatchedArtist ? index - 1 : index;
            if (songIndex >= songs.length) {
              if (controller.isLoadingMore) {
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
                    onPressed: () =>
                        unawaited(controller.loadMore(manual: true)),
                    child: Text(controller.loadMoreError!),
                  ),
                ),
              );
            }
            final song = songs[songIndex];
            return SongRow(
              key: ValueKey(song.id),
              song: song,
              index: songIndex,
              compact: true,
              isCurrent: widget.currentSong?.id == song.id,
              isPlaying: widget.isPlaying,
              onPlay: () => widget.onPlay(song, songs),
              onLike: () => widget.onLike(song),
              onAddToPlaylist: (isMv || isBili)
                  ? null
                  : () => widget.onAddToPlaylist(song),
              onArtist: isBili ? null : () => widget.onOpenArtist(song),
              onArtistLink: isBili
                  ? null
                  : (artist) => widget.onOpenArtist(
                      song.copyWith(
                        artist: artist.name,
                        artistId: artist.id,
                        artists: [artist],
                      ),
                    ),
              onAlbum: isBili ? null : () => widget.onOpenAlbum(song),
            );
          },
        ),
      );
    }
    return SearchCatalogList(
      items: controller.catalogResults,
      emptyText: '没有找到相关${controller.category.label}',
      onSelected: widget.onOpenCatalog,
      canLoadMore: controller.canLoadMore,
      loadingMore: controller.isLoadingMore,
      loadMoreError: controller.loadMoreError,
      onLoadMore: () => unawaited(controller.loadMore()),
      onRetryLoadMore: () => unawaited(controller.loadMore(manual: true)),
      storageKey: PageStorageKey(
        'search-${controller.category.name}-${controller.activeQuery.trim().toLowerCase()}',
      ),
    );
  }

  bool _hasVisibleData() {
    final controller = widget.controller;
    return (controller.category == SearchCategory.song ||
            controller.category == SearchCategory.bilibili)
        ? controller.results.isNotEmpty
        : controller.catalogResults.isNotEmpty;
  }
}

class _MatchedArtistStrip extends StatefulWidget {
  const _MatchedArtistStrip({
    super.key,
    required this.artist,
    required this.onTap,
  });

  static const double rowHeight = 52.0;
  static const double totalExtent = rowHeight + 14.0;

  final SearchCatalogItem artist;
  final VoidCallback onTap;

  @override
  State<_MatchedArtistStrip> createState() => _MatchedArtistStripState();
}

class _MatchedArtistStripState extends State<_MatchedArtistStrip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final artist = widget.artist;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: HoverFloatBuilder(
            hovered: _hovered,
            hoverOffsetY: -1.5,
            hoverScale: 1.006,
            builder: (context, t) {
              final restBg = Color.alphaBlend(
                AppColors.primary.withValues(alpha: isDark ? 0.08 : 0.045),
                AppGlass.surface,
              );
              final hoverBg = Color.alphaBlend(
                AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.09),
                AppGlass.surface,
              );
              final restBorder = Color.lerp(
                AppGlass.border,
                AppColors.primary.withValues(alpha: isDark ? 0.28 : 0.20),
                0.55,
              )!;
              final hoverBorder = AppColors.primary.withValues(
                alpha: isDark ? 0.44 : 0.30,
              );
              return Container(
                height: _MatchedArtistStrip.rowHeight,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Color.lerp(restBg, hoverBg, t),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(
                    color: Color.lerp(restBorder, hoverBorder, t)!,
                  ),
                  boxShadow: t > 0
                      ? [
                          BoxShadow(
                            color: AppColors.primary.withValues(
                              alpha: (isDark ? 0.14 : 0.09) * t,
                            ),
                            blurRadius: 12,
                            offset: Offset(0, 3 * t),
                          ),
                        ]
                      : (isDark ? null : AppShadows.soft),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 42,
                      child: Center(
                        child: Text(
                          '歌手',
                          style: AppTypography.style(
                            11,
                            600,
                            color: AppColors.primary.withValues(
                              alpha: isDark ? 0.90 : 0.85,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ClipOval(
                      child: Transform.scale(
                        scale: 1.0 + 0.03 * t,
                        child: Container(
                          width: 38,
                          height: 38,
                          color: AppColors.surfaceMuted,
                          child:
                              (artist.imageUrl == null ||
                                  artist.imageUrl!.isEmpty)
                              ? Icon(
                                  Icons.person_rounded,
                                  color: AppColors.muted,
                                  size: 20,
                                )
                              : Image.network(
                                  artist.imageUrl!,
                                  fit: BoxFit.cover,
                                  cacheWidth: (38 * pixelRatio).round(),
                                  gaplessPlayback: true,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.person_rounded,
                                    color: AppColors.muted,
                                    size: 20,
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
                        style: AppTypography.style(
                          14,
                          700,
                          color: _hovered
                              ? AppColors.primaryPressed
                              : AppColors.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '歌手主页',
                      style: AppTypography.style(
                        12,
                        500,
                        color: _hovered ? AppColors.primary : AppColors.muted,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: _hovered ? AppColors.primary : AppColors.faint,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({
    super.key,
    required this.values,
    required this.onSelected,
    this.floating = false,
    this.maxWidth = 640,
  });

  final List<String> values;
  final ValueChanged<String> onSelected;
  final bool floating;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return floating ? const SizedBox.shrink() : const _SuggestionEmptyState();
    }

    return _SearchPromptShell(
      title: '相关搜索',
      icon: Icons.auto_awesome_rounded,
      maxWidth: maxWidth,
      floating: floating,
      child: ListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: values.length,
        itemBuilder: (context, index) {
          final value = values[index];
          return _PromptTile(
            value: value,
            icon: Icons.search_rounded,
            onTap: () => onSelected(value),
          );
        },
      ),
    );
  }
}

class _RecentSearchEmptyState extends StatelessWidget {
  const _RecentSearchEmptyState();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? const Color(0xFFF2F5F8)
        : const Color(0xFF171A1F);
    final mutedColor = isDark
        ? Colors.white.withValues(alpha: 0.60)
        : const Color(0xFF7A8491);

    return Align(
      alignment: const Alignment(0, -0.22),
      child: SizedBox(
        width: 520,
        height: 220,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 72,
              top: 28,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(
                    alpha: isDark ? 0.12 : 0.06,
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              right: 74,
              bottom: 28,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(
                    alpha: isDark ? 0.12 : 0.06,
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.primary, AppColors.accent],
                    ),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.22)
                          : AppGlass.highlight,
                    ),
                    boxShadow: AppShadows.primaryGlow,
                  ),
                  child: const Icon(
                    Icons.search_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 18),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeInOut,
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                  ),
                  child: const Text('下一首喜欢的歌，就从这里找到'),
                ),
                const SizedBox(height: 8),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeInOut,
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: mutedColor,
                  ),
                  child: const Text('搜索歌曲、歌手、歌单或专辑'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionEmptyState extends StatelessWidget {
  const _SuggestionEmptyState();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 72),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.primary.withValues(alpha: 0.16),
                    AppColors.accent.withValues(alpha: 0.12),
                  ],
                ),
                shape: BoxShape.circle,
                border: Border.all(color: AppGlass.border),
              ),
              child: Icon(
                Icons.search_rounded,
                color: AppColors.primary,
                size: 25,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '搜索你想听的音乐',
              style: AppTypography.style(15, 700, color: AppColors.text),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchError extends StatelessWidget {
  const _SearchError({
    required this.message,
    required this.showLogin,
    required this.onLogin,
  });

  final String message;
  final bool showLogin;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            showLogin ? Icons.person_outline_rounded : Icons.cloud_off_rounded,
            color: AppColors.faint,
            size: 34,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            style: AppTypography.style(14, 500, color: AppColors.muted),
          ),
          if (showLogin) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onLogin,
              icon: const Icon(Icons.qr_code_rounded, size: 18),
              label: const Text('扫码登录'),
            ),
          ],
        ],
      ),
    );
  }
}

class _SearchHistory extends StatelessWidget {
  const _SearchHistory({
    super.key,
    required this.values,
    required this.onSelected,
    required this.onRemove,
    required this.onClear,
    this.maxWidth = 640,
  });

  final List<String> values;
  final ValueChanged<String> onSelected;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return const _RecentSearchEmptyState();
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 2, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.history_rounded,
                    size: 16,
                    color: AppColors.primary.withValues(alpha: 0.85),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '最近搜索',
                    style: AppTypography.style(13, 700, color: AppColors.muted),
                  ),
                  const Spacer(),
                  _ClearHistoryButton(onTap: onClear),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final value in values)
                        _HistoryTagChip(
                          value: value,
                          onTap: () => onSelected(value),
                          onRemove: () => onRemove(value),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClearHistoryButton extends StatefulWidget {
  const _ClearHistoryButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_ClearHistoryButton> createState() => _ClearHistoryButtonState();
}

class _ClearHistoryButtonState extends State<_ClearHistoryButton> {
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
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: _hovered
                ? AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.delete_sweep_outlined,
                size: 14,
                color: _hovered ? AppColors.primary : AppColors.faint,
              ),
              const SizedBox(width: 4),
              Text(
                '清空',
                style: AppTypography.style(
                  12,
                  600,
                  color: _hovered ? AppColors.primary : AppColors.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryTagChip extends StatefulWidget {
  const _HistoryTagChip({
    required this.value,
    required this.onTap,
    required this.onRemove,
  });

  final String value;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  State<_HistoryTagChip> createState() => _HistoryTagChipState();
}

class _HistoryTagChipState extends State<_HistoryTagChip> {
  bool _hovered = false;
  bool _pressed = false;
  bool _deleteHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final idleBg = isDark
        ? Color.alphaBlend(
            AppColors.primary.withValues(alpha: 0.06),
            AppGlass.surface,
          )
        : AppGlass.surface;
    final bgColor = _hovered
        ? AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.09)
        : idleBg;
    final borderColor = _hovered
        ? AppColors.primary.withValues(alpha: isDark ? 0.38 : 0.22)
        : AppColors.primary.withValues(alpha: isDark ? 0.16 : 0.10);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
        _deleteHovered = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed
              ? 0.96
              : _hovered
              ? 1.02
              : 1.0,
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.curve,
            height: 34,
            padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: _hovered
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(
                          alpha: isDark ? 0.16 : 0.08,
                        ),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : (isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    widget.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.style(
                      13,
                      600,
                      color: _hovered
                          ? AppColors.primaryPressed
                          : AppColors.text,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _deleteHovered = true),
                  onExit: (_) => setState(() => _deleteHovered = false),
                  child: Tooltip(
                    message: '删除记录',
                    waitDuration: const Duration(milliseconds: 400),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onRemove,
                      child: AnimatedContainer(
                        duration: AppMotion.fast,
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _deleteHovered
                              ? AppColors.primary.withValues(
                                  alpha: isDark ? 0.22 : 0.14,
                                )
                              : Colors.transparent,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: _deleteHovered
                              ? AppColors.primaryPressed
                              : (_hovered
                                    ? AppColors.primary.withValues(alpha: 0.85)
                                    : AppColors.faint.withValues(alpha: 0.55)),
                        ),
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
}
