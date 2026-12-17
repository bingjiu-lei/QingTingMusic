import 'dart:async';

import 'package:flutter/material.dart';

import '../models/music_playlist.dart';
import '../models/song.dart';
import '../theme/app_theme.dart';
import 'album_art.dart';
import 'app_dialog.dart';
import 'app_icon_button.dart';
import 'app_scrollbar.dart';

/// 歌单行高与行距：列表高度按“整行”裁切，避免最后一行被切成半截。
const double _kPlaylistRowHeight = 40;
const double _kPlaylistRowGap = 6;
const double _kPlaylistRowExtent = _kPlaylistRowHeight + _kPlaylistRowGap;

class AddToPlaylistDialog extends StatefulWidget {
  const AddToPlaylistDialog({
    super.key,
    required this.song,
    required this.playlists,
    this.containingPlaylistIds = const {},
    this.containingPlaylistIdsFuture,
    this.onContainingStateLoaded,
    this.onAddToPlaylist,
    this.onRemoveFromPlaylist,
    this.onRemoveAndSkipCurrent,
    this.currentPlayingPlaylist,
    this.isCurrentPlayingSong = false,
    this.onSelected,
  });

  final Song song;
  final List<MusicPlaylist> playlists;
  final Set<String> containingPlaylistIds;
  final Future<Set<String>>? containingPlaylistIdsFuture;
  final VoidCallback? onContainingStateLoaded;
  final Future<void> Function(MusicPlaylist playlist)? onAddToPlaylist;
  final Future<void> Function(MusicPlaylist playlist)? onRemoveFromPlaylist;
  final Future<void> Function(MusicPlaylist playlist)? onRemoveAndSkipCurrent;
  final MusicPlaylist? currentPlayingPlaylist;
  final bool isCurrentPlayingSong;
  final ValueChanged<MusicPlaylist>? onSelected;

