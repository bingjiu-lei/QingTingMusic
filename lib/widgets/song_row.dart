import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../theme/app_theme.dart';
import 'album_art.dart';
import 'app_icon_button.dart';

class SongRow extends StatefulWidget {
  const SongRow({
    super.key,
    required this.song,
    required this.index,
    required this.onPlay,
    this.onLike,
    this.onArtist,
    this.onArtistLink,
    this.onAlbum,
    this.onAddToPlaylist,
    this.onRemoveFromPlaylist,
    this.removeTooltip = '从歌单移除',
    this.isCurrent = false,
    this.isPlaying = false,
    this.compact = false,
    this.showAlbum = true,
  });

  final Song song;
  final int index;
  final VoidCallback onPlay;
  final VoidCallback? onLike;
  final VoidCallback? onArtist;
  final ValueChanged<SongArtist>? onArtistLink;
  final VoidCallback? onAlbum;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onRemoveFromPlaylist;
  final String removeTooltip;
  final bool isCurrent;
  final bool isPlaying;
  final bool compact;
  final bool showAlbum;

  @override
  State<SongRow> createState() => _SongRowState();
}

class _SongRowState extends State<SongRow> with TickerProviderStateMixin {
  bool _hovered = false;
  late final AnimationController _playbackController;

  @override
  void initState() {
    super.initState();
    _playbackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    );
    _syncPlaybackAnimation();
  }

  @override
  void didUpdateWidget(covariant SongRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isCurrent != widget.isCurrent ||
        oldWidget.isPlaying != widget.isPlaying) {
      _syncPlaybackAnimation();
    }
  }

  void _syncPlaybackAnimation() {
    if (widget.isCurrent && widget.isPlaying) {
      _playbackController.repeat();
    } else {
      _playbackController.stop();
      _playbackController.value = 0;
    }
  }

  @override
  void dispose() {
    _playbackController.dispose();
    super.dispose();
  }

  void _showMobileActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Row(
                children: [
                  AlbumArt(
                    size: 42,
                    imageUrl: widget.song.coverUrl,
                    emphasized: widget.isCurrent,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: AppColors.divider),
              const SizedBox(height: 4),
              if (widget.onLike != null)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    widget.song.liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: widget.song.liked
                        ? AppColors.favorite
                        : AppColors.text,
                  ),
                  title: Text(
                    widget.song.isMv
                        ? (widget.song.liked ? '取消收藏MV' : '收藏MV')
                        : (widget.song.liked ? '取消收藏' : '收藏'),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onLike?.call();
                  },
                ),
              if (widget.onAddToPlaylist != null &&
                  widget.song.canAddToPlaylist)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    Icons.playlist_add_rounded,
                    color: AppColors.text,
                  ),
                  title: const Text('添加到歌单'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onAddToPlaylist?.call();
                  },
                ),
              if (widget.onArtist != null || widget.onArtistLink != null)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    Icons.person_outline_rounded,
                    color: AppColors.text,
                  ),
                  title: const Text('查看歌手'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    if (widget.onArtist != null) {
                      widget.onArtist!.call();
                    } else if (widget.onArtistLink != null &&
                        widget.song.artists.isNotEmpty) {
                      widget.onArtistLink!(widget.song.artists.first);
                    }
                  },
                ),
              if (widget.onAlbum != null &&
                  widget.song.album.trim().isNotEmpty &&
                  widget.song.album.trim() != '未知专辑')
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(Icons.album_outlined, color: AppColors.text),
                  title: Text('查看专辑：${widget.song.album}'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onAlbum?.call();
                  },
                ),
              if (widget.onRemoveFromPlaylist != null)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger,
                  ),
                  title: Text(
                    widget.removeTooltip,
                    style: TextStyle(color: AppColors.danger),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onRemoveFromPlaylist?.call();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.isCurrent;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final height = isMobile
        ? (widget.compact ? 58.0 : 64.0)
        : (widget.compact ? 58.0 : 66.0);
    final hasMobileActions =
        (widget.onAddToPlaylist != null && widget.song.canAddToPlaylist) ||
        widget.onRemoveFromPlaylist != null ||
        widget.onArtist != null ||
        widget.onArtistLink != null ||
        (widget.onAlbum != null &&
            widget.song.album.trim().isNotEmpty &&
            widget.song.album.trim() != '未知专辑');

    final isDark = AppColors.isDark;

    return MouseRegion(
      cursor: SystemMouseCursors.basic,
      onEnter: isMobile ? null : (_) => setState(() => _hovered = true),
      onExit: isMobile ? null : (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: isMobile ? widget.onPlay : null,
        onDoubleTap: isMobile ? null : widget.onPlay,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 4 : 10,
            vertical: 1.5,
          ),
          child: AnimatedScale(
            scale: (!isMobile && _hovered) ? 1.01 : 1.0,
            duration: AppMotion.fast,
            curve: AppMotion.curve,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.curve,
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: active
                    ? AppColors.primary.withValues(alpha: isDark ? 0.20 : 0.10)
                    : _hovered
                    ? AppColors.primary.withValues(alpha: isDark ? 0.08 : 0.04)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: active
                    ? Border.all(
                        color: AppColors.primary.withValues(
                          alpha: isDark ? 0.38 : 0.22,
                        ),
                        width: 1,
                      )
                    : null,
              ),
              child: Row(
                children: [
                  if (!isMobile)
                    SizedBox(
                      width: 42,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 120),
                          child: _hovered
                              ? AppIconButton.ghost(
                                  key: const ValueKey('row-play'),
                                  tooltip: active && widget.isPlaying
                                      ? '暂停'
                                      : '播放这首歌',
                                  onPressed: widget.onPlay,
                                  icon: active && widget.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 32,
                                  iconSize: 20,
                                  iconColor: AppColors.primary,
                                  hoverIconColor: AppColors.primary,
                                  shadowColor: AppColors.primary,
                                  scaleFactor: 1.10,
                                )
                              : active
                              ? AnimatedBuilder(
                                  animation: _playbackController,
                                  key: const ValueKey('row-eq'),
                                  builder: (context, _) => _PlaybackBars(
                                    isPlaying: widget.isPlaying,
                                    progress: _playbackController.value,
                                  ),
                                )
                              : Text(
                                  '${widget.index + 1}'.padLeft(2, '0'),
                                  key: const ValueKey('row-index'),
                                  style: TextStyle(
                                    color: AppColors.faint,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  AlbumArt(
                    size: isMobile ? 42 : (widget.compact ? 38 : 44),
                    emphasized: active,
                    imageUrl: widget.song.coverUrl,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (isMobile && active) ...[
                              AnimatedBuilder(
                                animation: _playbackController,
                                builder: (context, _) => _PlaybackBars(
                                  isPlaying: widget.isPlaying,
                                  progress: _playbackController.value,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                widget.song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: active
                                      ? AppColors.primaryPressed
                                      : AppColors.text,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        SongArtistLine(
                          song: widget.song,
                          onArtist: isMobile ? null : widget.onArtist,
                          onArtistLink: isMobile ? null : widget.onArtistLink,
                        ),
                      ],
                    ),
                  ),
                  if (widget.showAlbum && !isMobile)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final albumName = widget.song.album.trim();
                          final hasAlbum =
                              albumName.isNotEmpty && albumName != '未知专辑';
                          final tap = hasAlbum ? widget.onAlbum : null;
                          final clickable = tap != null;
                          return MouseRegion(
                            cursor: tap == null
                                ? SystemMouseCursors.basic
                                : SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: tap,
                              child: Text(
                                hasAlbum ? widget.song.album : '-',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: hasAlbum
                                      ? clickable
                                            ? AppColors.primaryPressed
                                            : AppColors.muted
                                      : AppColors.faint,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (widget.onLike != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: AppIconButton.ghost(
                        icon: widget.song.liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        tooltip: widget.song.isMv
                            ? (widget.song.liked ? '取消收藏MV' : '收藏MV')
                            : (widget.song.liked ? '取消收藏' : '收藏'),
                        onPressed: widget.onLike,
                        size: 32,
                        iconSize: 18,
                        selected: widget.song.liked,
                        selectedColor: AppColors.favorite,
                        selectedBackgroundColor: Colors.transparent,
                        iconColor: AppColors.faint,
                        hoverIconColor: AppColors.favorite,
                        shadowColor: AppColors.favorite,
                      ),
                    ),
                  if (!isMobile &&
                      widget.onAddToPlaylist != null &&
                      widget.song.canAddToPlaylist)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: IgnorePointer(
                        ignoring: !_hovered,
                        child: AnimatedOpacity(
                          opacity: _hovered ? 1 : 0,
                          duration: const Duration(milliseconds: 120),
                          child: AppIconButton.ghost(
                            tooltip: '添加到歌单',
                            onPressed: widget.onAddToPlaylist,
                            icon: Icons.playlist_add_rounded,
                            size: 32,
                            iconSize: 18,
                            iconColor: AppColors.muted,
                            hoverIconColor: AppColors.primary,
                            shadowColor: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  if (!isMobile && widget.onRemoveFromPlaylist != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: IgnorePointer(
                        ignoring: !_hovered,
                        child: AnimatedOpacity(
                          opacity: _hovered ? 1 : 0,
                          duration: const Duration(milliseconds: 120),
                          child: AppIconButton.ghost(
                            tooltip: widget.removeTooltip,
                            onPressed: widget.onRemoveFromPlaylist,
                            icon: Icons.delete_outline_rounded,
                            size: 32,
                            iconSize: 17,
                            iconColor: AppColors.muted,
                            hoverIconColor: AppColors.danger,
                            shadowColor: AppColors.danger,
                          ),
                        ),
                      ),
                    ),
                  if (isMobile && hasMobileActions)
                    AppIconButton.ghost(
                      tooltip: '更多操作',
                      onPressed: () => _showMobileActions(context),
                      icon: Icons.more_vert_rounded,
                      size: 36,
                      iconSize: 19,
                      iconColor: AppColors.muted,
                    ),
                  if (!isMobile) ...[
                    const SizedBox(width: 8),
                    Text(
                      formatDuration(widget.song.duration),
                      style: AppTypography.timeCode(12, color: AppColors.muted),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaybackBars extends StatelessWidget {
  const _PlaybackBars({required this.isPlaying, required this.progress});

  final bool isPlaying;
  final double progress;

  @override
  Widget build(BuildContext context) {
    const phases = [0.0, 2.1, 4.2];
    const heights = [8.0, 14.0, 10.0];
    return SizedBox(
      key: const ValueKey('row-bars'),
      width: 20,
      height: 18,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(3, (index) {
          final wave =
              (math.sin(progress * math.pi * 2 + phases[index]) + 1) / 2;
          final scale = isPlaying ? 0.42 + wave * 0.58 : 0.42;
          return Padding(
            padding: EdgeInsets.only(right: index == 2 ? 0 : 2),
            child: Transform.scale(
              alignment: Alignment.bottomCenter,
              scaleY: scale,
              child: Container(
                width: 2.5,
                height: heights[index],
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class SongArtistLine extends StatelessWidget {
  const SongArtistLine({
    super.key,
    required this.song,
    this.onArtist,
    this.onArtistLink,
    this.fontSize = 12,
  });

  final Song song;
  final VoidCallback? onArtist;
  final ValueChanged<SongArtist>? onArtistLink;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final artists = visibleSongArtists(song);
    final fallbackArtist = _fallbackArtistLabel(song.artist);
    if (artists.isEmpty) {
      return Text(
        fallbackArtist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: AppColors.muted, fontSize: fontSize),
      );
    }
    if (artists.length == 1) {
      final artist = artists.first;
      final onTap = onArtistLink == null
          ? onArtist
          : () => onArtistLink!(artist);
      return MouseRegion(
        cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Text(
            artist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: onTap == null ? AppColors.muted : AppColors.primaryPressed,
              fontSize: fontSize,
            ),
          ),
        ),
      );
    }
    if (onArtistLink == null) {
      return Text(
        _artistJoin(artists),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: AppColors.muted, fontSize: fontSize),
      );
    }

    return SizedBox(
      height: 17,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < artists.length; index++) ...[
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: InkWell(
                  onTap: () => onArtistLink!(artists[index]),
                  borderRadius: BorderRadius.circular(4),
                  child: Text(
                    artists[index].name,
                    maxLines: 1,
                    style: TextStyle(
                      color: AppColors.primaryPressed,
                      fontSize: fontSize,
                    ),
                  ),
                ),
              ),
              if (index != artists.length - 1)
                Text(
                  ' / ',
                  style: TextStyle(color: AppColors.muted, fontSize: fontSize),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

List<SongArtist> visibleSongArtists(Song song) {
  final result = <SongArtist>[];
  final seen = <String>{};

  if (song.artists.isNotEmpty) {
    for (final artist in song.artists) {
      final name = _normalizeArtistName(artist.name);
      if (!_hasVisibleText(name) ||
          _isPlaceholderArtist(name) ||
          !seen.add(name)) {
        continue;
      }
      result.add(SongArtist(name: name, id: artist.id));
    }
    if (result.isNotEmpty) return result;
  }

  final fallbackNames = splitSongArtistNames(song.artist);
  final isSingleArtist = fallbackNames.length == 1;
  for (final name in fallbackNames) {
    if (seen.add(name)) {
      result.add(
        SongArtist(name: name, id: isSingleArtist ? song.artistId : null),
      );
    }
  }
  return result;
}

List<String> splitSongArtistNames(String value) {
  final normalized = value
      .replaceAll('、', '/')
      .replaceAll('，', '/')
      .replaceAll(',', '/')
      .replaceAll('&', '/')
      .replaceAll(RegExp(r'\s+feat\.?\s+', caseSensitive: false), '/')
      .replaceAll(RegExp(r'\s+ft\.?\s+', caseSensitive: false), '/');
  return normalized
      .split(RegExp(r'\s*/\s*'))
      .map(_normalizeArtistName)
      .where((name) => _hasVisibleText(name) && !_isPlaceholderArtist(name))
      .toList();
}

String _artistJoin(List<SongArtist> artists) =>
    artists.map((artist) => artist.name).join(' / ');

String _fallbackArtistLabel(String value) {
  final cleaned = _normalizeArtistName(value);
  if (_hasVisibleText(cleaned) && !_isPlaceholderArtist(cleaned)) {
    return cleaned;
  }
  return '群星';
}

String _normalizeArtistName(String value) {
  return value.replaceAll(RegExp(r'^[\s/\\|,，、]+|[\s/\\|,，、]+$'), '').trim();
}

bool _hasVisibleText(String value) {
  return RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(value);
}

bool _isPlaceholderArtist(String value) {
  final text = value.trim().toLowerCase();
  return text == '未知歌手' ||
      text == 'unknown' ||
      text == 'unknown artist' ||
      text == 'null';
}

String formatDuration(Duration value) {
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
