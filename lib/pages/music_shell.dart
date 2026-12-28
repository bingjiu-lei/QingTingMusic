import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../controllers/auth_controller.dart';
import '../controllers/music_library_controller.dart';
import '../controllers/music_search_controller.dart';
import '../controllers/player_controller.dart';
import '../controllers/playback_quality_controller.dart';
import '../controllers/recommendation_controller.dart';
import '../controllers/theme_controller.dart';
import '../controllers/update_controller.dart';
import '../data/demo_music_repository.dart';
import '../data/kugou_music_repository.dart';
import '../data/music_repository.dart';
import '../models/song.dart';
import '../models/lyric.dart';
import '../models/music_playlist.dart';
import '../models/search_catalog_item.dart';
import '../models/rank_chart_item.dart';
import '../models/app_update.dart';
import '../services/audio_player_service.dart';
import '../services/app_preferences_service.dart';
import '../services/app_shortcut_service.dart';
import '../services/cache_management_service.dart';
import '../services/cover_palette_service.dart';
import '../services/crash_log_service.dart';
import '../services/developer_mode_service.dart';
import '../services/kugou_api_client.dart';
import '../services/search_history_service.dart';
import '../services/recent_songs_service.dart';
import '../services/playback_state_service.dart';
import '../services/session_expired_service.dart';
import '../services/windows_media_bridge.dart';
import '../theme/app_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_window_caption.dart';
import '../widgets/app_notice.dart';
import '../widgets/add_to_playlist_dialog.dart';
import '../widgets/async_operation_overlay.dart';
import '../widgets/glass.dart';
import '../widgets/login_dialog.dart';
import '../widgets/now_playing_page.dart';
import '../widgets/play_queue_panel.dart';
import '../widgets/player_bar.dart';
import '../widgets/sidebar.dart';
import '../widgets/update_dialog.dart';
import '../widgets/song_row.dart';
import 'library_page.dart';
import 'collection_detail_page.dart';
import 'search_page.dart';
import 'recommendation_page.dart';
import 'settings_page.dart';

class MusicShell extends StatefulWidget {
  const MusicShell({
    super.key,
    required this.enableAudio,
    required this.enableWindowControls,
    required this.useDemoData,
    required this.themeController,
  });

  final bool enableAudio;
  final bool enableWindowControls;
  final bool useDemoData;
  final ThemeController themeController;

  @override
  State<MusicShell> createState() => _MusicShellState();
}