  @override
  State<AddToPlaylistDialog> createState() => _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends State<AddToPlaylistDialog> {
  late Set<String> _containingPlaylistIds;
  final Set<String> _operatingPlaylistKeys = <String>{};
  final Set<String> _manuallyRemovedKeys = <String>{};
  final Set<String> _manuallyAddedKeys = <String>{};
  bool _quickRemovingCurrent = false;
  String? _hoveredPlaylistKey;

  @override
  void initState() {
    super.initState();
    _containingPlaylistIds = {...widget.containingPlaylistIds};
    final future = widget.containingPlaylistIdsFuture;
    if (future != null) {
      unawaited(_loadContainingPlaylistIds(future));
    }
  }

  Future<void> _loadContainingPlaylistIds(Future<Set<String>> future) async {
    try {
      final containingIds = await future;
      if (!mounted) return;
      setState(() {
        final updated = {...containingIds, ..._manuallyAddedKeys};
        updated.removeAll(_manuallyRemovedKeys);
        _containingPlaylistIds = updated;
      });
      widget.onContainingStateLoaded?.call();
    } catch (_) {
      if (mounted) widget.onContainingStateLoaded?.call();
    }
  }

  String _getPlaylistKey(MusicPlaylist playlist) {
    return playlist.listId.isNotEmpty ? playlist.listId : playlist.id;
  }

  List<MusicPlaylist> _orderedPlaylists(String? currentPlaylistKey) {
    if (currentPlaylistKey == null || !widget.isCurrentPlayingSong) {
      return widget.playlists;
    }
    final index = widget.playlists.indexWhere(
      (p) => _getPlaylistKey(p) == currentPlaylistKey,
    );
    if (index <= 0) return widget.playlists;
    return [
      widget.playlists[index],
      ...widget.playlists.sublist(0, index),
      ...widget.playlists.sublist(index + 1),
    ];
  }

  Future<void> _handleToggle(MusicPlaylist playlist) async {
    final key = _getPlaylistKey(playlist);
    if (_operatingPlaylistKeys.contains(key) || _quickRemovingCurrent) return;

    if (widget.onAddToPlaylist == null && widget.onRemoveFromPlaylist == null) {
      Navigator.of(context).pop(playlist);
      widget.onSelected?.call(playlist);
      return;
    }

    final isAlreadyAdded = _containingPlaylistIds.contains(key);
    if (isAlreadyAdded) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AppConfirmDialog(
          icon: Icons.delete_outline_rounded,
          isDanger: true,
          title: '移出歌单',
          content: '确定要将《${widget.song.title}》从歌单「${playlist.name}」中移出吗？',
          cancelLabel: '取消',
          confirmLabel: '确认移出',
          onCancel: () => Navigator.of(dialogContext).pop(false),
          onConfirm: () => Navigator.of(dialogContext).pop(true),
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _operatingPlaylistKeys.add(key));

    try {
      if (isAlreadyAdded) {
        await widget.onRemoveFromPlaylist?.call(playlist);
        if (!mounted) return;
        _manuallyRemovedKeys.add(key);
        _manuallyAddedKeys.remove(key);
        setState(() => _containingPlaylistIds.remove(key));
      } else {
        await widget.onAddToPlaylist?.call(playlist);
        if (!mounted) return;
        _manuallyAddedKeys.add(key);
        _manuallyRemovedKeys.remove(key);
        setState(() => _containingPlaylistIds.add(key));
      }
    } finally {
      if (mounted) {
        setState(() => _operatingPlaylistKeys.remove(key));
      }
    }
  }

  Future<void> _handleRemoveAndSkipCurrent() async {
    final currentPlaylist = widget.currentPlayingPlaylist;
    if (currentPlaylist == null || _quickRemovingCurrent) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppConfirmDialog(
        icon: Icons.delete_outline_rounded,
        isDanger: true,
        title: '从当前歌单移除并切歌',
        content:
            '确定要将《${widget.song.title}》从正在播放的歌单「${currentPlaylist.name}」中移除，并自动切入下一首吗？',
        cancelLabel: '取消',
        confirmLabel: '确认移除',
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onConfirm: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _quickRemovingCurrent = true);
    try {
      await widget.onRemoveAndSkipCurrent?.call(currentPlaylist);
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      if (mounted) {
        setState(() => _quickRemovingCurrent = false);
      }
    }
  }

  /// 列表可视高度：取整行数（3~6 行），保证底部不出现被切一半的歌单。
  double _listViewportHeight(int itemCount) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    // 顶部标题、歌曲卡片、内边距与弹窗外边距的合计占用。
    final available = screenHeight - 240;
    final fitRows = (available / _kPlaylistRowExtent).floor().clamp(3, 6);
    final rows = itemCount < fitRows ? itemCount : fitRows;
    return rows * _kPlaylistRowExtent;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final currentPlaylist = widget.currentPlayingPlaylist;
    final currentPlaylistKey = currentPlaylist != null
        ? _getPlaylistKey(currentPlaylist)
        : null;
    final orderedPlaylists = _orderedPlaylists(currentPlaylistKey);

    return AppDialog(
      icon: Icons.playlist_add_check_rounded,
      title: '收藏与歌单管理',
      subtitle: '点击歌单即可添加或移出歌曲',
      showCloseButton: true,
      maxWidth: 440,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 当前歌曲预览
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1C222B) : const Color(0xFFF3F6FA),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.06),
              ),
            ),
            child: Row(
              children: [
                AlbumArt(size: 40, imageUrl: widget.song.coverUrl),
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
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (orderedPlaylists.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  '还没有可管理的自建歌单',
                  style: TextStyle(color: AppColors.faint, fontSize: 13),
                ),
              ),
            )
          else
            SizedBox(
              height: _listViewportHeight(orderedPlaylists.length),
              child: AppScrollbar(
                child: ListView.builder(
                  padding: const EdgeInsets.only(right: 6),
                  itemExtent: _kPlaylistRowExtent,
                  itemCount: orderedPlaylists.length,
                  itemBuilder: (context, index) {
                    final playlist = orderedPlaylists[index];
                    final key = _getPlaylistKey(playlist);
                    final isAlreadyAdded = _containingPlaylistIds.contains(key);
                    final isOperating = _operatingPlaylistKeys.contains(key);
                    final isPlayingFromThis =
                        widget.isCurrentPlayingSong &&
                        currentPlaylistKey == key &&
                        isAlreadyAdded &&
                        widget.onRemoveAndSkipCurrent != null;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: _kPlaylistRowGap),
                      child: _PlaylistOptionRow(
                        playlistKey: key,
                        playlist: playlist,
                        isAlreadyAdded: isAlreadyAdded,
                        isOperating: isOperating,
                        isHovered: _hoveredPlaylistKey == key,
                        isPlayingFromThis: isPlayingFromThis,
                        quickRemovingCurrent: _quickRemovingCurrent,
                        onHoverChanged: (hovered) {
                          setState(() {
                            _hoveredPlaylistKey = hovered
                                ? key
                                : (_hoveredPlaylistKey == key
                                      ? null
                                      : _hoveredPlaylistKey);
                          });
                        },
                        onToggle: () => _handleToggle(playlist),
                        onRemoveAndSkip: _handleRemoveAndSkipCurrent,
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlaylistOptionRow extends StatelessWidget {
  const _PlaylistOptionRow({
    required this.playlistKey,
    required this.playlist,
    required this.isAlreadyAdded,
    required this.isOperating,
    required this.isHovered,
    required this.isPlayingFromThis,
    required this.quickRemovingCurrent,
    required this.onHoverChanged,
    required this.onToggle,
    required this.onRemoveAndSkip,
  });

  final String playlistKey;
  final MusicPlaylist playlist;
  final bool isAlreadyAdded;
  final bool isOperating;
  final bool isHovered;
  final bool isPlayingFromThis;
  final bool quickRemovingCurrent;
  final ValueChanged<bool> onHoverChanged;
  final VoidCallback onToggle;
  final VoidCallback onRemoveAndSkip;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark;
    final busy = isOperating || quickRemovingCurrent;
    final itemBgColor = isAlreadyAdded
        ? AppColors.primary.withValues(alpha: isDark ? 0.12 : 0.07)
        : (isHovered
              ? AppColors.primary.withValues(alpha: isDark ? 0.09 : 0.05)
              : (isDark ? const Color(0xFF1C222B) : const Color(0xFFF5F7FB)));

    final borderColor = isAlreadyAdded
        ? AppColors.primary.withValues(alpha: isDark ? 0.28 : 0.18)
        : (isHovered
              ? AppColors.primary.withValues(alpha: isDark ? 0.22 : 0.14)
              : Colors.transparent);

    return MouseRegion(
      cursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => onHoverChanged(true),
      onExit: (_) => onHoverChanged(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onToggle,
        child: Container(
          height: _kPlaylistRowHeight,
          padding: const EdgeInsets.fromLTRB(12, 0, 6, 0),
          decoration: BoxDecoration(
            color: itemBgColor,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.text,
                          fontWeight: isAlreadyAdded
                              ? FontWeight.w700
                              : FontWeight.w500,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    if (isPlayingFromThis) ...[
                      const SizedBox(width: 6),
                      _PlayingTag(isDark: isDark),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${playlist.songCount} 首',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(width: 4),
              _buildTrailing(isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTrailing(bool isDark) {
    if (isOperating || (quickRemovingCurrent && isPlayingFromThis)) {
      return SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: isAlreadyAdded ? AppColors.danger : AppColors.primary,
            ),
          ),
        ),
      );
    }

    if (isPlayingFromThis) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            key: ValueKey('remove-only-$playlistKey'),
            tooltip: '从歌单移出（不切歌）',
            icon: Icons.remove_circle_outline_rounded,
            size: 28,
            iconSize: 18,
            iconColor: AppColors.muted,
            hoverIconColor: AppColors.danger,
            hoverBackgroundColor: AppColors.danger.withValues(
              alpha: isDark ? 0.16 : 0.10,
            ),
            shadowColor: AppColors.danger,
            onPressed: onToggle,
          ),
          const SizedBox(width: 2),
          _RemoveAndSkipButton(
            key: ValueKey('remove-and-skip-$playlistKey'),
            isDark: isDark,
            onTap: onRemoveAndSkip,
          ),
        ],
      );
    }

    if (isAlreadyAdded) {
      return AppIconButton(
        tooltip: '移出歌单',
        icon: isHovered
            ? Icons.remove_circle_outline_rounded
            : Icons.check_rounded,
        size: 28,
        iconSize: 18,
        iconColor: AppColors.primary,
        hoverIconColor: AppColors.danger,
        hoverBackgroundColor: AppColors.danger.withValues(
          alpha: isDark ? 0.16 : 0.10,
        ),
        shadowColor: AppColors.danger,
        onPressed: onToggle,
      );
    }

    return AppIconButton(
      tooltip: '添加到歌单',
      icon: Icons.add_rounded,
      size: 28,
      iconSize: 18,
      iconColor: AppColors.muted,
      hoverIconColor: AppColors.primary,
      onPressed: onToggle,
    );
  }
}

class _PlayingTag extends StatelessWidget {
  const _PlayingTag({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.graphic_eq_rounded, size: 11, color: AppColors.primary),
          const SizedBox(width: 3),
          Text(
            '播放中',
            style: TextStyle(
              color: AppColors.primary,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoveAndSkipButton extends StatefulWidget {
  const _RemoveAndSkipButton({
    super.key,
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_RemoveAndSkipButton> createState() => _RemoveAndSkipButtonState();
}

class _RemoveAndSkipButtonState extends State<_RemoveAndSkipButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Tooltip(
      message: '从歌单移出，并自动播放下一首',
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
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
                ? 0.96
                : _hovered
                ? 1.03
                : 1.0,
            duration: AppMotion.fast,
            curve: AppMotion.curve,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.curve,
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(
                  alpha: _hovered
                      ? (isDark ? 0.26 : 0.16)
                      : (isDark ? 0.16 : 0.09),
                ),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.skip_next_rounded,
                    size: 15,
                    color: AppColors.danger,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '移出并切歌',
                    style: TextStyle(
                      color: AppColors.danger,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