class _MusicShellState extends State<MusicShell>
    with WindowListener, TrayListener {
  final demoRepository = DemoMusicRepository();
  late final MusicRepository repository;
  KugouApiClient? apiClient;
  AuthController? authController;
  late final PlayerController playerController;
  late final PlaybackQualityController playbackQualityController;
  late final MusicSearchController searchController;
  late final MusicLibraryController libraryController;
  late final RecommendationController recommendationController;
  late final UpdateController updateController;
  final cacheManagementService = CacheManagementService();

  bool _sidebarExpanded = true;
  final _developerModeService = DeveloperModeService();
  final _preferences = AppPreferencesService();
  final _windowsMediaBridge = WindowsMediaBridge();
  final _shortcuts = AppShortcutService();

  int selectedIndex = 0;
  int librarySelectedTab = 0;
  String? detailTitle;
  String? detailSubtitle;
  String? detailHeaderArtistName;
  String? detailImageUrl;
  List<Song> detailSongs = [];
  List<Song> detailArtistMvs = [];
  List<SearchCatalogItem> detailRelatedItems = [];
  List<SearchCatalogItem> detailSimilarArtists = [];
  bool detailLoading = false;
  CollectionDetailKind detailKind = CollectionDetailKind.playlist;
  MusicPlaylist? detailPlaylist;
  MusicPlaylist? _currentPlayingPlaylist;
  SearchCatalogItem? detailCatalogItem;
  RankChartItem? detailRank;
  String? detailIdentity;
  String? detailStorageKeyPrefix;
  int _detailStorageEpoch = 0;
  int detailSelectedTab = 0;
  final List<_DetailSnapshot> detailHistory = [];
  bool showQueuePanel = false;
  bool showNowPlayingPage = false;
  bool _showLyricTranslation = true;
  bool _showLyricTransliteration = false;
  bool _desktopLyricsVisible = false;
  bool _desktopLyricsLocked = false;
  double _desktopLyricsFontSize = 28;
  Timer? _desktopLyricsTimer;
  bool _desktopLyricsSyncing = false;
  String? _lastCoverAccentSongId;
  String? _lastTaskbarCoverKey;
  int _taskbarCoverEpoch = 0;
  String? _lastTrayTooltip;
  int? _lastTaskbarAccentArgb;
  bool _isFmSession = false;
  String? _lastFmSyncSongId;
  PlaybackMode? _playbackModeBeforeFm;
  String? _activeUserId;
  bool _resettingAccountState = false;
  bool _showingUpdateDialog = false;
  bool _showingAuthExpiredDialog = false;
  bool _quittingFromTray = false;
  bool _closingWindow = false;
  bool _closeToTray = true;
  bool _isWindowMaximized = false;
  bool _bilibiliSourceEnabled = false;
  bool _preferCloudSource = false;
  bool _windowReadyToTrackState = false;
  static const int _artistSongsPageSize = 100;
  static const int _rankSongsPageSize = 50;
  bool detailSongsLoadingMore = false;
  bool detailSongsHasMore = false;
  int detailSongsPage = 1;
  DateTime? _detailSongsRetryAfter;
  bool detailRelatedLoadingMore = false;
  bool detailRelatedHasMore = false;
  int detailRelatedPage = 1;
  bool detailArtistMvsLoadingMore = false;
  bool detailArtistMvsHasMore = false;
  int detailArtistMvsPage = 1;
  Offset _pageTransitionOffset = const Offset(0, 0.009);
  Offset _contentEntranceOffset = Offset.zero;
  final Map<String, _CachedCatalogDetail> _catalogDetailCache = {};
  final Map<int, List<Song>> _rankDetailCache = {};
  int _prewarmEpoch = 0;
  final Map<String, List<LyricLine>> _lyricsCache = {};
  final Map<String, Future<List<LyricLine>>> _lyricsRequests = {};
  String? _lastPreloadedLyricKey;
  String? _lastShellSongId;
  bool _lastShellPlaying = false;
  StreamSubscription<void>? _sessionExpiredSubscription;
  final Set<String> _favoriteUpdates = <String>{};
  bool _playlistOperationBusy = false;
  bool _playlistOperationIndicatorVisible = false;
  String _playlistOperationMessage = '正在准备歌单…';
  AppNoticeData? _notice;
  Timer? _noticeTimer;
  int _noticeId = 0;

  @override
  void initState() {
    super.initState();
    widget.themeController.addListener(_handleThemeChanged);
    playbackQualityController = PlaybackQualityController(
      onQualityChanged: () {
        if (widget.useDemoData || playerController.currentSong == null) {
          return;
        }
        unawaited(playerController.refreshCurrentSong());
      },
    )..addListener(_refresh);
    if (widget.useDemoData) {
      repository = demoRepository;
    } else {
      apiClient = KugouApiClient(
        playbackQualityController: playbackQualityController,
      );
      authController = AuthController(apiClient!)
        ..addListener(_handleAuthChanged);
      repository = KugouMusicRepository(apiClient!);
    }
    playerController = PlayerController(
      audioService: AudioPlayerService(enabled: widget.enableAudio),
      resolveSong: repository.resolvePlayback,
      recentSongsService: RecentSongsService(),
      playbackStateService: PlaybackStateService(),
      repository: repository,
    )..addListener(_handlePlayerChanged);
    playerController.progress.addListener(_handlePlayerProgress);
    if (Platform.isWindows && widget.enableWindowControls) {
      unawaited(
        _windowsMediaBridge
            .initialize(
              onPrevious: playerController.playPrevious,
              onTogglePlay: playerController.togglePlay,
              onNext: playerController.playNext,
              onDesktopLyricsClosed: () async {
                if (mounted) setState(() => _desktopLyricsVisible = false);
              },
              onDesktopLyricsLockChanged: (locked) async {
                if (!mounted) return;
                setState(() => _desktopLyricsLocked = locked);
                await _preferences.write('desktopLyricsLocked', locked);
              },
              onDesktopLyricsFontSizeChanged: (fontSize) async {
                if (!mounted) return;
                final value = fontSize.clamp(20.0, 44.0);
                setState(() => _desktopLyricsFontSize = value);
                await _preferences.write('desktopLyricsFontSize', value);
              },
            )
            .then((_) {
              if (mounted) _syncTaskbarAccent(force: true);
            }),
      );
    }
    if (Platform.isWindows && widget.enableWindowControls) {
      unawaited(_loadDesktopLyricsPreferences());
    }
    // SearchPage 直接监听 searchController。让搜索输入和联想结果只刷新
    // 搜索页，避免拼音输入期间由外层 Shell 的整页重建干扰 Windows IME。
    searchController = MusicSearchController(
      repository: repository,
      historyService: SearchHistoryService(),
    );
    libraryController = MusicLibraryController(repository)
      ..addListener(_refresh);
    playerController.onDurationDetected = (song, duration) {
      libraryController.updateSongDuration(song, duration);
    };
    recommendationController = RecommendationController(
      repository,
      preferences: _preferences,
    )..addListener(_refresh);
    updateController = UpdateController()..addListener(_refresh);
    _loadWindowPreferences();
    _loadDeveloperMode();
    searchController.initialize();
    playerController.initialize();
    _sessionExpiredSubscription = SessionExpiredService.stream.listen((_) {
      if (mounted) unawaited(_showAuthExpiredDialog());
    });
    FocusManager.instance.addEarlyKeyEventHandler(_handleGlobalKeyEvent);
    CrashLogService.setRecoverCallback(() {
      if (mounted) {
        setState(() {});
      }
    });
    if (Platform.isWindows && widget.enableWindowControls) {
      windowManager.addListener(this);
      trayManager.addListener(this);
      unawaited(_setupWindowBehavior());
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (_isWindowMaximized && !await windowManager.isMaximized()) {
          await windowManager.maximize();
        }
        await windowManager.show();
        await windowManager.focus();
      });
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) _windowReadyToTrackState = true;
      });
    }
    _initializeData();
  }

  Future<void> _initializeData() async {
    await playbackQualityController.initialize();
    await updateController.initialize(useFallbackVersion: widget.useDemoData);
    unawaited(cacheManagementService.clearDownloadedInstallers());
    await libraryController.initialize();
    final auth = authController;
    if (auth != null) {
      await auth.initialize();
      _activeUserId = auth.isLoggedIn ? auth.session.userId : null;
      if (!auth.isLoggedIn) {
        await _resetAccountScopedData();
        if (mounted && !widget.useDemoData) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !(authController?.isLoggedIn ?? false)) {
              unawaited(_showLogin());
            }
          });
        }
        return;
      }
    }
    // Keep the disk snapshot for fast first paint, but always refresh the
    // library once when a new app process starts.
    await libraryController.ensureLoaded(LibrarySection.songs, refresh: true);
    unawaited(recommendationController.loadDaily());
    if (widget.enableWindowControls) {
      unawaited(_startIdlePrewarm());
    }
    if (!widget.useDemoData && updateController.autoCheck) {
      unawaited(_checkForUpdates(silent: true));
    }
  }

  Future<void> _startIdlePrewarm() async {
    final epoch = ++_prewarmEpoch;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || epoch != _prewarmEpoch) return;
    unawaited(recommendationController.initActiveRank());
    for (final section in const [
      LibrarySection.playlists,
      LibrarySection.albums,
      LibrarySection.artists,
      LibrarySection.cloud,
    ]) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted || epoch != _prewarmEpoch) return;
      unawaited(libraryController.ensureLoaded(section));
    }
  }

  Future<void> _loadWindowPreferences() async {
    final values = await Future.wait<Object?>([
      _preferences.read('closeToTray'),
      _preferences.read('sidebarExpanded'),
      _preferences.readWindowState(),
      _preferences.readBilibiliSourceEnabled(),
      _preferences.readPreferCloudSource(),
    ]);
    if (!mounted) return;
    final closeToTray = values[0] is bool ? values[0] as bool : false;
    final sidebarExpanded = values[1] is bool ? values[1] as bool : true;
    final windowState = values[2] is WindowStateSnapshot
        ? values[2] as WindowStateSnapshot
        : const WindowStateSnapshot(
            width: WindowStateSnapshot.defaultWidth,
            height: WindowStateSnapshot.defaultHeight,
            isMaximized: false,
          );
    final preferCloudSource = values[4] is bool ? values[4] as bool : false;
    apiClient?.preferCloudSource = preferCloudSource;
    setState(() {
      _closeToTray = closeToTray;
      _sidebarExpanded = sidebarExpanded;
      _isWindowMaximized = windowState.isMaximized;
      _bilibiliSourceEnabled = values[3] is bool ? values[3] as bool : false;
      _preferCloudSource = preferCloudSource;
    });
    await _applyCloseBehavior(closeToTray);
  }

  Future<void> _setSidebarExpanded(bool value) async {
    setState(() => _sidebarExpanded = value);
    await _preferences.write('sidebarExpanded', value);
  }

  Future<void> _setBilibiliSourceEnabled(bool value) async {
    setState(() => _bilibiliSourceEnabled = value);
    await _preferences.writeBilibiliSourceEnabled(value);
  }

  Future<void> _setPreferCloudSource(bool value) async {
    setState(() => _preferCloudSource = value);
    apiClient?.preferCloudSource = value;
    await _preferences.writePreferCloudSource(value);
  }

  KeyEventResult _handleGlobalKeyEvent(KeyEvent event) {
    if (!mounted) return KeyEventResult.ignored;
    final isModalActive = Navigator.canPop(context);
    final handled = _shortcuts.handleKeyEvent(
      event: event,
      isModalActive: isModalActive,
      onAction: _executeShortcutAction,
    );
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _executeShortcutAction(AppShortcutAction action) {
    switch (action) {
      case AppShortcutAction.togglePlay:
        if (playerController.currentSong != null) {
          unawaited(playerController.togglePlay());
        }
        break;
      case AppShortcutAction.playPrevious:
        if (playerController.currentSong != null && !_isFmSession) {
          unawaited(playerController.playPrevious());
        }
        break;
      case AppShortcutAction.playNext:
        if (playerController.currentSong != null) {
          unawaited(playerController.playNext());
        }
        break;
      case AppShortcutAction.volumeUp:
        final newVol = (playerController.volume + 0.05).clamp(0.0, 1.0);
        unawaited(playerController.setVolume(newVol));
        break;
      case AppShortcutAction.volumeDown:
        final newVol = (playerController.volume - 0.05).clamp(0.0, 1.0);
        unawaited(playerController.setVolume(newVol));
        break;
    }
  }

  Future<void> _loadDesktopLyricsPreferences() async {
    final values = await Future.wait<Object?>([
      _preferences.read('desktopLyricsLocked'),
      _preferences.read('desktopLyricsFontSize'),
    ]);
    final locked = values[0] is bool ? values[0] as bool : false;
    final rawFontSize = values[1];
    final fontSize = rawFontSize is num
        ? rawFontSize.toDouble().clamp(20.0, 44.0)
        : 28.0;
    if (!mounted) return;
    setState(() {
      _desktopLyricsLocked = locked;
      _desktopLyricsFontSize = fontSize;
    });
    try {
      await _windowsMediaBridge.setDesktopLyricsLocked(locked);
      await _windowsMediaBridge.setDesktopLyricsFontSize(fontSize);
    } catch (_) {
      // The native window may not have been created yet; the next explicit
      // desktop-lyrics toggle will push the persisted values again.
    }
  }

  void _handleThemeChanged() {
    if (!widget.themeController.isThemeTransitioning) {
      if (widget.themeController.coverAccentEnabled) {
        unawaited(_syncCoverAccent(force: true));
      } else {
        _lastCoverAccentSongId = null;
      }
      _syncTaskbarAccent();
      _scheduleDesktopLyricsSync(immediate: true);
    }
    _refresh();
  }

  void _syncTaskbarAccent({bool force = false}) {
    if (!Platform.isWindows || !widget.enableWindowControls) return;
    final argb = AppColors.seedColor.toARGB32();
    if (!force && argb == _lastTaskbarAccentArgb) return;
    _lastTaskbarAccentArgb = argb;
    unawaited(_windowsMediaBridge.setAccentColor(argb).catchError((_) {}));
  }

  Future<void> _syncCoverAccent({bool force = false}) async {
    final theme = widget.themeController;
    if (!theme.coverAccentEnabled) return;
    final song = playerController.currentSong;
    final cover = song?.coverUrl?.trim() ?? '';
    final identity = song == null ? null : '${song.id}|$cover';
    if (!force && identity == _lastCoverAccentSongId) return;
    _lastCoverAccentSongId = identity;
    if (cover.isEmpty) {
      theme.applyCoverAccent(null);
      return;
    }
    final color = await CoverPaletteService.colorFor(cover);
    if (playerController.currentSong?.id != song?.id ||
        !theme.coverAccentEnabled) {
      return;
    }
    theme.applyCoverAccent(color);
  }

  Future<void> _syncTaskbarMedia(Song? song) async {
    if (!Platform.isWindows || !widget.enableWindowControls) return;
    final title = song?.title.trim() ?? '';
    final artist = song?.artist.trim() ?? '';
    final tooltip = title.isEmpty
        ? '晴听音乐'
        : artist.isEmpty
        ? title
        : '$title - $artist';
    final clampedTooltip = tooltip.length > 60
        ? '${tooltip.substring(0, 57)}...'
        : tooltip;
    if (clampedTooltip != _lastTrayTooltip) {
      _lastTrayTooltip = clampedTooltip;
      unawaited(trayManager.setToolTip(clampedTooltip).catchError((_) {}));
    }

    final cover = song?.coverUrl?.trim() ?? '';
    final coverKey = song == null ? null : '${song.id}|$cover';
    if (coverKey == _lastTaskbarCoverKey) return;
    _lastTaskbarCoverKey = coverKey;
    final epoch = ++_taskbarCoverEpoch;
    if (cover.isEmpty) {
      await _windowsMediaBridge.updateCover();
      return;
    }
    unawaited(_windowsMediaBridge.updateCover());
    final decoded = await CoverPaletteService.decodeRgbaThumbnail(cover);
    if (!mounted || epoch != _taskbarCoverEpoch) return;
    if (decoded == null) return;
    await _windowsMediaBridge.updateCover(
      rgbaBytes: decoded.rgba,
      width: decoded.width,
      height: decoded.height,
    );
  }

  Future<void> _setCloseToTray(bool value) async {
    await _preferences.write('closeToTray', value);
    await _applyCloseBehavior(value);
    if (!mounted) return;
    setState(() => _closeToTray = value);
  }

  Future<void> _loadDeveloperMode() async {
    final enabled = await _developerModeService.loadEnabled();
    if (!mounted) return;
    _setDeveloperMode(enabled);
  }

  void _setDeveloperMode(bool value) {
    playerController.setTechnicalPlaybackNoticesEnabled(value);
  }

  Future<void> _checkForUpdates({bool silent = false}) async {
    final result = await updateController.check(silent: silent);
    if (!mounted) return;
    if (silent && result.status != UpdateCheckStatus.available) return;
    await _showUpdateDialog();
  }

  Future<void> _showUpdateDialog() async {
    if (_showingUpdateDialog || !mounted) return;
    _showingUpdateDialog = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => UpdateDialog(controller: updateController),
      );
    } finally {
      _showingUpdateDialog = false;
    }
  }

  Future<void> _setupWindowBehavior() async {
    if (!Platform.isWindows) return;
    try {
      await _applyCloseBehavior(_closeToTray);
      await trayManager.setIcon(_trayIconPath(), iconSize: 16);
      await trayManager.setToolTip('晴听音乐');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show', label: '显示窗口'),
            MenuItem.separator(),
            MenuItem(key: 'toggle-play', label: '播放/暂停'),
            MenuItem(key: 'previous', label: '上一首'),
            MenuItem(key: 'next', label: '下一首'),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: '退出晴听音乐'),
          ],
        ),
      );
      if (_isWindowMaximized && !await windowManager.isMaximized()) {
        await windowManager.maximize();
      }
    } catch (_) {
      // Tray support is best-effort; the app should keep running without it.
    }
  }

  Future<void> _applyCloseBehavior(bool closeToTray) async {
    if (!Platform.isWindows || !widget.enableWindowControls) return;
    await windowManager.setPreventClose(closeToTray);
  }

  String _trayIconPath() {
    final executableDir = File(Platform.resolvedExecutable).parent;
    final bundled = File(
      '${executableDir.path}\\data\\flutter_assets\\windows\\runner\\resources\\app_icon.ico',
    );
    if (bundled.existsSync()) return bundled.path;
    return File('windows/runner/resources/app_icon.ico').absolute.path;
  }

  Future<void> _showWindow() async {
    if (await windowManager.isMinimized()) {
      await windowManager.restore();
    }
    if (!await windowManager.isVisible()) {
      await windowManager.show();
      if (_isWindowMaximized && !await windowManager.isMaximized()) {
        await windowManager.maximize();
      }
    }
    await windowManager.focus();
  }

  Timer? _windowStateDebounceTimer;

  @override
  void onWindowResize() {
    if (!_windowReadyToTrackState || _closingWindow) return;
    _debounceSaveWindowState();
  }

  @override
  void onWindowResized() {
    if (!_windowReadyToTrackState || _closingWindow) return;
    _debounceSaveWindowState();
  }

  @override
  void onWindowMaximize() {
    _isWindowMaximized = true;
    if (!_windowReadyToTrackState || _closingWindow) return;
    _windowStateDebounceTimer?.cancel();
    unawaited(_preferences.writeWindowState(isMaximized: true));
    if (mounted) setState(() {});
  }

  @override
  void onWindowUnmaximize() {
    _isWindowMaximized = false;
    if (!_windowReadyToTrackState || _closingWindow) return;
    _debounceSaveWindowState(immediate: true);
    if (mounted) setState(() {});
  }

  void _debounceSaveWindowState({bool immediate = false}) {
    _windowStateDebounceTimer?.cancel();
    if (immediate) {
      unawaited(_saveWindowStateNow());
    } else {
      _windowStateDebounceTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted) {
          unawaited(_saveWindowStateNow());
        }
      });
    }
  }

  Future<void> _saveWindowStateNow() async {
    if (!Platform.isWindows || !widget.enableWindowControls) return;
    if (!_windowReadyToTrackState || _closingWindow) return;
    try {
      final isVisible = await windowManager.isVisible();
      if (!isVisible) return;

      final isMinimized = await windowManager.isMinimized();
      if (isMinimized) return;

      final isFullScreen = await windowManager.isFullScreen();
      if (isFullScreen) return;

      final isMaximized = await windowManager.isMaximized();
      if (isMaximized) {
        if (!_isWindowMaximized) {
          _isWindowMaximized = true;
          if (mounted) setState(() {});
        }
        await _preferences.writeWindowState(isMaximized: true);
        return;
      }

      if (_isWindowMaximized) {
        _isWindowMaximized = false;
        if (mounted) setState(() {});
      }

      final size = await windowManager.getSize();
      if (size.width >= WindowStateSnapshot.minWidth &&
          size.height >= WindowStateSnapshot.minHeight) {
        await _preferences.writeWindowState(
          width: size.width,
          height: size.height,
          isMaximized: false,
        );
      }
    } catch (_) {}
  }

  @override
  void onWindowClose() {
    unawaited(_handleWindowClose());
  }

  Future<void> _handleWindowClose() async {
    if (!Platform.isWindows || !widget.enableWindowControls) return;
    _closingWindow = true;
    _windowStateDebounceTimer?.cancel();
    if (!_closeToTray || _quittingFromTray) {
      unawaited(playerController.flushPlaybackState());
      return;
    }
    await windowManager.hide();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _closingWindow = false;
    });
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(_showWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayIconRightMouseUp() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(_showWindow());
        break;
      case 'toggle-play':
        unawaited(playerController.togglePlay());
        break;
      case 'previous':
        unawaited(playerController.playPrevious());
        break;
      case 'next':
        unawaited(playerController.playNext());
        break;
      case 'quit':
        unawaited(_quitFromTray());
        break;
    }
  }

  Future<void> _quitFromTray() async {
    if (_closingWindow) return;
    _closingWindow = true;
    _quittingFromTray = true;
    _windowStateDebounceTimer?.cancel();
    await _destroyWindowAndTray();
  }

  Future<void> _destroyWindowAndTray() async {
    try {
      await playerController.flushPlaybackState();
      await windowManager.setPreventClose(false);
      unawaited(trayManager.destroy());
      await windowManager.close();
    } catch (_) {}
  }

  Future<void> _showAuthExpiredDialog() async {
    final auth = authController;
    if (_showingAuthExpiredDialog || auth == null) return;
    _showingAuthExpiredDialog = true;
    try {
      if (!mounted) return;
      final shouldLogin = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AppDialog(
          icon: Icons.lock_clock_rounded,
          title: '登录已过期',
          content: Text(
            '当前登录信息已失效，为了账号安全，请重新登录。',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          actions: [
            AppDialogButton.ghost(
              label: '稍后再说',
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            const SizedBox(width: 8),
            AppDialogButton.primary(
              label: '重新登录',
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        ),
      );
      if (!mounted || shouldLogin != true) return;
      await auth.logout();
      await _showLogin();
    } finally {
      _showingAuthExpiredDialog = false;
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _handlePlayerChanged() {
    final song = playerController.currentSong;
    playbackQualityController.setCurrentSong(song);
    final client = apiClient;
    if (song != null &&
        client != null &&
        playbackQualityController.shouldLoadCurrentSongAvailability) {
      unawaited(client.loadAvailableQualities(song));
    }
    final shouldRefreshShell =
        _lastShellSongId != song?.id ||
        _lastShellPlaying != playerController.isPlaying;
    _lastShellSongId = song?.id;
    _lastShellPlaying = playerController.isPlaying;
    if (shouldRefreshShell) {
      if (Platform.isWindows && widget.enableWindowControls) {
        unawaited(
          _windowsMediaBridge.updatePlayback(
            isPlaying: playerController.isPlaying,
            title: song?.title ?? '',
            artist: song?.artist ?? '',
          ),
        );
      }
      unawaited(_syncTaskbarMedia(song));
      unawaited(_syncCoverAccent());
      final cover = song?.coverUrl?.trim() ?? '';
      if (cover.isNotEmpty) {
        unawaited(CoverPaletteService.colorFor(cover));
        if (mounted) {
          unawaited(
            precacheImage(
              ResizeImage(NetworkImage(cover), width: 720),
              context,
            ),
          );
        }
      }
    } else if (song != null) {
      final cover = song.coverUrl?.trim() ?? '';
      final coverKey = '${song.id}|$cover';
      if (coverKey != _lastTaskbarCoverKey) {
        unawaited(_syncTaskbarMedia(song));
      }
    }
    final key = song == null ? null : _lyricCacheKey(song);
    if (song != null && key != null && key != _lastPreloadedLyricKey) {
      _lastPreloadedLyricKey = key;
      unawaited(_loadLyricsCached(song));
    }
    _scheduleDesktopLyricsSync();
    if (_isFmSession &&
        song != null &&
        recommendationController.isFmSong(song)) {
      unawaited(_maintainFmQueue(song));
    }
    if (_isFmSession &&
        playerController.playbackMode != PlaybackMode.sequence) {
      playerController.setPlaybackMode(PlaybackMode.sequence);
    }
    if (shouldRefreshShell) _refresh();
  }

  void _handlePlayerProgress() {
    // Progress is intentionally kept off ChangeNotifier to avoid rebuilding
    // the whole shell every tick. Desktop lyrics still need a lightweight
    // cadence so the highlighted line follows the audio clock.
    _scheduleDesktopLyricsSync();
  }

  Future<void> _maintainFmQueue(Song song) async {
    if (_lastFmSyncSongId == song.id) return;
    _lastFmSyncSongId = song.id;
    final additions = await recommendationController.syncFmPlayback(song);
    if (_isFmSession && additions.isNotEmpty) {
      playerController.appendQueue(additions);
    }
  }

  void _handleAuthChanged() {
    final auth = authController;
    final nextUserId = auth != null && auth.isLoggedIn
        ? auth.session.userId
        : null;
    final shouldReset =
        (_activeUserId != null && nextUserId == null) ||
        (_activeUserId != null &&
            nextUserId != null &&
            _activeUserId != nextUserId);
    final wasLoggedOut = _activeUserId == null && nextUserId != null;
    _activeUserId = nextUserId;
    if (shouldReset) {
      unawaited(_resetAccountScopedData(reloadAfterLogin: nextUserId != null));
    } else if (wasLoggedOut && selectedIndex == 2) {
      unawaited(recommendationController.loadDaily(refresh: true));
    }
    _refresh();
  }

  Future<void> _resetAccountScopedData({bool reloadAfterLogin = false}) async {
    if (_resettingAccountState) return;
    _resettingAccountState = true;
    try {
      _prewarmEpoch++;
      _catalogDetailCache.clear();
      _rankDetailCache.clear();
      await cacheManagementService.clearCache();
      await playerController.clearAccountState();
      searchController.clearAccountState();
      libraryController.clearAccountState();
      recommendationController.clearAccountState();
      if (!mounted) return;
      setState(() {
        detailTitle = null;
        detailSubtitle = null;
        detailHeaderArtistName = null;
        detailImageUrl = null;
        detailSongs = [];
        detailSongsLoadingMore = false;
        detailSongsHasMore = false;
        detailSongsPage = 1;
        _detailSongsRetryAfter = null;
        detailRelatedItems = [];
        detailSimilarArtists = [];
        detailRelatedLoadingMore = false;
        detailRelatedHasMore = false;
        detailRelatedPage = 1;
        detailLoading = false;
        detailPlaylist = null;
        _currentPlayingPlaylist = null;
        detailCatalogItem = null;
        detailRank = null;
        detailIdentity = null;
        detailStorageKeyPrefix = null;
        detailSelectedTab = 0;
        detailHistory.clear();
        showNowPlayingPage = false;
      });
      if (reloadAfterLogin) {
        await libraryController.ensureLoaded(
          LibrarySection.songs,
          refresh: true,
        );
        unawaited(libraryController.refreshCachedInBackground());
        unawaited(recommendationController.loadDaily(refresh: true));
        if (widget.enableWindowControls) {
          unawaited(_startIdlePrewarm());
        }
      }
    } finally {
      _resettingAccountState = false;
    }
  }

  Future<void> _playSong(Song song, List<Song> sourceQueue) async {
    final previousMode = _playbackModeBeforeFm;
    _isFmSession = false;
    _lastFmSyncSongId = null;
    _playbackModeBeforeFm = null;
    if (previousMode != null) playerController.setPlaybackMode(previousMode);
    await _playFromQueue(song, sourceQueue);
  }

  Future<void> _playSongFromSearch(Song song, List<Song> sourceQueue) async {
    final previousMode = _playbackModeBeforeFm;
    _isFmSession = false;
    _lastFmSyncSongId = null;
    _playbackModeBeforeFm = null;
    if (previousMode != null) playerController.setPlaybackMode(previousMode);
    await playerController.insertAndPlaySong(song);
  }

  /// Dedicated path for the "Play All" button – never used for individual song
  /// clicks, so shuffle-mode random pick cannot interfere with user intent.
  Future<void> _playAllSongs(List<Song> songs) async {
    if (songs.isEmpty) return;
    final previousMode = _playbackModeBeforeFm;
    _isFmSession = false;
    _lastFmSyncSongId = null;
    _playbackModeBeforeFm = null;
    if (previousMode != null) playerController.setPlaybackMode(previousMode);
    await playerController.playAll(songs);
  }

  Future<void> _playFmSong(Song song, List<Song> sourceQueue) async {
    _currentPlayingPlaylist = null;
    _playbackModeBeforeFm ??= playerController.playbackMode;
    _isFmSession = true;
    _lastFmSyncSongId = null;
    playerController.setPlaybackMode(PlaybackMode.sequence);
    await _playFromQueue(song, sourceQueue);
  }

  Future<void> _handleDislikeFm() async {
    final current = playerController.currentSong;
    if (current == null) return;
    final playtimeSeconds = playerController.position.inSeconds;

    final nextSong = await recommendationController.dislikeFm(
      current,
      playtimeSeconds: playtimeSeconds,
    );
    if (nextSong == null) return;

    await playerController.removeFromQueue(current);
    await playerController.playSong(
      nextSong,
      fromQueue: recommendationController.fmSongs,
    );
  }

  Future<void> _playFromQueue(Song song, List<Song> sourceQueue) async {
    if (playerController.currentSong?.id == song.id &&
        playerController.isPlaying) {
      await playerController.togglePlay();
      return;
    }
    final queue = sourceQueue.any((item) => item.id == song.id)
        ? sourceQueue
        : [song];
    await playerController.playSong(song, fromQueue: queue);
  }

  void _openDailyRecommendations() {
    final songs = recommendationController.dailySongs;
    if (songs.isEmpty) {
      unawaited(recommendationController.loadDaily(refresh: true));
      return;
    }
    setState(() {
      _pageTransitionOffset = Offset.zero;
      _contentEntranceOffset = const Offset(0, 0.014);
      detailTitle = '每日推荐';
      detailSubtitle = '${songs.length} 首';
      detailHeaderArtistName = null;
      detailImageUrl = songs
          .map((song) => song.coverUrl?.trim() ?? '')
          .firstWhere((url) => url.isNotEmpty, orElse: () => '');
      detailSongs = songs;
      detailSongsLoadingMore = false;
      detailSongsHasMore = false;
      detailSongsPage = 1;
      _detailSongsRetryAfter = null;
      detailRelatedItems = const [];
      detailSimilarArtists = const [];
      detailRelatedLoadingMore = false;
      detailRelatedHasMore = false;
      detailLoading = false;
      detailKind = CollectionDetailKind.playlist;
      detailPlaylist = null;
      _currentPlayingPlaylist = null;
      detailCatalogItem = null;
      detailRank = null;
      detailIdentity =
          'recommendation:daily:${DateTime.now().toIso8601String().substring(0, 10)}';
      detailStorageKeyPrefix = detailIdentity;
      detailSelectedTab = 0;
      detailHistory.clear();
    });
  }

  Future<void> _openRankDetail(RankChartItem rank) async {
    final identity = 'rank:${rank.rankId}';
    if (detailIdentity == identity) return;
    final storageKeyPrefix = '$identity:${++_detailStorageEpoch}';
    final rawSeeded =
        recommendationController.activeRank?.rankId == rank.rankId &&
            recommendationController.activeRankSongs.isNotEmpty
        ? recommendationController.activeRankSongs
        : (_rankDetailCache[rank.rankId] ?? const <Song>[]);
    final seededSongs = rawSeeded
        .map(libraryController.withFavoriteState)
        .toList();
    setState(() {
      _pageTransitionOffset = Offset.zero;
      _contentEntranceOffset = const Offset(0, 0.014);
      _pushCurrentDetail();
      detailTitle = rank.cleanName;
      detailSubtitle = '精选榜单';
      detailHeaderArtistName = null;
      detailImageUrl = rank.coverUrl;
      detailSongs = seededSongs;
      detailSongsLoadingMore = false;
      detailSongsHasMore = false;
      detailSongsPage = 1;
      _detailSongsRetryAfter = null;
      detailRelatedItems = const [];
      detailSimilarArtists = const [];
      detailRelatedLoadingMore = false;
      detailRelatedHasMore = false;
      detailLoading = seededSongs.isEmpty;
      detailKind = CollectionDetailKind.playlist;
      detailPlaylist = null;
      _currentPlayingPlaylist = null;
      detailCatalogItem = null;
      detailRank = rank;
      detailIdentity = identity;
      detailStorageKeyPrefix = storageKeyPrefix;
      detailSelectedTab = 0;
    });
    try {
      final songs = await repository.getRankSongs(
        rank.rankId,
        page: 1,
        pageSize: _rankSongsPageSize,
      );
      if (!mounted || detailIdentity != identity) return;
      _rankDetailCache[rank.rankId] = songs;
      setState(() {
        detailSongs = songs.map(libraryController.withFavoriteState).toList();
        detailSongsPage = 1;
        detailSongsHasMore = songs.length >= _rankSongsPageSize;
        detailSongsLoadingMore = false;
        if ((detailImageUrl == null || detailImageUrl!.isEmpty) &&
            songs.isNotEmpty) {
          detailImageUrl = songs
              .map((s) => s.coverUrl?.trim() ?? '')
              .firstWhere((u) => u.isNotEmpty, orElse: () => '');
        }
        detailLoading = false;
      });
    } catch (_) {
      if (!mounted || detailIdentity != identity) return;
      setState(() => detailLoading = false);
    }
  }

  Future<void> _switchRankDetail(RankChartItem rank) async {
    final identity = 'rank:${rank.rankId}';
    if (detailIdentity == identity) return;
    unawaited(recommendationController.selectRank(rank));
    final storageKeyPrefix = '$identity:${++_detailStorageEpoch}';
    final rawSeeded =
        recommendationController.activeRank?.rankId == rank.rankId &&
            recommendationController.activeRankSongs.isNotEmpty
        ? recommendationController.activeRankSongs
        : (_rankDetailCache[rank.rankId] ?? const <Song>[]);
    final seededSongs = rawSeeded
        .map(libraryController.withFavoriteState)
        .toList();
    setState(() {
      _pageTransitionOffset = Offset.zero;
      _contentEntranceOffset = const Offset(0, 0.012);
      detailTitle = rank.cleanName;
      detailSubtitle = '精选榜单';
      detailHeaderArtistName = null;
      detailImageUrl = rank.coverUrl;
      detailSongs = seededSongs;
      detailSongsLoadingMore = false;
      detailSongsHasMore = false;
      detailSongsPage = 1;
      _detailSongsRetryAfter = null;
      detailRelatedItems = const [];
      detailSimilarArtists = const [];
      detailRelatedLoadingMore = false;
      detailRelatedHasMore = false;
      detailLoading = seededSongs.isEmpty;
      detailKind = CollectionDetailKind.playlist;
      detailPlaylist = null;
      _currentPlayingPlaylist = null;
      detailCatalogItem = null;
      detailRank = rank;
      detailIdentity = identity;
      detailStorageKeyPrefix = storageKeyPrefix;
      detailSelectedTab = 0;
    });
    try {
      final songs = await repository.getRankSongs(
        rank.rankId,
        page: 1,
        pageSize: _rankSongsPageSize,
      );
      if (!mounted || detailIdentity != identity) return;
      _rankDetailCache[rank.rankId] = songs;
      setState(() {
        detailSongs = songs.map(libraryController.withFavoriteState).toList();
        detailSongsPage = 1;
        detailSongsHasMore = songs.length >= _rankSongsPageSize;
        detailSongsLoadingMore = false;
        if ((detailImageUrl == null || detailImageUrl!.isEmpty) &&
            songs.isNotEmpty) {
          detailImageUrl = songs
              .map((s) => s.coverUrl?.trim() ?? '')
              .firstWhere((u) => u.isNotEmpty, orElse: () => '');
        }
        detailLoading = false;
      });
    } catch (_) {
      if (!mounted || detailIdentity != identity) return;
      setState(() => detailLoading = false);
    }
  }

  Future<void> _showLogin() async {
    final controller = authController;
    if (controller == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => LoginDialog(controller: controller),
    );
    if (controller.isLoggedIn) {
      await libraryController.ensureLoaded(LibrarySection.songs, refresh: true);
    }
  }

  Future<void> _showCreatePlaylist() async {
    final nameController = TextEditingController();
    var isPrivate = false;
    final result = await showDialog<({String name, bool isPrivate})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => _CreatePlaylistDialog(
          controller: nameController,
          isPrivate: isPrivate,
          onPrivacyChanged: (value) => setDialogState(() => isPrivate = value),
          onCancel: () => Navigator.of(dialogContext).pop(),
          onCreate: () {
            final name = nameController.text.trim();
            if (name.isNotEmpty) {
              Navigator.of(
                dialogContext,
              ).pop((name: name, isPrivate: isPrivate));
            }
          },
        ),
      ),
    );
    nameController.dispose();
    if (result == null || !mounted) return;
    try {
      await libraryController.createPlaylist(
        result.name,
        isPrivate: result.isPrivate,
      );
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _confirmDeletePlaylist(MusicPlaylist playlist) async {
    if (playlist.isDefault) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _DeletePlaylistDialog(
        playlistName: playlist.name,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onDelete: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await libraryController.deletePlaylist(playlist);
      if (detailPlaylist?.listId == playlist.listId && mounted) _popDetail();
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _handleAccountEntry() async {
    final auth = authController;
    if (auth == null || !auth.isLoggedIn) {
      await _showLogin();
      return;
    }
    if (auth.vipClaimState != VipClaimState.claimed &&
        auth.vipClaimState != VipClaimState.checking) {
      await auth.ensureDailyVip();
      return;
    }
    await _showLogin();
  }

  Future<void> _toggleFavorite(Song song) async {
    if (!_favoriteUpdates.add(song.id)) return;
    final previous = libraryController.isFavorite(song);
    final desired = !previous;
    _applyFavoriteState(song, desired);
    try {
      await libraryController.toggleFavorite(song);
      _applyFavoriteState(song, libraryController.isFavorite(song));
      if (song.isMv) {
        _showNotice(desired ? '已收藏到我的MV' : '已取消收藏MV');
      } else if (song.playbackSource == 'bilibili' ||
          song.playbackSource == 'netease' ||
          song.id.startsWith('bili_') ||
          song.id.startsWith('netease_')) {
        _showNotice(desired ? '已收藏到其他音源' : '已取消收藏');
      }
    } catch (error) {
      _applyFavoriteState(song, previous);
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    } finally {
      _favoriteUpdates.remove(song.id);
    }
  }

  void _applyFavoriteState(Song song, bool liked) {
    detailSongs = detailSongs
        .map((item) => item.id == song.id ? item.copyWith(liked: liked) : item)
        .toList();
    detailArtistMvs = detailArtistMvs
        .map(
          (item) =>
              (item.id == song.id ||
                  (item.hash != null &&
                      item.hash!.isNotEmpty &&
                      item.hash == song.hash))
              ? item.copyWith(liked: liked)
              : item,
        )
        .toList();
    searchController.results = searchController.results
        .map((item) => item.id == song.id ? item.copyWith(liked: liked) : item)
        .toList();
    playerController.updateSongFavorite(song, liked);
    _refresh();
  }

  Future<void> _openCatalog(SearchCatalogItem item) async {
    final identity = 'catalog:${item.category.name}:${item.id}';
    if (detailIdentity == identity) return;
    final storageKeyPrefix = '$identity:${++_detailStorageEpoch}';
    final cached = _catalogDetailCache[identity];
    setState(() {
      _pageTransitionOffset = Offset.zero;
      _contentEntranceOffset = const Offset(0, 0.014);
      _pushCurrentDetail();
      detailTitle = item.title;
      detailSubtitle = item.subtitle;
      detailHeaderArtistName = item.category == SearchCategory.album
          ? _navigableArtistName(item.subtitle)
          : null;
      detailImageUrl = cached?.imageUrl ?? item.imageUrl;
      detailSongs =
          cached?.songs.map(libraryController.withFavoriteState).toList() ?? [];
      detailSongsLoadingMore = false;
      detailSongsHasMore = cached?.songsHasMore ?? false;
      detailSongsPage = cached?.songsPage ?? 1;
      _detailSongsRetryAfter = null;
      detailArtistMvs =
          cached?.artistMvs.map(libraryController.withFavoriteState).toList() ??
          [];
      detailRelatedItems = cached?.relatedItems ?? [];
      detailSimilarArtists = cached?.similarArtists ?? [];
      detailRelatedLoadingMore = false;
      detailRelatedHasMore = cached?.relatedHasMore ?? false;
      detailRelatedPage = 1;
      detailArtistMvsLoadingMore = false;
      detailArtistMvsHasMore = cached?.artistMvsHasMore ?? false;
      detailArtistMvsPage = 1;
      detailLoading = cached == null;
      detailKind = item.category == SearchCategory.artist
          ? CollectionDetailKind.artist
          : item.category == SearchCategory.playlist
          ? CollectionDetailKind.playlist
          : CollectionDetailKind.album;
      detailPlaylist = null;
      detailCatalogItem = cached?.item ?? item;
      detailRank = null;
      detailIdentity = identity;
      detailStorageKeyPrefix = storageKeyPrefix;
      detailSelectedTab = 0;
    });
    if (cached != null) return;
    try {
      final results = await Future.wait<Object>([
        repository.getCatalogSongs(item),
        if (item.category == SearchCategory.artist)
          repository.getArtistAlbumsPage(item, page: 1)
        else
          Future<List<SearchCatalogItem>>.value([]),
        if (item.category == SearchCategory.artist)
          repository
              .getSimilarArtists(item)
              .catchError((_) => <SearchCatalogItem>[])
        else
          Future<List<SearchCatalogItem>>.value([]),
        if (item.category == SearchCategory.artist)
          repository.getArtistMvs(item, page: 1).catchError((_) => <Song>[])
        else
          Future<List<Song>>.value([]),
      ]);
      if (!mounted || detailIdentity != identity) return;
      final songs = (results[0] as List<Song>)
          .map(libraryController.withFavoriteState)
          .toList();
      final relatedItems = results[1] as List<SearchCatalogItem>;
      final similarArtists = results[2] as List<SearchCatalogItem>;
      final artistMvs =
          ((item.category == SearchCategory.artist
                      ? results[3]
                      : const <Song>[])
                  as List<Song>)
              .map(libraryController.withFavoriteState)
              .toList();
      final songsHasMore =
          item.category == SearchCategory.artist &&
          songs.length >= _artistSongsPageSize;
      final relatedHasMore =
          item.category == SearchCategory.artist && relatedItems.isNotEmpty;
      final artistMvsHasMore =
          item.category == SearchCategory.artist && artistMvs.length >= 30;
      _catalogDetailCache[identity] = _CachedCatalogDetail(
        item: item,
        imageUrl: item.imageUrl,
        songs: songs,
        songsPage: 1,
        songsHasMore: songsHasMore,
        artistMvs: artistMvs,
        relatedItems: relatedItems,
        similarArtists: similarArtists,
        relatedHasMore: relatedHasMore,
        artistMvsHasMore: artistMvsHasMore,
      );
      setState(() {
        detailCatalogItem = item;
        detailImageUrl = item.imageUrl;
        detailSongs = songs;
        detailSongsPage = 1;
        detailSongsHasMore = songsHasMore;
        detailSongsLoadingMore = false;
        if (item.category == SearchCategory.artist) {
          detailRelatedItems = relatedItems;
          detailSimilarArtists = similarArtists;
          detailArtistMvs = artistMvs;
          detailRelatedPage = 1;
          detailRelatedHasMore = relatedHasMore;
          detailArtistMvsPage = 1;
          detailArtistMvsHasMore = artistMvsHasMore;
        }
        detailLoading = false;
      });
      if (item.category == SearchCategory.album) {
        final finalItem = await _hydrateAlbumReleaseDate(item, songs);
        if (!mounted) return;
        _catalogDetailCache[identity] = _CachedCatalogDetail(
          item: finalItem,
          imageUrl: finalItem.imageUrl,
          songs: songs,
        );
        if (detailIdentity == identity) {
          setState(() => detailCatalogItem = finalItem);
        }
      } else if (item.category == SearchCategory.artist) {
        final artistHeaderImage = await _resolveArtistHeaderImage(item, songs);
        if (!mounted) return;
        final resolvedImage = artistHeaderImage ?? item.imageUrl;
        final existingCache = _catalogDetailCache[identity];
        _catalogDetailCache[identity] = _CachedCatalogDetail(
          item: item,
          imageUrl: resolvedImage,
          songs: existingCache?.songs ?? songs,
          songsPage: existingCache?.songsPage ?? 1,
          songsHasMore: existingCache?.songsHasMore ?? songsHasMore,
          artistMvs: existingCache?.artistMvs ?? artistMvs,
          relatedItems: existingCache?.relatedItems ?? relatedItems,
          similarArtists: existingCache?.similarArtists ?? similarArtists,
          relatedHasMore: existingCache?.relatedHasMore ?? relatedHasMore,
          artistMvsHasMore: existingCache?.artistMvsHasMore ?? artistMvsHasMore,
        );
        if (detailIdentity == identity && resolvedImage != detailImageUrl) {
          setState(() => detailImageUrl = resolvedImage);
        }
      }
    } catch (error) {
      if (!mounted || detailIdentity != identity) return;
      setState(() => detailLoading = false);
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<String?> _resolveArtistHeaderImage(
    SearchCatalogItem artist,
    List<Song> songs,
  ) async {
    final knownImage = artist.imageUrl?.trim();
    if (knownImage != null && knownImage.isNotEmpty) return knownImage;
    for (final song in songs.take(3)) {
      try {
        final portraits = await repository.getArtistPortraits(song);
        for (final portrait in portraits) {
          final imageUrl = portrait.trim();
          if (imageUrl.isNotEmpty) return imageUrl;
        }
      } catch (_) {
        // Keep the default avatar when no upstream portrait is available.
      }
    }
    return null;
  }

  Future<void> _loadMoreDetailSongs() async {
    if (detailSongsLoadingMore || !detailSongsHasMore) return;
    if (_detailSongsRetryAfter != null &&
        DateTime.now().isBefore(_detailSongsRetryAfter!)) {
      return;
    }
    final identity = detailIdentity;
    final rank = detailRank;
    final artist = detailCatalogItem;
    final isRank = rank != null;
    final isArtist = !isRank && artist?.category == SearchCategory.artist;
    if (!isRank && !isArtist) return;

    final pageSize = isRank ? _rankSongsPageSize : _artistSongsPageSize;
    final nextPage = detailSongsPage + 1;
    _detailSongsRetryAfter = null;
    setState(() => detailSongsLoadingMore = true);
    try {
      final rawMore = isRank
          ? await repository.getRankSongs(
              rank.rankId,
              page: nextPage,
              pageSize: pageSize,
            )
          : await repository.getCatalogSongsPage(
              artist!,
              page: nextPage,
              pageSize: pageSize,
            );
      if (!mounted || detailIdentity != identity) return;
      final mapped = rawMore.map(libraryController.withFavoriteState).toList();
      final merged = <Song>[...detailSongs];
      final seen = <String>{
        for (final song in detailSongs)
          song.hash?.isNotEmpty == true ? song.hash! : song.id,
      };
      final beforeCount = merged.length;
      for (final song in mapped) {
        final key = song.hash?.isNotEmpty == true ? song.hash! : song.id;
        if (key.isEmpty || !seen.add(key)) continue;
        merged.add(song);
      }
      final hasMore = rawMore.length >= pageSize && merged.length > beforeCount;
      if (isRank) {
        _rankDetailCache[rank.rankId] = merged;
      } else if (identity != null) {
        final existing = _catalogDetailCache[identity];
        if (existing != null) {
          _catalogDetailCache[identity] = _CachedCatalogDetail(
            item: existing.item,
            imageUrl: existing.imageUrl,
            songs: merged,
            songsPage: nextPage,
            songsHasMore: hasMore,
            artistMvs: existing.artistMvs,
            relatedItems: existing.relatedItems,
            similarArtists: existing.similarArtists,
            relatedHasMore: existing.relatedHasMore,
            artistMvsHasMore: existing.artistMvsHasMore,
          );
        }
      }
      setState(() {
        detailSongs = merged;
        detailSongsPage = nextPage;
        detailSongsHasMore = hasMore;
        detailSongsLoadingMore = false;
      });
    } catch (error) {
      if (!mounted || detailIdentity != identity) return;
      // 瞬时网络异常不永久关闭后续分页，仅短暂冷却避免滚动连续重试。
      _detailSongsRetryAfter = DateTime.now().add(const Duration(seconds: 3));
      setState(() {
        detailSongsLoadingMore = false;
      });
      _showNotice('加载更多失败，稍后滚动可重试', kind: AppNoticeKind.error);
    }
  }

  Future<void> _loadMoreArtistAlbums() async {
    final item = detailCatalogItem;
    if (item == null ||
        item.category != SearchCategory.artist ||
        detailRelatedLoadingMore ||
        !detailRelatedHasMore) {
      return;
    }
    setState(() => detailRelatedLoadingMore = true);
    try {
      final nextPage = detailRelatedPage + 1;
      final more = await repository.getArtistAlbumsPage(item, page: nextPage);
      if (!mounted) return;
      setState(() {
        final beforeCount = detailRelatedItems.length;
        final merged = _mergeCatalogItems(detailRelatedItems, more);
        detailRelatedPage = nextPage;
        detailRelatedHasMore = more.isNotEmpty && merged.length > beforeCount;
        detailRelatedItems = merged;
        detailRelatedLoadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        detailRelatedHasMore = false;
        detailRelatedLoadingMore = false;
      });
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _loadMoreArtistMvs() async {
    final item = detailCatalogItem;
    if (item == null ||
        item.category != SearchCategory.artist ||
        detailArtistMvsLoadingMore ||
        !detailArtistMvsHasMore) {
      return;
    }
    setState(() => detailArtistMvsLoadingMore = true);
    try {
      final nextPage = detailArtistMvsPage + 1;
      final more = await repository.getArtistMvs(item, page: nextPage);
      if (!mounted) return;
      final mapped = more.map(libraryController.withFavoriteState).toList();
      setState(() {
        final beforeCount = detailArtistMvs.length;
        final merged = <Song>[...detailArtistMvs];
        final seen = <String>{
          for (final s in detailArtistMvs)
            s.id.isNotEmpty ? s.id : (s.hash ?? s.title),
        };
        for (final s in mapped) {
          final key = s.id.isNotEmpty ? s.id : (s.hash ?? s.title);
          if (seen.add(key)) merged.add(s);
        }
        detailArtistMvsPage = nextPage;
        detailArtistMvsHasMore = more.isNotEmpty && merged.length > beforeCount;
        detailArtistMvs = merged;
        detailArtistMvsLoadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        detailArtistMvsHasMore = false;
        detailArtistMvsLoadingMore = false;
      });
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  List<SearchCatalogItem> _mergeCatalogItems(
    List<SearchCatalogItem> current,
    List<SearchCatalogItem> incoming,
  ) {
    final merged = <SearchCatalogItem>[];
    final seen = <String>{};
    for (final item in [...current, ...incoming]) {
      final key = item.id.isNotEmpty ? item.id : item.title;
      if (seen.add(key)) merged.add(item);
    }
    return merged;
  }

  Future<void> _openPlaylist(MusicPlaylist playlist) async {
    final identity = 'playlist:${playlist.kind.name}:${playlist.id}';
    if (detailIdentity == identity) return;
    final storageKeyPrefix = '$identity:${++_detailStorageEpoch}';
    final cachedSongs = libraryController
        .peekCachedPlaylistSongs(playlist)
        .map(libraryController.withFavoriteState)
        .toList();
    String? initialCover = playlist.coverUrl;
    if ((initialCover == null || initialCover.isEmpty) &&
        !playlist.hasCustomCover &&
        cachedSongs.isNotEmpty) {
      final firstCover = cachedSongs.first.coverUrl;
      if (firstCover != null && firstCover.isNotEmpty) {
        initialCover = firstCover;
      }
    }
    setState(() {
      _pageTransitionOffset = Offset.zero;
      _contentEntranceOffset = const Offset(0, 0.014);
      _pushCurrentDetail();
      detailTitle = playlist.name;
      detailSubtitle = cachedSongs.isNotEmpty
          ? '${cachedSongs.length} 首'
          : '${playlist.songCount} 首';
      detailHeaderArtistName = null;
      detailImageUrl = initialCover;
      detailSongs = cachedSongs;
      detailSongsLoadingMore = false;
      detailSongsHasMore = false;
      detailSongsPage = 1;
      _detailSongsRetryAfter = null;
      detailRelatedItems = [];
      detailSimilarArtists = [];
      detailRelatedLoadingMore = false;
      detailRelatedHasMore = false;
      detailRelatedPage = 1;
      detailLoading = cachedSongs.isEmpty;
      detailKind = playlist.kind == MusicPlaylistKind.album
          ? CollectionDetailKind.album
          : CollectionDetailKind.playlist;
      detailPlaylist = playlist;
      detailCatalogItem =
          playlist.kind == MusicPlaylistKind.collectedPlaylist ||
              playlist.kind == MusicPlaylistKind.album
          ? _catalogFromPlaylist(playlist)
          : null;
      detailRank = null;
      detailIdentity = identity;
      detailStorageKeyPrefix = storageKeyPrefix;
      detailSelectedTab = 0;
    });
    try {
      final songs = await libraryController.loadPlaylist(playlist);
      if (!mounted || detailIdentity != identity) return;
      final baseCatalogItem = detailCatalogItem;
      setState(() {
        detailSongs = songs.map(libraryController.withFavoriteState).toList();
        if (songs.isNotEmpty) {
          detailSubtitle = '${songs.length} 首';
          if (!playlist.hasCustomCover &&
              (playlist.kind == MusicPlaylistKind.createdPlaylist ||
                  playlist.kind == MusicPlaylistKind.favoriteSongs)) {
            final firstCover = songs.first.coverUrl;
            if (firstCover != null && firstCover.isNotEmpty) {
              detailImageUrl = firstCover;
            }
          }
        }
        detailLoading = false;
      });
      if (playlist.kind == MusicPlaylistKind.album && baseCatalogItem != null) {
        final updatedCatalogItem = await _hydrateAlbumReleaseDate(
          baseCatalogItem,
          songs,
        );
        if (!mounted || detailIdentity != identity) return;
        setState(() => detailCatalogItem = updatedCatalogItem);
      }
    } catch (error) {
      if (!mounted || detailIdentity != identity) return;
      setState(() => detailLoading = false);
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _refreshCurrentDetail() async {
    if (detailLoading) return;
    if (detailPlaylist != null) {
      final playlist = detailPlaylist!;
      setState(() => detailLoading = true);
      try {
        final songs = await libraryController.loadPlaylist(
          playlist,
          refresh: true,
        );
        if (!mounted) return;
        final baseCatalogItem = detailCatalogItem;
        final updatedCatalogItem =
            playlist.kind == MusicPlaylistKind.album && baseCatalogItem != null
            ? await _hydrateAlbumReleaseDate(baseCatalogItem, songs)
            : baseCatalogItem;
        if (!mounted) return;
        setState(() {
          if (updatedCatalogItem != null) {
            detailCatalogItem = updatedCatalogItem;
          }
          detailSongs = songs.map(libraryController.withFavoriteState).toList();
          if (songs.isNotEmpty) {
            detailSubtitle = '${songs.length} 首';
            if (!playlist.hasCustomCover &&
                (playlist.kind == MusicPlaylistKind.createdPlaylist ||
                    playlist.kind == MusicPlaylistKind.favoriteSongs)) {
              final firstCover = songs.first.coverUrl;
              if (firstCover != null && firstCover.isNotEmpty) {
                detailImageUrl = firstCover;
              }
            }
          }
          detailLoading = false;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => detailLoading = false);
        _showNotice(error.toString(), kind: AppNoticeKind.error);
      }
      return;
    }

    if (detailCatalogItem != null) {
      final item = detailCatalogItem!;
      setState(() {
        detailLoading = true;
        detailRelatedPage = 1;
        detailArtistMvsPage = 1;
      });
      try {
        final results = await Future.wait<Object>([
          repository.getCatalogSongs(item),
          if (item.category == SearchCategory.artist)
            repository.getArtistAlbumsPage(item, page: 1)
          else
            Future<List<SearchCatalogItem>>.value([]),
          if (item.category == SearchCategory.artist)
            repository
                .getSimilarArtists(item)
                .catchError((_) => <SearchCatalogItem>[])
          else
            Future<List<SearchCatalogItem>>.value([]),
          if (item.category == SearchCategory.artist)
            repository.getArtistMvs(item, page: 1).catchError((_) => <Song>[])
          else
            Future<List<Song>>.value([]),
        ]);
        if (!mounted) return;
        final songs = (results[0] as List<Song>)
            .map(libraryController.withFavoriteState)
            .toList();
        final relatedItems = (results[1] as List<SearchCatalogItem>);
        final similarArtists = (results[2] as List<SearchCatalogItem>);
        final artistMvs =
            ((item.category == SearchCategory.artist
                        ? results[3]
                        : const <Song>[])
                    as List<Song>)
                .map(libraryController.withFavoriteState)
                .toList();
        final finalItem = item.category == SearchCategory.album
            ? await _hydrateAlbumReleaseDate(item, songs)
            : item;
        final artistHeaderImage = item.category == SearchCategory.artist
            ? await _resolveArtistHeaderImage(finalItem, songs)
            : finalItem.imageUrl;
        if (!mounted) return;
        final songsHasMore =
            item.category == SearchCategory.artist &&
            songs.length >= _artistSongsPageSize;
        if (detailIdentity != null) {
          _catalogDetailCache[detailIdentity!] = _CachedCatalogDetail(
            item: finalItem,
            imageUrl: artistHeaderImage,
            songs: songs,
            songsPage: 1,
            songsHasMore: songsHasMore,
            artistMvs: artistMvs,
            relatedItems: relatedItems,
            similarArtists: similarArtists,
            relatedHasMore:
                item.category == SearchCategory.artist &&
                relatedItems.isNotEmpty,
            artistMvsHasMore:
                item.category == SearchCategory.artist && artistMvs.isNotEmpty,
          );
        }
        setState(() {
          detailCatalogItem = finalItem;
          detailSongs = songs;
          detailSongsPage = 1;
          detailSongsHasMore = songsHasMore;
          detailSongsLoadingMore = false;
          detailRelatedItems = relatedItems;
          detailSimilarArtists = similarArtists;
          detailArtistMvs = artistMvs;
          detailImageUrl = artistHeaderImage;
          detailRelatedHasMore =
              item.category == SearchCategory.artist && relatedItems.isNotEmpty;
          detailArtistMvsHasMore =
              item.category == SearchCategory.artist && artistMvs.isNotEmpty;
          detailLoading = false;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => detailLoading = false);
        _showNotice(error.toString(), kind: AppNoticeKind.error);
      }
      return;
    }

    if (detailTitle == '每日推荐') {
      setState(() => detailLoading = true);
      try {
        await recommendationController.loadDaily(refresh: true);
        if (!mounted) return;
        final songs = recommendationController.dailySongs;
        setState(() {
          detailSongs = songs;
          if (songs.isNotEmpty) {
            final firstCover = songs
                .map((song) => song.coverUrl?.trim() ?? '')
                .firstWhere((url) => url.isNotEmpty, orElse: () => '');
            if (firstCover.isNotEmpty) detailImageUrl = firstCover;
          }
          detailLoading = false;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => detailLoading = false);
        _showNotice(error.toString(), kind: AppNoticeKind.error);
      }
      return;
    }
  }

  Future<void> _openArtistFromSong(Song song) async {
    if (song.isExternalSource) {
      return;
    }
    final artists = visibleSongArtists(song);
    if (artists.isNotEmpty) {
      final first = artists.first;
      final clean = _navigableArtistName(first.name);
      if (clean != null) {
        await _openArtistByName(
          clean,
          artistId: first.id ?? (artists.length == 1 ? song.artistId : null),
        );
        return;
      }
    }
    final artistName = _navigableArtistName(song.artist);
    if (artistName == null) return;
    await _openArtistByName(artistName, artistId: song.artistId);
  }

  Future<void> _openArtistByName(String artistName, {int? artistId}) async {
    final cleanName = _navigableArtistName(artistName);
    if (cleanName == null) return;
    var id = artistId != null && artistId > 0 ? artistId.toString() : '';
    String? image;

    try {
      final matches = await repository.searchCatalog(
        cleanName,
        SearchCategory.artist,
      );
      SearchCatalogItem? exactMatch;
      for (final match in matches) {
        if (_isSameArtistName(match.title, cleanName)) {
          exactMatch = match;
          break;
        }
      }

      if (exactMatch != null) {
        if (id.isEmpty) id = exactMatch.id;
        image = exactMatch.imageUrl;
      }
    } catch (_) {
      // Ignore artist catalog search failure.
    }

    if (id.isEmpty) {
      try {
        final songs = await repository.searchSongs(cleanName);
        for (final song in songs) {
          for (final artist in song.artists) {
            if (_isSameArtistName(artist.name, cleanName) &&
                artist.id != null &&
                artist.id! > 0) {
              id = artist.id!.toString();
              image ??= song.coverUrl;
              break;
            }
          }
          if (id.isNotEmpty) break;
        }
      } catch (_) {
        // Ignore song search fallback failure.
      }
    }

    if (id.isEmpty) return;
    await _openCatalog(
      SearchCatalogItem(
        id: id,
        title: cleanName,
        subtitle: '',
        category: SearchCategory.artist,
        imageUrl: image,
      ),
    );
  }

  Future<List<LyricLine>> _loadLyricsCached(Song song) {
    final key = _lyricCacheKey(song);
    final cached = _lyricsCache[key];
    if (cached != null) return Future.value(cached);
    final pending = _lyricsRequests[key];
    if (pending != null) return pending;
    final request = repository
        .getLyrics(song)
        .then((lines) {
          _lyricsCache[key] = lines;
          _lyricsRequests.remove(key);
          return lines;
        })
        .catchError((Object error) {
          _lyricsRequests.remove(key);
          throw error;
        });
    _lyricsRequests[key] = request;
    return request;
  }

  Future<void> _setDesktopLyricsVisible(bool visible) async {
    if (_desktopLyricsVisible == visible) return;
    setState(() => _desktopLyricsVisible = visible);
    try {
      await _windowsMediaBridge.setDesktopLyricsLocked(_desktopLyricsLocked);
      await _windowsMediaBridge.setDesktopLyricsFontSize(
        _desktopLyricsFontSize,
      );
      await _windowsMediaBridge
          .setDesktopLyricsVisible(visible)
          .timeout(const Duration(milliseconds: 800));
      if (visible) _scheduleDesktopLyricsSync(immediate: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _desktopLyricsVisible = false);
    }
  }

  void _scheduleDesktopLyricsSync({bool immediate = false}) {
    if (!_desktopLyricsVisible) return;
    if (immediate) _desktopLyricsTimer?.cancel();
    if (_desktopLyricsTimer?.isActive ?? false) return;
    _desktopLyricsTimer = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 50),
      () => unawaited(_syncDesktopLyrics()),
    );
  }

  Future<void> _syncDesktopLyrics() async {
    if (!_desktopLyricsVisible) return;
    if (_desktopLyricsSyncing) return;
    _desktopLyricsSyncing = true;
    try {
      await _performDesktopLyricsSync();
    } finally {
      _desktopLyricsSyncing = false;
      if (_desktopLyricsVisible) {
        _scheduleDesktopLyricsSync();
      }
    }
  }

  Future<void> _performDesktopLyricsSync() async {
    if (!_desktopLyricsVisible) return;
    final song = playerController.currentSong;
    if (song == null) {
      await _windowsMediaBridge.updateDesktopLyrics(
        text: '晴听音乐',
        secondary: '选择一首歌开始播放',
        progress: 0,
        dark: true,
        accent: AppColors.primary.toARGB32(),
      );
      return;
    }
    List<LyricLine> lines;
    try {
      lines = await _loadLyricsCached(song);
    } catch (_) {
      lines = const [];
    }
    if (!_desktopLyricsVisible || playerController.currentSong?.id != song.id) {
      return;
    }
    final position = playerController.position;
    var activeIndex = -1;
    for (var index = 0; index < lines.length; index++) {
      if (lines[index].time <= position) {
        activeIndex = index;
      } else {
        break;
      }
    }
    final active = activeIndex >= 0 ? lines[activeIndex] : null;
    final secondary = <String>[
      if (_showLyricTranslation &&
          (active?.translation ?? '').trim().isNotEmpty)
        active!.translation!.trim(),
      if (_showLyricTransliteration &&
          (active?.transliteration ?? '').trim().isNotEmpty)
        active!.transliteration!.trim(),
    ];
    if (secondary.isEmpty && activeIndex + 1 < lines.length) {
      secondary.add(lines[activeIndex + 1].text);
    }

    final timing = active == null
        ? const LyricProgressFrame(progress: 0, velocity: 0)
        : resolveLyricProgress(active, position);

    await _windowsMediaBridge.updateDesktopLyrics(
      text: active?.text ?? (lines.isEmpty ? song.title : '…'),
      secondary: secondary.join('  ·  '),
      progress: timing.progress,
      velocity: playerController.isPlaying ? timing.velocity : 0,
      dark: true,
      accent: AppColors.primary.toARGB32(),
    );
  }

  Future<void> _showAddToPlaylist(Song song) async {
    if (!song.canAddToPlaylist) {
      _showNotice(song.isMv ? 'MV音源暂不支持加入自建歌单' : '该音源暂不支持加入自建歌单');
      return;
    }
    if (_playlistOperationBusy) return;
    setState(() {
      _playlistOperationBusy = true;
      _playlistOperationIndicatorVisible = true;
      _playlistOperationMessage = '正在准备歌单…';
    });
    try {
      if (authController != null && !authController!.isLoggedIn) {
        await _showLogin();
        if (authController != null && !authController!.isLoggedIn) return;
      }
      await libraryController
          .ensureLoaded(LibrarySection.playlists)
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final editable = libraryController.editablePlaylists;
      final containingIds = libraryController.getPlaylistIdsContainingSongSync(
        song,
        editable,
      );
      final hasUncachedPlaylists = editable.any(
        (playlist) => !libraryController.isPlaylistCached(playlist),
      );
      final containingIdsFuture = hasUncachedPlaylists
          ? libraryController.getPlaylistIdsContainingSong(song, editable)
          : null;
      setState(() {
        _playlistOperationIndicatorVisible = containingIdsFuture != null;
        _playlistOperationMessage = '正在检查歌单状态…';
      });
      if (!mounted) return;
      final isCurrent =
          playerController.currentSong != null &&
          libraryController.sameSong(playerController.currentSong!, song);
      final currentPlaylist = isCurrent ? _currentPlayingPlaylist : null;

      await showDialog<void>(
        context: context,
        builder: (_) => AddToPlaylistDialog(
          song: song,
          playlists: editable,
          containingPlaylistIds: containingIds,
          containingPlaylistIdsFuture: containingIdsFuture,
          onContainingStateLoaded: _hidePlaylistOperationIndicator,
          currentPlayingPlaylist: currentPlaylist,
          isCurrentPlayingSong: isCurrent,
          onAddToPlaylist: (playlist) => _addToPlaylist(playlist, song),
          onRemoveFromPlaylist: (playlist) =>
              _removeFromPlaylist(playlist, song),
          onRemoveAndSkipCurrent: (playlist) =>
              _removeAndSkipCurrent(playlist, song),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    } finally {
      if (mounted) {
        setState(() {
          _playlistOperationBusy = false;
          _playlistOperationIndicatorVisible = false;
        });
      }
    }
  }

  void _showNotice(String message, {AppNoticeKind kind = AppNoticeKind.info}) {
    if (!mounted || message.trim().isEmpty) return;
    _noticeTimer?.cancel();
    final notice = AppNoticeData(
      id: ++_noticeId,
      message: message.trim(),
      kind: kind,
    );
    setState(() => _notice = notice);
    _noticeTimer = Timer(const Duration(milliseconds: 2800), () {
      if (!mounted || _notice?.id != notice.id) return;
      setState(() => _notice = null);
    });
  }

  void _hidePlaylistOperationIndicator() {
    if (!mounted ||
        !_playlistOperationBusy ||
        _playlistOperationMessage != '正在检查歌单状态…') {
      return;
    }
    setState(() => _playlistOperationIndicatorVisible = false);
  }

  Future<void> _addToPlaylist(MusicPlaylist playlist, Song song) async {
    try {
      await libraryController.addToPlaylist(playlist, song);
      if (!mounted) return;
      _showNotice('已添加到 ${playlist.name}', kind: AppNoticeKind.success);
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _removeFromPlaylist(MusicPlaylist playlist, Song song) async {
    try {
      await libraryController.removeFromPlaylist(playlist, song);
      if (detailPlaylist?.listId == playlist.listId && mounted) {
        setState(() {
          detailSongs = detailSongs
              .where((item) => !libraryController.sameSong(item, song))
              .toList();
        });
      }
      if (!mounted) return;
      _showNotice(
        '已从 ${playlist.name} 移除 ${song.title}',
        kind: AppNoticeKind.success,
      );
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _removeAndSkipCurrent(MusicPlaylist playlist, Song song) async {
    try {
      await libraryController.removeFromPlaylist(playlist, song);
      if (detailPlaylist?.listId == playlist.listId && mounted) {
        setState(() {
          detailSongs = detailSongs
              .where((item) => !libraryController.sameSong(item, song))
              .toList();
        });
      }
      final current = playerController.currentSong;
      if (current != null && libraryController.sameSong(current, song)) {
        await playerController.removeFromQueue(current);
      }
      if (!mounted) return;
      _showNotice('已从「${playlist.name}」移除并跳过', kind: AppNoticeKind.success);
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  Future<void> _handleDeleteCloudSong(Song song) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AppDialog(
        icon: Icons.delete_outline_rounded,
        iconColor: AppColors.danger,
        title: '删除云盘歌曲',
        content: Text(
          '确定要从个人云盘中删除歌曲「${song.title}」吗？删除后文件无法找回。',
          style: TextStyle(color: AppColors.muted, fontSize: 13.5, height: 1.5),
        ),
        actions: [
          AppDialogButton.ghost(
            label: '取消',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          const SizedBox(width: 8),
          AppDialogButton.danger(
            label: '确认删除',
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await libraryController.deleteCloudSong(song);
      if (!mounted) return;
      _showNotice('已从个人云盘删除「${song.title}」', kind: AppNoticeKind.success);
    } catch (error) {
      if (!mounted) return;
      final msg = error is KugouApiException ? error.message : error.toString();
      _showNotice('删除失败：$msg', kind: AppNoticeKind.error);
    }
  }

  Future<void> _removeFromDetailPlaylist(Song song) async {
    final playlist = detailPlaylist;
    if (playlist == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _RemoveSongFromPlaylistDialog(
        songTitle: song.title,
        playlistName: playlist.name,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onRemove: () => Navigator.of(dialogContext).pop(true),
      ),
    );

    if (confirmed != true || !mounted) return;
    await _removeFromPlaylist(playlist, song);
  }

  Future<void> _openAlbumFromSong(Song song) async {
    if (song.isExternalSource) {
      return;
    }
    final albumId = song.albumId;
    if (albumId != null && albumId > 0) {
      final id = albumId.toString();
      await _openCatalog(
        SearchCatalogItem(
          id: id,
          title: song.album,
          subtitle: song.artist,
          category: SearchCategory.album,
          imageUrl: song.coverUrl,
          listId: id,
        ),
      );
      return;
    }

    final matches = await repository.searchCatalog(
      song.album,
      SearchCategory.album,
    );
    final normalizedAlbum = song.album.trim().toLowerCase();
    SearchCatalogItem? exactMatch;
    for (final candidate in matches) {
      if (candidate.title.trim().toLowerCase() == normalizedAlbum) {
        exactMatch = candidate;
        break;
      }
    }
    if (exactMatch != null) await _openCatalog(exactMatch);
  }

  Future<void> _toggleCatalogCollection(SearchCatalogItem item) async {
    try {
      final wasCollected = libraryController.isCatalogCollected(item);
      await libraryController.toggleCatalogCollection(item);
      if (!mounted) return;
      _showNotice(wasCollected ? '已取消收藏' : '已收藏', kind: AppNoticeKind.success);
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), kind: AppNoticeKind.error);
    }
  }

  SearchCatalogItem _catalogFromPlaylist(MusicPlaylist playlist) {
    final isAlbum = playlist.kind == MusicPlaylistKind.album;
    final isCollectedPlaylist =
        playlist.kind == MusicPlaylistKind.collectedPlaylist;
    final catalogId = isAlbum
        ? playlist.sourceAlbumId
        : isCollectedPlaylist
        ? playlist.sourcePlaylistId
        : playlist.id;
    final catalogListId = isAlbum
        ? catalogId
        : isCollectedPlaylist
        ? playlist.sourcePlaylistListId
        : playlist.listId;
    return SearchCatalogItem(
      id: catalogId,
      title: playlist.name,
      subtitle: '${playlist.songCount} 首',
      category: isAlbum ? SearchCategory.album : SearchCategory.playlist,
      imageUrl: playlist.coverUrl,
      listId: catalogListId,
      // user/playlist 的 list_create_userid 是用户侧收藏记录的创建者，
      // 不是专辑歌手。专辑由歌曲元数据或搜索结果补全该字段。
      ownerId: isAlbum ? null : playlist.ownerId,
      releaseDate: playlist.releaseDate,
    );
  }

  Future<SearchCatalogItem> _hydrateAlbumReleaseDate(
    SearchCatalogItem item,
    List<Song> songs,
  ) async {
    var releaseDate = item.releaseDate;
    final albumIds = <String>{
      for (final song in songs)
        if (song.albumId != null && song.albumId! > 0) song.albumId.toString(),
    };
    final sourceAlbumId = albumIds.isNotEmpty
        ? albumIds.first
        : (item.listId?.trim().isNotEmpty == true ? item.listId! : item.id);
    final songArtistId = songs
        .map((song) => song.artistId)
        .firstWhere(
          (artistId) => artistId != null && artistId > 0,
          orElse: () => null,
        )
        ?.toString();
    var ownerId = item.ownerId ?? songArtistId;

    if (releaseDate?.trim().isNotEmpty != true) {
      for (final albumId in albumIds) {
        releaseDate = await repository.getAlbumReleaseDate(albumId);
        if (releaseDate?.trim().isNotEmpty == true) break;
      }
    }

    SearchCatalogItem? matched;
    if (releaseDate?.trim().isNotEmpty != true || ownerId?.isNotEmpty != true) {
      try {
        final matches = await repository.searchCatalog(
          item.title,
          SearchCategory.album,
        );
        if (matches.isNotEmpty) {
          matched = matches.firstWhere(
            (candidate) =>
                candidate.id == sourceAlbumId ||
                (candidate.title == item.title &&
                    (item.subtitle.isEmpty ||
                        candidate.subtitle == item.subtitle)),
            orElse: () => matches.first,
          );
          releaseDate ??= matched.releaseDate;
          ownerId ??= matched.ownerId;
          if (releaseDate?.trim().isEmpty != false && matched.id.isNotEmpty) {
            releaseDate = await repository.getAlbumReleaseDate(matched.id);
          }
        }
      } catch (_) {
        // 元数据回补失败不影响专辑歌曲正常打开。
      }
    }
    return SearchCatalogItem(
      id: sourceAlbumId,
      title: item.title,
      subtitle: item.subtitle,
      category: item.category,
      imageUrl: item.imageUrl ?? matched?.imageUrl,
      listId: sourceAlbumId,
      ownerId: ownerId,
      releaseDate: releaseDate,
    );
  }

  Future<void> _openArtistFromNowPlaying(Song song) async {
    setState(() => showNowPlayingPage = false);
    await _openArtistFromSong(song);
  }

  void _pushCurrentDetail() {
    if (detailTitle == null) return;
    detailHistory.add(
      _DetailSnapshot(
        identity: detailIdentity,
        title: detailTitle!,
        subtitle: detailSubtitle,
        headerArtistName: detailHeaderArtistName,
        imageUrl: detailImageUrl,
        songs: detailSongs,
        songsPage: detailSongsPage,
        songsHasMore: detailSongsHasMore,
        songsLoadingMore: false,
        artistMvs: detailArtistMvs,
        relatedItems: detailRelatedItems,
        similarArtists: detailSimilarArtists,
        relatedPage: detailRelatedPage,
        relatedHasMore: detailRelatedHasMore,
        relatedLoadingMore: false,
        artistMvsPage: detailArtistMvsPage,
        artistMvsHasMore: detailArtistMvsHasMore,
        artistMvsLoadingMore: false,
        isLoading: detailLoading,
        kind: detailKind,
        playlist: detailPlaylist,
        catalogItem: detailCatalogItem,
        rank: detailRank,
        storageKeyPrefix: detailStorageKeyPrefix,
        selectedTab: detailSelectedTab,
      ),
    );
  }

  void _popDetail() {
    if (detailHistory.isEmpty) {
      setState(() {
        _pageTransitionOffset = Offset.zero;
        _contentEntranceOffset = Offset.zero;
        detailTitle = null;
        detailHeaderArtistName = null;
        detailPlaylist = null;
        detailCatalogItem = null;
        detailRank = null;
        detailIdentity = null;
        detailStorageKeyPrefix = null;
        detailSelectedTab = 0;
        detailSongs = [];
        detailSongsLoadingMore = false;
        detailSongsHasMore = false;
        detailSongsPage = 1;
        _detailSongsRetryAfter = null;
        detailSimilarArtists = [];
        detailRelatedLoadingMore = false;
        detailRelatedHasMore = false;
        detailRelatedPage = 1;
        detailArtistMvs = [];
        detailArtistMvsLoadingMore = false;
        detailArtistMvsHasMore = false;
        detailArtistMvsPage = 1;
      });
      return;
    }
    final previous = detailHistory.removeLast();
    setState(() {
      _pageTransitionOffset = Offset.zero;
      _contentEntranceOffset = Offset.zero;
      detailIdentity = previous.identity;
      detailTitle = previous.title;
      detailSubtitle = previous.subtitle;
      detailHeaderArtistName = previous.headerArtistName;
      detailImageUrl = previous.imageUrl;
      detailSongs = previous.songs;
      detailSongsPage = previous.songsPage;
      detailSongsHasMore = previous.songsHasMore;
      detailSongsLoadingMore = false;
      _detailSongsRetryAfter = null;
      detailArtistMvs = previous.artistMvs;
      detailRelatedItems = previous.relatedItems;
      detailSimilarArtists = previous.similarArtists;
      detailRelatedPage = previous.relatedPage;
      detailRelatedHasMore = previous.relatedHasMore;
      detailRelatedLoadingMore = false;
      detailArtistMvsPage = previous.artistMvsPage;
      detailArtistMvsHasMore = previous.artistMvsHasMore;
      detailArtistMvsLoadingMore = false;
      detailLoading = previous.isLoading;
      detailKind = previous.kind;
      detailPlaylist = previous.playlist;
      detailCatalogItem = previous.catalogItem;
      detailRank = previous.rank;
      detailStorageKeyPrefix = previous.storageKeyPrefix;
      detailSelectedTab = previous.selectedTab;
    });
  }

  @override
  void dispose() {
    _prewarmEpoch++;
    _windowStateDebounceTimer?.cancel();
    FocusManager.instance.removeEarlyKeyEventHandler(_handleGlobalKeyEvent);
    _noticeTimer?.cancel();
    _desktopLyricsTimer?.cancel();
    _sessionExpiredSubscription?.cancel();
    widget.themeController.removeListener(_handleThemeChanged);
    if (Platform.isWindows && widget.enableWindowControls) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
    }
    playerController.progress.removeListener(_handlePlayerProgress);
    playerController
      ..removeListener(_handlePlayerChanged)
      ..dispose();
    playbackQualityController
      ..removeListener(_refresh)
      ..dispose();
    searchController
      ..removeListener(_refresh)
      ..dispose();
    libraryController
      ..removeListener(_refresh)
      ..dispose();
    recommendationController
      ..removeListener(_refresh)
      ..dispose();
    updateController
      ..removeListener(_refresh)
      ..dispose();
    authController
      ?..removeListener(_handleAuthChanged)
      ..dispose();
    if (Platform.isWindows && widget.enableWindowControls) {
      unawaited(_windowsMediaBridge.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;
    final autoCompact = screenWidth < 1050;
    final compactSidebar = autoCompact || !_sidebarExpanded;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (showNowPlayingPage) {
          setState(() => showNowPlayingPage = false);
        } else if (showQueuePanel) {
          setState(() => showQueuePanel = false);
        } else if (detailTitle != null || detailHistory.isNotEmpty) {
          _popDetail();
        } else if (selectedIndex != 0) {
          setState(() {
            _pageTransitionOffset = const Offset(0, 0.009);
            _contentEntranceOffset = Offset.zero;
            selectedIndex = 0;
          });
        } else if (Platform.isAndroid) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.page,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.sidebar, AppColors.page],
            ),
          ),
          child: AsyncOperationOverlay(
            active:
                _playlistOperationBusy && _playlistOperationIndicatorVisible,
            message: _playlistOperationMessage,
            top: isMobile ? MediaQuery.paddingOf(context).top + 56 : 72,
            child: Stack(
              children: [
                if (isMobile)
                  Column(
                    children: [
                      SafeArea(
                        bottom: false,
                        child: detailTitle == null
                            ? _MobileTopBar(
                                isDark: widget.themeController.isDark,
                                onToggleTheme: widget.themeController.toggle,
                                loginLabel:
                                    authController?.session.displayName ?? '登录',
                                avatarUrl:
                                    authController?.session.avatarUrl ?? '',
                                isLoggedIn: authController?.isLoggedIn ?? false,
                                onLogin: _handleAccountEntry,
                              )
                            : const SizedBox.shrink(),
                      ),
                      Expanded(
                        child: SmoothViewSwitcher(
                          duration: _pageTransitionOffset == Offset.zero
                              ? const Duration(milliseconds: 120)
                              : const Duration(milliseconds: 185),
                          reverseDuration: const Duration(milliseconds: 65),
                          beginOffset: _pageTransitionOffset,
                          child: _safeSelectedPage(),
                        ),
                      ),
                      _MobileMiniPlayer(
                        controller: playerController,
                        onOpenNowPlaying: playerController.currentSong == null
                            ? null
                            : () => setState(() => showNowPlayingPage = true),
                        onQueuePressed: () {
                          setState(() => showQueuePanel = !showQueuePanel);
                        },
                      ),
                      _MobileBottomNav(
                        selectedIndex: selectedIndex,
                        onChanged: (index) {
                          setState(() {
                            _pageTransitionOffset = const Offset(0, 0.009);
                            _contentEntranceOffset = Offset.zero;
                            selectedIndex = index;
                            detailTitle = null;
                            detailHeaderArtistName = null;
                            detailPlaylist = null;
                            detailCatalogItem = null;
                            detailIdentity = null;
                            detailStorageKeyPrefix = null;
                            detailSelectedTab = 0;
                            detailHistory.clear();
                            showNowPlayingPage = false;
                          });
                        },
                      ),
                    ],
                  )
                else
                  Column(
                    children: [
                      if (widget.enableWindowControls && !isMobile)
                        AppWindowCaption(
                          enabled: widget.enableWindowControls,
                          transparentOverlay: true,
                        ),
                      Expanded(
                        child: Row(
                          children: [
                            AppSidebar(
                              compact: compactSidebar,
                              selectedIndex: selectedIndex,
                              onChanged: (index) {
                                setState(() {
                                  _pageTransitionOffset = const Offset(
                                    0,
                                    0.009,
                                  );
                                  _contentEntranceOffset = Offset.zero;
                                  selectedIndex = index;
                                  detailTitle = null;
                                  detailHeaderArtistName = null;
                                  detailPlaylist = null;
                                  detailCatalogItem = null;
                                  detailIdentity = null;
                                  detailStorageKeyPrefix = null;
                                  detailSelectedTab = 0;
                                  detailHistory.clear();
                                  showNowPlayingPage = false;
                                });
                              },
                              loginLabel:
                                  authController?.session.displayName ?? '演示模式',
                              avatarUrl:
                                  authController?.session.avatarUrl ?? '',
                              isLoggedIn: authController?.isLoggedIn ?? false,
                              vipTooltip: _vipTooltip,
                              onLogin: _handleAccountEntry,
                              isDark: widget.themeController.isDark,
                              onToggleTheme: widget.themeController.toggle,
                            ),
                            SidebarDividerHandle(
                              compact: compactSidebar,
                              onToggle: () {
                                setState(() {
                                  _sidebarExpanded = compactSidebar;
                                });
                                unawaited(
                                  _preferences.write(
                                    'sidebarExpanded',
                                    _sidebarExpanded,
                                  ),
                                );
                              },
                            ),
                            Expanded(
                              child: SmoothViewSwitcher(
                                duration: _pageTransitionOffset == Offset.zero
                                    ? const Duration(milliseconds: 120)
                                    : const Duration(milliseconds: 185),
                                reverseDuration: const Duration(
                                  milliseconds: 65,
                                ),
                                beginOffset: _pageTransitionOffset,
                                child: _safeSelectedPage(),
                              ),
                            ),
                          ],
                        ),
                      ),
                      PlayerBar(
                        controller: playerController,
                        playbackQualityController: playbackQualityController,
                        apiClient: apiClient,
                        libraryController: libraryController,
                        desktopLyricsVisible: _desktopLyricsVisible,
                        onDesktopLyricsChanged: (value) {
                          unawaited(_setDesktopLyricsVisible(value));
                        },
                        onNowPlayingPressed:
                            playerController.currentSong == null
                            ? null
                            : () => setState(() => showNowPlayingPage = true),
                        onOpenAlbum: _openAlbumFromSong,
                        onOpenArtist: _openArtistFromSong,
                        onLike: _toggleFavorite,
                        onAddToPlaylist: _showAddToPlaylist,
                        isAddedToPlaylist:
                            playerController.currentSong != null &&
                            libraryController.isSongInAnyPlaylistSync(
                              playerController.currentSong!,
                            ),
                        currentPlayingPlaylist: _currentPlayingPlaylist,
                        onRemoveFromCurrentPlaylistAndSkip:
                            _removeAndSkipCurrent,
                        isFm: _isFmSession,
                        onDislikeFm: _handleDislikeFm,
                        onQueuePressed: () {
                          setState(() => showQueuePanel = !showQueuePanel);
                        },
                      ),
                    ],
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !showQueuePanel,
                    child: AnimatedOpacity(
                      opacity: showQueuePanel ? 1 : 0,
                      duration: AppMotion.normal,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => showQueuePanel = false),
                        child: ColoredBox(
                          color: AppColors.scrim,
                          child: Align(
                            alignment: isMobile
                                ? Alignment.bottomCenter
                                : Alignment.centerRight,
                            child: AnimatedSwitcher(
                              duration: AppMotion.slow,
                              reverseDuration: AppMotion.normal,
                              switchInCurve: AppMotion.curve,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: isMobile
                                            ? const Offset(0, 0.14)
                                            : const Offset(0.08, 0),
                                        end: Offset.zero,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                              child: showQueuePanel
                                  ? GestureDetector(
                                      key: const ValueKey('queue-panel'),
                                      onTap: () {},
                                      child: PlayQueuePanel(
                                        controller: playerController,
                                        onClose: () => setState(
                                          () => showQueuePanel = false,
                                        ),
                                      ),
                                    )
                                  : const SizedBox(
                                      key: ValueKey('queue-panel-hidden'),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: !showNowPlayingPage,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      reverseDuration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final curved = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        );
                        return FadeTransition(
                          opacity: curved,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.032),
                              end: Offset.zero,
                            ).animate(curved),
                            child: child,
                          ),
                        );
                      },
                      child: showNowPlayingPage
                          ? RepaintBoundary(
                              key: const ValueKey('now-playing-page'),
                              child: NowPlayingPage(
                                controller: playerController,
                                playbackQualityController:
                                    playbackQualityController,
                                onClose: () =>
                                    setState(() => showNowPlayingPage = false),
                                loadLyrics: _loadLyricsCached,
                                onLike: _toggleFavorite,
                                onAddToPlaylist: _showAddToPlaylist,
                                isAddedToPlaylist:
                                    playerController.currentSong != null &&
                                    libraryController.isSongInAnyPlaylistSync(
                                      playerController.currentSong!,
                                    ),
                                onOpenArtist: _openArtistFromNowPlaying,
                                isFm: _isFmSession,
                                onDislikeFm: _handleDislikeFm,
                                desktopLyricsVisible: _desktopLyricsVisible,
                                onDesktopLyricsChanged: (value) {
                                  unawaited(_setDesktopLyricsVisible(value));
                                },
                                showTranslation: _showLyricTranslation,
                                showTransliteration: _showLyricTransliteration,
                                onTranslationChanged: (value) {
                                  setState(() => _showLyricTranslation = value);
                                  _scheduleDesktopLyricsSync(immediate: true);
                                },
                                onTransliterationChanged: (value) {
                                  setState(
                                    () => _showLyricTransliteration = value,
                                  );
                                  _scheduleDesktopLyricsSync(immediate: true);
                                },
                                loadArtistPortraits:
                                    repository.getArtistPortraits,
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('now-playing-empty'),
                            ),
                    ),
                  ),
                ),
                if (showNowPlayingPage && !isMobile)
                  Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    child: IgnorePointer(
                      ignoring: !widget.enableWindowControls,
                      child: AppWindowCaption(
                        enabled: widget.enableWindowControls,
                        transparentOverlay: true,
                      ),
                    ),
                  ),
                AppNoticeHost(notice: _notice),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _safeSelectedPage() {
    try {
      return _selectedPage();
    } catch (error, stack) {
      CrashLogService.record(
        error,
        stack,
        source: 'MusicShell._selectedPage',
        context: 'selectedIndex=$selectedIndex detailTitle=$detailTitle',
      );
      return Center(
        key: const ValueKey('shell-page-error-fallback'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '当前页面渲染出现异常',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '错误日志已写入 ${CrashLogService.logFile.path}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      detailTitle = null;
                      selectedIndex = 0;
                    });
                  },
                  child: const Text('返回我的音乐'),
                ),
              ],
            ),
          ),
        ),
      );
    }
  }

  Widget _selectedPage() {
    if (detailTitle != null) {
      final isCollected = detailCatalogItem == null
          ? false
          : libraryController.isCatalogCollected(detailCatalogItem!);
      final collectionItem = detailCatalogItem;
      return CollectionDetailPage(
        key: ValueKey(
          'shell-detail-${detailIdentity ?? '$detailKind:$detailTitle'}',
        ),
        kind: detailKind,
        title: detailTitle!,
        subtitle: detailSubtitle ?? '',
        imageUrl: detailImageUrl,
        releaseDate:
            detailCatalogItem?.releaseDate ?? detailPlaylist?.releaseDate,
        songs: detailSongs,
        songsLoadingMore: detailSongsLoadingMore,
        songsCanLoadMore: detailSongsHasMore,
        onLoadMoreSongs: _loadMoreDetailSongs,
        artistMvs: detailArtistMvs,
        relatedItems: detailRelatedItems,
        similarArtists: detailSimilarArtists,
        relatedItemsLoadingMore: detailRelatedLoadingMore,
        relatedItemsCanLoadMore: detailRelatedHasMore,
        onLoadMoreRelatedItems: _loadMoreArtistAlbums,
        artistMvsLoadingMore: detailArtistMvsLoadingMore,
        artistMvsCanLoadMore: detailArtistMvsHasMore,
        onLoadMoreArtistMvs: _loadMoreArtistMvs,
        isLoading: detailLoading,
        onRefresh: _refreshCurrentDetail,
        currentSong: playerController.currentSong,
        isPlaying: playerController.isPlaying,
        selectedTab: detailSelectedTab,
        onTabChanged: (index) => setState(() => detailSelectedTab = index),
        storageKeyPrefix:
            detailStorageKeyPrefix ??
            detailIdentity ??
            '$detailKind:$detailTitle',
        openedFromArtist:
            detailKind == CollectionDetailKind.album &&
            detailHistory.isNotEmpty &&
            detailHistory.last.kind == CollectionDetailKind.artist,
        onBack: _popDetail,
        onOpenHeaderArtist:
            detailKind == CollectionDetailKind.album &&
                detailHeaderArtistName != null
            ? () => _openArtistByName(detailHeaderArtistName!)
            : null,
        onPlay: (song, queue) {
          _currentPlayingPlaylist = detailPlaylist;
          _playSong(song, queue);
        },
        onPlayAll: (songs) {
          _currentPlayingPlaylist = detailPlaylist;
          _playAllSongs(songs);
        },
        onLike: _toggleFavorite,
        onAddToPlaylist: _showAddToPlaylist,
        onRemoveFromPlaylist:
            detailPlaylist?.kind == MusicPlaylistKind.createdPlaylist
            ? _removeFromDetailPlaylist
            : null,
        onDeletePlaylist:
            detailPlaylist?.kind == MusicPlaylistKind.createdPlaylist &&
                detailPlaylist?.isDefault != true
            ? () => _confirmDeletePlaylist(detailPlaylist!)
            : null,
        onOpenArtist: _openArtistFromSong,
        onOpenAlbum: _openAlbumFromSong,
        onOpenCatalog: _openCatalog,
        collectionItem: collectionItem,
        isCollected: isCollected,
        onToggleCollection: collectionItem == null
            ? null
            : () => _toggleCatalogCollection(collectionItem),
        currentRank: detailRank,
        allRanks: recommendationController.allRanks,
        onSwitchRank: _switchRankDetail,
        contentEntranceOffset: _contentEntranceOffset,
      );
    }
    return switch (selectedIndex) {
      0 => LibraryPage(
        key: const ValueKey('shell-page-library'),
        controller: libraryController,
        recentSongs: playerController.recentSongs,
        currentSong: playerController.currentSong,
        isPlaying: playerController.isPlaying,
        onPlay: _playSong,
        onPlayAll: _playAllSongs,
        onLike: _toggleFavorite,
        onAddToPlaylist: _showAddToPlaylist,
        onOpenArtist: _openArtistFromSong,
        onOpenAlbum: _openAlbumFromSong,
        onOpenPlaylist: _openPlaylist,
        onOpenCatalog: _openCatalog,
        onLogin: _showLogin,
        onCreatePlaylist: _showCreatePlaylist,
        selectedTab: librarySelectedTab,
        onTabChanged: (index) => setState(() => librarySelectedTab = index),
        enableBilibiliFeature: _bilibiliSourceEnabled,
        onDeleteCloudSong: _handleDeleteCloudSong,
      ),
      1 => SearchPage(
        key: const ValueKey('shell-page-search'),
        controller: searchController,
        currentSong: playerController.currentSong,
        isPlaying: playerController.isPlaying,
        onPlay: _playSongFromSearch,
        onPlayAll: _playAllSongs,
        onLogin: _showLogin,
        onOpenCatalog: _openCatalog,
        onLike: _toggleFavorite,
        onAddToPlaylist: _showAddToPlaylist,
        onOpenArtist: _openArtistFromSong,
        onOpenAlbum: _openAlbumFromSong,
        isFavorite: libraryController.isFavorite,
        enableBilibiliFeature: _bilibiliSourceEnabled,
      ),
      2 => RecommendationPage(
        key: const ValueKey('shell-page-recommendation'),
        controller: recommendationController,
        currentSong: playerController.currentSong,
        onPlay: _playSong,
        onPlayFm: _playFmSong,
        onOpenDaily: _openDailyRecommendations,
        onOpenArtist: _openCatalog,
        onOpenRank: _openRankDetail,
      ),
      _ => SettingsPage(
        key: const ValueKey('shell-page-settings'),
        themeController: widget.themeController,
        updateController: updateController,
        playbackQualityController: playbackQualityController,
        onCheckUpdates: () => _checkForUpdates(),
        closeToTray: _closeToTray,
        onCloseToTrayChanged: _setCloseToTray,
        sidebarExpanded: _sidebarExpanded,
        onSidebarExpandedChanged: _setSidebarExpanded,
        preferCloudSource: _preferCloudSource,
        onPreferCloudSourceChanged: _setPreferCloudSource,
        bilibiliSourceEnabled: _bilibiliSourceEnabled,
        onBilibiliSourceEnabledChanged: _setBilibiliSourceEnabled,
        onEndpointChanged: () {
          _prewarmEpoch++;
          _catalogDetailCache.clear();
          _rankDetailCache.clear();
          libraryController.invalidateLoadedState();
          searchController.invalidateCachedResults();
          recommendationController.invalidateArtistDirectory();
          unawaited(libraryController.ensureLoaded(LibrarySection.songs));
        },
        onDeveloperModeChanged: _setDeveloperMode,
        onNotice: (message) => _showNotice(message),
      ),
    };
  }

  String get _vipTooltip {
    final auth = authController;
    if (auth == null || !auth.isLoggedIn) return '登录后自动领取每日 VIP';
    return switch (auth.vipClaimState) {
      VipClaimState.checking => '正在检查今日 VIP',
      VipClaimState.claimed => auth.vipClaimMessage ?? '今日 VIP 已领取',
      VipClaimState.failed => auth.vipClaimMessage ?? 'VIP 状态稍后重试',
      VipClaimState.idle => auth.vipClaimMessage ?? '今日 VIP 未领取',
    };
  }
}

class _MobileTopBar extends StatelessWidget {
  const _MobileTopBar({
    required this.isDark,
    required this.onToggleTheme,
    required this.loginLabel,
    required this.avatarUrl,
    required this.isLoggedIn,
    required this.onLogin,
  });

  final bool isDark;
  final VoidCallback onToggleTheme;
  final String loginLabel;
  final String avatarUrl;
  final bool isLoggedIn;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          InkWell(
            onTap: onToggleTheme,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Image.asset(
                  isDark
                      ? 'assets/images/app_icon_dark.webp'
                      : 'assets/images/app_icon_light.webp',
                  width: 32,
                  height: 32,
                  cacheWidth: 96,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '晴听音乐',
            style: AppTypography.style(
              16,
              800,
              color: AppColors.text,
              letterSpacing: 0.3,
            ),
          ),
          const Spacer(),
          InkWell(
            onTap: onLogin,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Container(
              padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
              decoration: BoxDecoration(
                color: AppGlass.surfaceSoft,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: AppGlass.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipOval(
                    child: Container(
                      width: 24,
                      height: 24,
                      color: AppColors.surfaceMuted,
                      child: (isLoggedIn && avatarUrl.trim().isNotEmpty)
                          ? Image.network(
                              avatarUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Icon(
                                Icons.person_rounded,
                                size: 15,
                                color: AppColors.muted,
                              ),
                            )
                          : Icon(
                              Icons.person_rounded,
                              size: 15,
                              color: AppColors.muted,
                            ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 92),
                    child: Text(
                      loginLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileMiniPlayer extends StatelessWidget {
  const _MobileMiniPlayer({
    required this.controller,
    this.onOpenNowPlaying,
    required this.onQueuePressed,
  });

  final PlayerController controller;
  final VoidCallback? onOpenNowPlaying;
  final VoidCallback onQueuePressed;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([controller, controller.progress]),
      builder: (context, _) {
        final song = controller.currentSong;
        final duration = controller.duration == Duration.zero && song != null
            ? song.duration
            : controller.duration;
        final ratio = duration.inMilliseconds > 0
            ? (controller.position.inMilliseconds / duration.inMilliseconds)
                  .clamp(0.0, 1.0)
            : 0.0;
        return Container(
          decoration: BoxDecoration(
            color: AppGlass.surfaceStrong,
            border: Border(top: BorderSide(color: AppGlass.border)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 2,
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 2,
                  backgroundColor: AppColors.divider.withValues(alpha: 0.45),
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              ),
              InkWell(
                onTap: onOpenNowPlaying,
                child: SizedBox(
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    child: Row(
                      children: [
                        AlbumArt(
                          size: 42,
                          emphasized: song != null,
                          imageUrl: song?.coverUrl,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song?.title ?? '未在播放',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.text,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                controller.errorText ??
                                    (controller.isPreparing
                                        ? '正在准备播放…'
                                        : (song?.artist ?? '选择一首歌开始聆听')),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: controller.errorText != null
                                      ? AppColors.danger
                                      : AppColors.muted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AppIconButton.ghost(
                          tooltip: controller.isPreparing
                              ? '正在准备'
                              : (controller.isPlaying ? '暂停' : '播放'),
                          icon: controller.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          onPressed: (song == null || controller.isPreparing)
                              ? null
                              : controller.togglePlay,
                          size: 40,
                          iconSize: 26,
                          iconColor: AppColors.primary,
                        ),
                        AppIconButton.ghost(
                          tooltip: '播放队列',
                          icon: Icons.queue_music_rounded,
                          onPressed: onQueuePressed,
                          size: 40,
                          iconSize: 22,
                          iconColor: AppColors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MobileBottomNav extends StatelessWidget {
  const _MobileBottomNav({
    required this.selectedIndex,
    required this.onChanged,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;

  static const _items = [
    (Icons.library_music_rounded, '我的音乐'),
    (Icons.search_rounded, '搜索'),
    (Icons.auto_awesome_rounded, '推荐'),
    (Icons.settings_rounded, '设置'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppGlass.surfaceStrong,
        border: Border(
          top: BorderSide(color: AppColors.divider.withValues(alpha: 0.45)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onChanged(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _items[i].$1,
                          size: 22,
                          color: selectedIndex == i
                              ? AppColors.primary
                              : AppColors.muted,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _items[i].$2,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: selectedIndex == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selectedIndex == i
                                ? AppColors.primary
                                : AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreatePlaylistDialog extends StatelessWidget {
  const _CreatePlaylistDialog({
    required this.controller,
    required this.isPrivate,
    required this.onPrivacyChanged,
    required this.onCancel,
    required this.onCreate,
  });

  final TextEditingController controller;
  final bool isPrivate;
  final ValueChanged<bool> onPrivacyChanged;
  final VoidCallback onCancel;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => AppDialog(
    icon: Icons.playlist_add_rounded,
    title: '新建歌单',
    subtitle: '给这组音乐一个名字',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppDialogTextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          hintText: '输入歌单名称',
          onSubmitted: (_) => onCreate(),
        ),
        const SizedBox(height: 12),
        AppDialogSwitchTile(
          icon: isPrivate ? Icons.lock_rounded : Icons.public_rounded,
          title: '设为私密歌单',
          subtitle: isPrivate ? '仅自己可见' : '公开歌单',
          value: isPrivate,
          onChanged: onPrivacyChanged,
        ),
      ],
    ),
    actions: [
      AppDialogButton.ghost(label: '取消', onPressed: onCancel),
      const SizedBox(width: 8),
      AppDialogButton.primary(label: '创建', onPressed: onCreate),
    ],
  );
}

class _RemoveSongFromPlaylistDialog extends StatelessWidget {
  const _RemoveSongFromPlaylistDialog({
    required this.songTitle,
    required this.playlistName,
    required this.onCancel,
    required this.onRemove,
  });

  final String songTitle;
  final String playlistName;
  final VoidCallback onCancel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => AppConfirmDialog(
    icon: Icons.delete_outline_rounded,
    isDanger: true,
    title: '从歌单移除',
    content: '确定要将“$songTitle”从歌单“$playlistName”中移除吗？',
    cancelLabel: '取消',
    confirmLabel: '确认移除',
    onCancel: onCancel,
    onConfirm: onRemove,
  );
}

class _DeletePlaylistDialog extends StatelessWidget {
  const _DeletePlaylistDialog({
    required this.playlistName,
    required this.onCancel,
    required this.onDelete,
  });

  final String playlistName;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => AppConfirmDialog(
    icon: Icons.delete_forever_rounded,
    isDanger: true,
    title: '删除歌单',
    content: '“$playlistName”将从你的音乐库移除，此操作无法恢复',
    cancelLabel: '取消',
    confirmLabel: '确认删除',
    onCancel: onCancel,
    onConfirm: onDelete,
  );
}

String? _navigableArtistName(String value) {
  final cleaned = value
      .replaceAll(RegExp(r'^[\s/\\|,，、]+|[\s/\\|,，、]+$'), '')
      .trim();
  if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(cleaned)) return null;
  final lower = cleaned.toLowerCase();
  if (lower == '未知歌手' ||
      lower == 'unknown' ||
      lower == 'unknown artist' ||
      lower == 'null' ||
      cleaned == '群星') {
    return null;
  }
  return cleaned;
}

bool _isSameArtistName(String a, String b) {
  final cleanA = a
      .replaceAll(RegExp(r'[\s/\\|,，、·\-_()（）]+'), '')
      .trim()
      .toLowerCase();
  final cleanB = b
      .replaceAll(RegExp(r'[\s/\\|,，、·\-_()（）]+'), '')
      .trim()
      .toLowerCase();
  return cleanA.isNotEmpty && cleanA == cleanB;
}

String _lyricCacheKey(Song song) {
  final hash = song.hash?.trim();
  if (hash != null && hash.isNotEmpty) return 'hash:$hash';
  return 'id:${song.id}';
}

class _DetailSnapshot {
  const _DetailSnapshot({
    required this.identity,
    required this.title,
    required this.subtitle,
    required this.headerArtistName,
    required this.imageUrl,
    required this.songs,
    this.songsPage = 1,
    this.songsHasMore = false,
    this.songsLoadingMore = false,
    required this.artistMvs,
    required this.relatedItems,
    required this.similarArtists,
    required this.relatedPage,
    required this.relatedHasMore,
    required this.relatedLoadingMore,
    required this.artistMvsPage,
    required this.artistMvsHasMore,
    required this.artistMvsLoadingMore,
    required this.isLoading,
    required this.kind,
    required this.playlist,
    required this.catalogItem,
    this.rank,
    required this.storageKeyPrefix,
    required this.selectedTab,
  });

  final String? identity;
  final String title;
  final String? subtitle;
  final String? headerArtistName;
  final String? imageUrl;
  final List<Song> songs;
  final int songsPage;
  final bool songsHasMore;
  final bool songsLoadingMore;
  final List<Song> artistMvs;
  final List<SearchCatalogItem> relatedItems;
  final List<SearchCatalogItem> similarArtists;
  final int relatedPage;
  final bool relatedHasMore;
  final bool relatedLoadingMore;
  final int artistMvsPage;
  final bool artistMvsHasMore;
  final bool artistMvsLoadingMore;
  final bool isLoading;
  final CollectionDetailKind kind;
  final MusicPlaylist? playlist;
  final SearchCatalogItem? catalogItem;
  final RankChartItem? rank;
  final String? storageKeyPrefix;
  final int selectedTab;
}

class _CachedCatalogDetail {
  const _CachedCatalogDetail({
    required this.item,
    required this.imageUrl,
    required this.songs,
    this.songsPage = 1,
    this.songsHasMore = false,
    this.artistMvs = const [],
    this.relatedItems = const [],
    this.similarArtists = const [],
    this.relatedHasMore = false,
    this.artistMvsHasMore = false,
  });

  final SearchCatalogItem item;
  final String? imageUrl;
  final List<Song> songs;
  final int songsPage;
  final bool songsHasMore;
  final List<Song> artistMvs;
  final List<SearchCatalogItem> relatedItems;
  final List<SearchCatalogItem> similarArtists;
  final bool relatedHasMore;
  final bool artistMvsHasMore;
}
