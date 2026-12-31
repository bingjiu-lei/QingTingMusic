import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/controllers/music_library_controller.dart';
import 'package:qing_ting_music/controllers/player_controller.dart';
import 'package:qing_ting_music/data/demo_music_repository.dart';
import 'package:qing_ting_music/models/music_playlist.dart';
import 'package:qing_ting_music/models/song.dart';
import 'package:qing_ting_music/services/audio_player_service.dart';
import 'package:qing_ting_music/services/kugou_api_client.dart';
import 'package:qing_ting_music/services/playback_state_service.dart';

void main() {
  test('automatically advances when playback completes', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final songs = [_song('one'), _song('two')];

    await controller.playSong(songs.first, fromQueue: songs);
    await Future<void>.delayed(const Duration(milliseconds: 750));
    audio.finish(songs.first.duration);
    audio.complete();
    await Future<void>.delayed(const Duration(milliseconds: 180));

    expect(controller.currentSong?.id, 'two');
    expect(audio.opened.map((song) => song.id), ['one', 'two']);

    controller.dispose();
  });

  test(
    'advances on completion even when final position is not emitted',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(audioService: audio);
      final songs = [_song('one'), _song('two')];

      await controller.playSong(songs.first, fromQueue: songs);
      await Future<void>.delayed(const Duration(milliseconds: 850));
      audio.complete();
      await Future<void>.delayed(const Duration(milliseconds: 180));

      expect(controller.currentSong?.id, 'two');
      expect(audio.opened.map((song) => song.id), ['one', 'two']);

      controller.dispose();
    },
  );

  test('advances on completion when metadata duration is zero', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final songs = [
      _song('unknown-duration').copyWith(duration: Duration.zero),
      _song('next'),
    ];

    await controller.playSong(songs.first, fromQueue: songs);
    await Future<void>.delayed(const Duration(milliseconds: 750));
    audio.complete();
    await Future<void>.delayed(const Duration(milliseconds: 180));

    expect(controller.currentSong?.id, 'next');
    expect(audio.opened.map((song) => song.id), ['unknown-duration', 'next']);

    controller.dispose();
  });

  test('automatic advance skips an unplayable queue item', () async {
    final audio = _FakeAudioPlayerService();
    final songs = [_song('one'), _song('blocked'), _song('three')];
    final controller = PlayerController(
      audioService: audio,
      resolveSong: (song) async {
        if (song.id == 'blocked') {
          throw const KugouApiException('该歌曲无版权或需付费');
        }
        return song;
      },
    );

    await controller.playSong(songs.first, fromQueue: songs);
    await Future<void>.delayed(const Duration(milliseconds: 750));
    audio.complete();
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    expect(controller.currentSong?.id, 'three');
    expect(audio.opened.map((song) => song.id), ['one', 'three']);

    controller.dispose();
  });

  test('seeking after completion reopens and resumes the song', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final song = _song('one');

    await controller.playSong(song);
    audio.markCompleted();
    await controller.seek(const Duration(minutes: 1));

    expect(audio.opened.map((item) => item.id), ['one', 'one']);
    expect(audio.seekRequests, contains(const Duration(minutes: 1)));

    controller.dispose();
  });

  test(
    'advances when playback stalls near the end without completion',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(audioService: audio);
      final songs = [_song('one'), _song('two')];

      await controller.playSong(songs.first, fromQueue: songs);
      await Future<void>.delayed(const Duration(milliseconds: 850));
      audio.seekTo(songs.first.duration - const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 1900));

      expect(controller.currentSong?.id, 'two');
      expect(audio.opened.map((song) => song.id), ['one', 'two']);

      controller.dispose();
    },
  );

  test('stops at the end in sequence mode', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final songs = [_song('one'), _song('two')];

    await controller.playSong(songs.last, fromQueue: songs);
    await Future<void>.delayed(const Duration(milliseconds: 750));
    audio.finish(songs.last.duration);
    audio.complete();
    await Future<void>.delayed(const Duration(milliseconds: 180));

    expect(controller.currentSong?.id, 'two');
    expect(controller.isPlaying, isFalse);
    expect(audio.opened.map((song) => song.id), ['two']);

    controller.dispose();
  });

  test('replays current song in repeat one mode', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final songs = [_song('one'), _song('two')];

    controller
      ..cyclePlaybackMode()
      ..cyclePlaybackMode();
    await controller.playSong(songs.first, fromQueue: songs);
    await Future<void>.delayed(const Duration(milliseconds: 750));
    audio.finish(songs.first.duration);
    audio.complete();
    await Future<void>.delayed(const Duration(milliseconds: 180));

    expect(controller.playbackMode, PlaybackMode.repeatOne);
    expect(controller.currentSong?.id, 'one');
    expect(audio.opened.map((song) => song.id), ['one', 'one']);

    controller.dispose();
  });

  test('shuffle playback returns along the actual listening path', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final songs = [_song('one'), _song('two'), _song('three')];

    controller
      ..cyclePlaybackMode()
      ..cyclePlaybackMode()
      ..cyclePlaybackMode();
    await controller.playSong(songs.first, fromQueue: songs);
    await controller.playNext();
    final secondId = controller.currentSong!.id;
    await controller.playNext();
    final thirdId = controller.currentSong!.id;

    expect(controller.playbackMode, PlaybackMode.shuffle);
    expect(secondId, isNot('one'));
    expect(thirdId, isNot(secondId));

    await controller.playPrevious();
    expect(controller.currentSong?.id, secondId);
    await controller.playPrevious();
    expect(controller.currentSong?.id, 'one');
    await controller.playNext();
    expect(controller.currentSong?.id, secondId);

    controller.dispose();
  });

  test('ignores a stale completion event while a song is starting', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);
    final songs = [_song('one'), _song('two')];

    await controller.playSong(songs.first, fromQueue: songs);
    audio.complete();
    await Future<void>.delayed(const Duration(milliseconds: 180));

    expect(controller.currentSong?.id, 'one');
    expect(audio.opened.map((song) => song.id), ['one']);

    controller.dispose();
  });

  test(
    'ignores a stale completion event even when stale position is at the end',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(audioService: audio);
      final songs = [_song('one'), _song('two'), _song('three')];

      await controller.playSong(songs[1], fromQueue: songs);
      audio.finish(songs[1].duration);
      audio.complete();
      await Future<void>.delayed(const Duration(milliseconds: 180));

      expect(controller.currentSong?.id, 'two');
      expect(audio.opened.map((song) => song.id), ['two']);

      controller.dispose();
    },
  );

  test('latest rapid play request wins over a stale resolver', () async {
    final audio = _FakeAudioPlayerService();
    final resolveFirst = Completer<void>();
    final songs = [_song('one'), _song('two')];
    final controller = PlayerController(
      audioService: audio,
      resolveSong: (song) async {
        if (song.id == 'one') await resolveFirst.future;
        return song;
      },
    );

    final first = controller.playSong(songs.first, fromQueue: songs);
    await Future<void>.delayed(Duration.zero);
    final second = controller.playSong(songs.last, fromQueue: songs);
    await second;

    resolveFirst.complete();
    await first;

    expect(controller.currentSong?.id, 'two');
    expect(audio.opened.map((song) => song.id), ['two']);
    controller.dispose();
  });

  test(
    'refreshes the current source without waiting for the next song',
    () async {
      final audio = _FakeAudioPlayerService();
      var resolveCount = 0;
      final controller = PlayerController(
        audioService: audio,
        resolveSong: (song) async {
          resolveCount++;
          return song.copyWith(
            audioUrl: 'https://example.com/$resolveCount.mp3',
            playbackQuality: resolveCount == 1 ? '128' : '320',
          );
        },
      );
      final source = _song('one').copyWith(audioUrl: '');

      await controller.playSong(source);
      await controller.refreshCurrentSong();

      expect(resolveCount, 2);
      expect(audio.opened.map((song) => song.audioUrl), [
        'https://example.com/1.mp3',
        'https://example.com/2.mp3',
      ]);
      expect(controller.currentSong?.playbackQuality, '320');

      controller.dispose();
    },
  );

  test('shuffle previous keeps the path across rapid next requests', () async {
    final audio = _FakeAudioPlayerService();
    final songs = [_song('one'), _song('two'), _song('three')];
    final delayedNext = Completer<void>();
    var delayNext = false;
    final controller = PlayerController(
      audioService: audio,
      resolveSong: (song) async {
        if (delayNext) {
          delayNext = false;
          await delayedNext.future;
        }
        return song;
      },
    );
    controller
      ..cyclePlaybackMode()
      ..cyclePlaybackMode()
      ..cyclePlaybackMode();
    await controller.playSong(songs.first, fromQueue: songs);
    delayNext = true;

    final firstNext = controller.playNext();
    await Future<void>.delayed(Duration.zero);
    final firstTargetId = controller.currentSong?.id;
    final secondNext = controller.playNext();
    await secondNext;
    final secondTargetId = controller.currentSong?.id;
    delayedNext.complete();
    await firstNext;

    expect(firstTargetId, isNotNull);
    expect(secondTargetId, isNotNull);
    expect(secondTargetId, isNot(firstTargetId));
    await controller.playPrevious();
    expect(controller.currentSong?.id, firstTargetId);
    await controller.playPrevious();
    expect(controller.currentSong?.id, 'one');
    controller.dispose();
  });

  test(
    'keeps the playing song visible when the next song cannot resolve',
    () async {
      final audio = _FakeAudioPlayerService();
      final songs = [_song('one'), _song('blocked')];
      final controller = PlayerController(
        audioService: audio,
        resolveSong: (song) async {
          if (song.id == 'blocked') {
            throw const KugouApiException('暂时无法获取这首歌的播放地址');
          }
          return song;
        },
      );

      await controller.playSong(songs.first, fromQueue: songs);
      audio.seekTo(const Duration(seconds: 42));
      await Future<void>.delayed(Duration.zero);
      await controller.playSong(songs.last, fromQueue: songs);

      expect(controller.currentSong?.id, 'one');
      expect(controller.isPlaying, isTrue);
      expect(controller.position, const Duration(seconds: 42));
      expect(controller.errorText, contains('blocked'));
      expect(audio.opened.map((song) => song.id), ['one']);

      controller.dispose();
    },
  );

  test('library collections are exposed newest first', () {
    final controller = MusicLibraryController(DemoMusicRepository())
      ..favorites = [_song('old'), _song('new')]
      ..playlists = [
        _playlist('created-old', kind: MusicPlaylistKind.createdPlaylist),
        _playlist('created-new', kind: MusicPlaylistKind.createdPlaylist),
        _playlist('collected-old', kind: MusicPlaylistKind.collectedPlaylist),
        _playlist('collected-new', kind: MusicPlaylistKind.collectedPlaylist),
      ]
      ..albums = [_playlist('old'), _playlist('new')]
      ..cloudSongs = [_song('old'), _song('new')];

    expect(controller.sortedFavorites.map((item) => item.id), ['new', 'old']);
    expect(controller.createdPlaylists.map((item) => item.id), [
      'created-new',
      'created-old',
    ]);
    expect(controller.collectedPlaylists.map((item) => item.id), [
      'collected-new',
      'collected-old',
    ]);
    expect(controller.sortedAlbums.map((item) => item.id), ['new', 'old']);
    expect(controller.sortedCloudSongs.map((item) => item.id), ['new', 'old']);
  });

  test(
    'shows a temporary notice when playback uses a cloud replacement',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(
        audioService: audio,
        resolveSong: (song) async => song.copyWith(playbackNotice: '已切换云盘版本'),
      );

      await controller.playSong(_song('cloud-match'));

      expect(controller.playbackNotice, '已切换云盘版本');
      expect(audio.opened.single.id, 'cloud-match');

      controller.dispose();
    },
  );

  test('saves playback state while position keeps changing', () async {
    final audio = _FakeAudioPlayerService();
    final state = _FakePlaybackStateService();
    final controller = PlayerController(
      audioService: audio,
      playbackStateService: state,
    );

    await controller.playSong(_song('one'));
    audio.seekTo(const Duration(seconds: 10));
    audio.seekTo(const Duration(seconds: 11));
    audio.seekTo(const Duration(seconds: 12));
    await Future<void>.delayed(const Duration(milliseconds: 2300));

    expect(state.saved, isNotEmpty);
    expect(state.saved.last.currentSong?.id, 'one');
    expect(state.saved.last.position, const Duration(seconds: 12));

    controller.dispose();
  });

  test('position ticks update progress without notifying listeners', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);

    await controller.playSong(_song('one'));
    await Future<void>.delayed(Duration.zero);
    var notifications = 0;
    controller.addListener(() => notifications++);
    audio.seekTo(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);

    expect(controller.position, const Duration(seconds: 5));
    expect(controller.progress.value.position, const Duration(seconds: 5));
    expect(notifications, 0);

    controller.dispose();
  });

  test('clamps playback speed and reapplies it after opening a song', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);

    await controller.setPlaybackSpeed(3.0);
    expect(controller.playbackSpeed, 2.0);
    await controller.setPlaybackSpeed(0.1);
    expect(controller.playbackSpeed, 0.5);
    expect(audio.speedRequests, [2.0, 0.5]);

    await controller.playSong(_song('one'));
    expect(audio.speedRequests, [2.0, 0.5, 0.5]);

    controller.dispose();
  });

  test('does not record a song into recents when opening fails', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);

    await controller.playSong(_song('one'));
    audio.openError = const KugouApiException('该歌曲无版权或需付费');
    final played = await controller.playSong(_song('blocked'));

    expect(played, isFalse);
    expect(controller.recentSongs.map((song) => song.id), ['one']);

    controller.dispose();
  });

  test('hides technical playback notices by default', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(audioService: audio);

    audio.showTechnicalNotice('已使用本地缓存');
    await Future<void>.delayed(Duration.zero);

    expect(controller.playbackNotice, isNull);

    controller.dispose();
  });

  test('keeps fetched climax segments after the audio source opens', () async {
    final audio = _SlowOpenAudioPlayerService();
    final controller = PlayerController(
      audioService: audio,
      repository: _ClimaxDemoRepository(),
    );
    const song = Song(
      id: 'one',
      title: 'one',
      artist: 'artist',
      album: 'album',
      duration: Duration(minutes: 3),
      audioUrl: 'https://example.com/one.mp3',
      hash: 'hash-one',
    );

    final playing = controller.playSong(song);
    await Future<void>.delayed(Duration.zero);
    expect(controller.currentSong?.climaxSegments, hasLength(1));

    audio.completeOpen();
    await playing;

    expect(controller.currentSong?.climaxSegments, hasLength(1));
    controller.dispose();
  });

  test('shows technical playback notices in developer mode', () async {
    final audio = _FakeAudioPlayerService();
    final controller = PlayerController(
      audioService: audio,
      showTechnicalPlaybackNotices: true,
    );

    audio.showTechnicalNotice('已使用本地缓存');
    await Future<void>.delayed(Duration.zero);

    expect(controller.playbackNotice, '已使用本地缓存');

    controller.dispose();
  });

  test('matches cloud songs with catalog hash against playlist songs', () {
    final libraryController = MusicLibraryController(DemoMusicRepository());

    // Scenario from user:
    // Cloud song with user upload hash and standard catalog hash
    const cloudSong = Song(
      id: 'cloud-file-hash-1',
      hash: 'cloud-file-hash-1',
      catalogHash: 'std-catalog-hash-1',
      title: '퇴사할게여 (Narr. 기안84)',
      artist: '田小娟 / 기안84',
      album: 'album',
      duration: Duration(seconds: 211),
      audioUrl: '',
      isCloud: true,
      cloudAudioId: 1001,
      albumAudioId: 2002,
    );

    // Playlist song with standard catalog hash
    const playlistSong = Song(
      id: 'std-catalog-hash-1',
      hash: 'std-catalog-hash-1',
      title: '퇴사할게여 (Narr. 기안84)',
      artist: '田小娟 / 기안84',
      album: 'album',
      duration: Duration(seconds: 211),
      audioUrl: '',
      isCloud: false,
      albumAudioId: 2002,
    );

    expect(libraryController.sameSong(cloudSong, playlistSong), isTrue);
    expect(libraryController.sameSong(playlistSong, cloudSong), isTrue);

    // Unmatched cloud song where only hash matches
    const unmatchedCloudSong = Song(
      id: 'unmatched-hash-9',
      hash: 'unmatched-hash-9',
      title: 'bangbang改编版',
      artist: 'IVE',
      album: 'album',
      duration: Duration(seconds: 158),
      audioUrl: '',
      isCloud: true,
    );
    const unmatchedPlaylistSong = Song(
      id: 'unmatched-hash-9',
      hash: 'unmatched-hash-9',
      title: 'bangbang改编版',
      artist: 'IVE',
      album: 'album',
      duration: Duration(seconds: 158),
      audioUrl: '',
      isCloud: false,
    );

    expect(
      libraryController.sameSong(unmatchedCloudSong, unmatchedPlaylistSong),
      isTrue,
    );

    // Different song should not match
    const differentSong = Song(
      id: 'diff-hash',
      hash: 'diff-hash',
      title: '九月九的酒',
      artist: '卓依婷',
      album: 'album',
      duration: Duration(seconds: 266),
      audioUrl: '',
    );
    expect(libraryController.sameSong(cloudSong, differentSong), isFalse);

    libraryController.dispose();
  });

  test(
    'player controller updates favorite state across cloud and catalog songs',
    () {
      final controller = PlayerController(
        audioService: _FakeAudioPlayerService(),
      );

      const catalogSong = Song(
        id: 'std-catalog-hash-1',
        hash: 'std-catalog-hash-1',
        title: '퇴사할게여 (Narr. 기안84)',
        artist: '田小娟 / 기안84',
        album: 'album',
        duration: Duration(seconds: 211),
        audioUrl: '',
      );

      const cloudSong = Song(
        id: 'cloud-file-hash-1',
        hash: 'cloud-file-hash-1',
        catalogHash: 'std-catalog-hash-1',
        title: '퇴사할게여 (Narr. 기안84)',
        artist: '田小娟 / 기안84',
        album: 'album',
        duration: Duration(seconds: 211),
        audioUrl: '',
        isCloud: true,
      );

      controller.queue = [catalogSong];
      controller.updateSongFavorite(cloudSong, true);

      expect(controller.queue.first.liked, isTrue);

      controller.dispose();
    },
  );

  test(
    'insertAndPlaySong inserts song after current song and preserves queue',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(audioService: audio);
      final songs = [_song('one'), _song('two'), _song('three')];

      await controller.playSong(songs[0], fromQueue: songs);
      expect(controller.currentSong?.id, 'one');
      expect(controller.queue.map((s) => s.id).toList(), [
        'one',
        'two',
        'three',
      ]);

      // Now insert and play a searched song
      final searched = _song('searched');
      await controller.insertAndPlaySong(searched);

      expect(controller.currentSong?.id, 'searched');
      expect(controller.queue.map((s) => s.id).toList(), [
        'one',
        'searched',
        'two',
        'three',
      ]);

      // When advancing, it naturally plays 'two', then 'three'
      await controller.playNext();
      expect(controller.currentSong?.id, 'two');

      await controller.playNext();
      expect(controller.currentSong?.id, 'three');

      controller.dispose();
    },
  );

  test(
    'insertAndPlaySong when song is already in queue jumps to it without duplicating',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(audioService: audio);
      final songs = [_song('one'), _song('two'), _song('three')];

      await controller.playSong(songs[0], fromQueue: songs);

      // Call insertAndPlaySong for 'three'
      await controller.insertAndPlaySong(songs[2]);

      expect(controller.currentSong?.id, 'three');
      expect(controller.queue.map((s) => s.id).toList(), [
        'one',
        'two',
        'three',
      ]);

      controller.dispose();
    },
  );

  test(
    'insertAndPlaySong with empty queue initializes queue with the song',
    () async {
      final audio = _FakeAudioPlayerService();
      final controller = PlayerController(audioService: audio);

      await controller.insertAndPlaySong(_song('first'));

      expect(controller.currentSong?.id, 'first');
      expect(controller.queue.map((s) => s.id).toList(), ['first']);

      controller.dispose();
    },
  );

  test('plays local cached audio without calling resolveSong', () async {
    final audio = _FakeAudioPlayerService()
      ..cachedResult = (
        file: File('dummy.mp3'),
        quality: '320',
        isSpecialSource: false,
      );
    var resolveCalls = 0;
    final controller = PlayerController(
      audioService: audio,
      resolveSong: (song) async {
        resolveCalls++;
        throw TimeoutException('network stalled');
      },
    );
    final song = _song('cached-one').copyWith(audioUrl: '');

    final ok = await controller.playSong(song);

    expect(ok, isTrue);
    expect(resolveCalls, 0);
    expect(audio.cachedOpened.map((s) => s.id), ['cached-one']);
    expect(audio.cachedOpened.first.playbackQuality, '320');
    expect(audio.opened, isEmpty);
    expect(controller.currentSong?.id, 'cached-one');
    expect(controller.isPlaying, isTrue);
    expect(controller.isPreparing, isFalse);
    expect(controller.bufferedPosition, controller.duration);

    controller.dispose();
  });

  test('refreshCurrentSong bypasses local cache and resolves online', () async {
    final audio = _FakeAudioPlayerService()
      ..cachedResult = (
        file: File('dummy.mp3'),
        quality: '128',
        isSpecialSource: false,
      );
    var resolveCalls = 0;
    final controller = PlayerController(
      audioService: audio,
      resolveSong: (song) async {
        resolveCalls++;
        return song.copyWith(
          audioUrl: 'https://example.com/${song.id}-hq.mp3',
          playbackQuality: '320',
        );
      },
    );
    final song = _song('refresh-one').copyWith(audioUrl: '');

    // First play uses local cache.
    expect(await controller.playSong(song), isTrue);
    expect(resolveCalls, 0);

    // Explicit refresh (e.g. quality/source switch) must re-resolve online.
    expect(await controller.refreshCurrentSong(), isTrue);
    expect(resolveCalls, 1);
    expect(audio.opened.map((s) => s.playbackQuality), ['320']);

    controller.dispose();
  });

  test('falls back to resolveSong when openCached fails', () async {
    final audio = _FakeAudioPlayerService()
      ..cachedResult = (
        file: File('broken.mp3'),
        quality: '320',
        isSpecialSource: false,
      )
      ..openCachedResult = false;
    var resolveCalls = 0;
    final controller = PlayerController(
      audioService: audio,
      resolveSong: (song) async {
        resolveCalls++;
        return song.copyWith(audioUrl: 'https://example.com/${song.id}.mp3');
      },
    );
    final song = _song('fallback-one').copyWith(audioUrl: '');

    final ok = await controller.playSong(song);

    expect(ok, isTrue);
    expect(resolveCalls, 1);
    expect(audio.opened.map((s) => s.id), ['fallback-one']);

    controller.dispose();
  });

  test(
    'pausing and resuming cached audio does not reopen the source',
    () async {
      final audio = _FakeAudioPlayerService()
        ..cachedResult = (
          file: File('dummy.mp3'),
          quality: '320',
          isSpecialSource: false,
        );
      var resolveCalls = 0;
      final controller = PlayerController(
        audioService: audio,
        resolveSong: (song) async {
          resolveCalls++;
          return song.copyWith(audioUrl: 'https://example.com/${song.id}.mp3');
        },
      );
      final song = _song('cached-resume').copyWith(audioUrl: '');

      expect(await controller.playSong(song), isTrue);
      expect(audio.cachedOpened, hasLength(1));
      expect(resolveCalls, 0);

      await controller.togglePlay();
      await Future<void>.delayed(Duration.zero);
      expect(controller.isPlaying, isFalse);

      await controller.togglePlay();
      await Future<void>.delayed(Duration.zero);
      expect(audio.playRequests, 1);
      expect(audio.pauseRequests, 1);
      expect(audio.cachedOpened, hasLength(1));
      expect(resolveCalls, 0);

      controller.dispose();
    },
  );

  test(
    'preserves isSpecialSource and cloud upload eligibility when replaying cached song',
    () async {
      final audio = _FakeAudioPlayerService()
        ..cachedResult = (
          file: File('dummy.mp3'),
          quality: '320',
          isSpecialSource: false,
        );
      final controller = PlayerController(
        audioService: audio,
        resolveSong: (song) async => song.copyWith(
          audioUrl: 'https://example.com/special.mp3',
          isSpecialSource: true,
        ),
      );

      final rawSong = _song(
        'special-cached',
      ).copyWith(audioUrl: '', isSpecialSource: false);
      final otherSong = _song('other');

      // First play records the song as special source in recentSongs.
      await controller.playSong(
        rawSong,
        fromQueue: [rawSong, otherSong],
        bypassLocalCache: true,
      );
      expect(controller.currentSong?.isSpecialSource, isTrue);
      expect(controller.currentSong?.isEligibleForCloudUpload, isTrue);

      // Switch away to another song, then replay raw entry hitting local cache.
      await controller.playSong(otherSong, fromQueue: [rawSong, otherSong]);
      await controller.playSong(rawSong, fromQueue: [rawSong, otherSong]);

      expect(audio.cachedOpened, hasLength(1));
      expect(controller.currentSong?.audioUrl, isEmpty);
      expect(controller.currentSong?.isSpecialSource, isTrue);
      expect(controller.currentSong?.isEligibleForCloudUpload, isTrue);

      controller.dispose();
    },
  );

  test(
    'restores isSpecialSource from cached file tag when queue and recents are empty',
    () async {
      final audio = _FakeAudioPlayerService()
        ..cachedResult = (
          file: File('v3_special_320_special.mp3'),
          quality: '320',
          isSpecialSource: true,
        );
      final controller = PlayerController(audioService: audio);
      final rawSong = _song(
        'special-only-cache',
      ).copyWith(audioUrl: '', isSpecialSource: false);

      final ok = await controller.playSong(rawSong);

      expect(ok, isTrue);
      expect(controller.currentSong?.isSpecialSource, isTrue);
      expect(controller.currentSong?.isEligibleForCloudUpload, isTrue);

      controller.dispose();
    },
  );
}

Song _song(String id) => Song(
  id: id,
  title: id,
  artist: 'artist',
  album: 'album',
  duration: const Duration(minutes: 3),
  audioUrl: 'https://example.com/$id.mp3',
);

MusicPlaylist _playlist(
  String id, {
  MusicPlaylistKind kind = MusicPlaylistKind.createdPlaylist,
}) => MusicPlaylist(id: id, listId: id, name: id, songCount: 1, kind: kind);

class _FakeAudioPlayerService extends AudioPlayerService {
  _FakeAudioPlayerService() : super(enabled: false);

  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _technicalNotices = StreamController<String>.broadcast();
  final List<Song> opened = [];
  final List<Song> cachedOpened = [];
  final List<Duration> seekRequests = [];
  final List<double> speedRequests = [];
  ({File file, String quality, bool isSpecialSource})? cachedResult;
  bool openCachedResult = true;
  bool _playingLocalCache = false;
  int playRequests = 0;
  int pauseRequests = 0;
  Object? openError;
  bool _completedState = false;

  @override
  bool get isEnabled => true;

  @override
  bool get isPlayingLocalCache => _playingLocalCache;

  @override
  bool get isCompleted => _completedState;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<void> get completedStream => _completed.stream;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<String> get technicalNoticeStream => _technicalNotices.stream;

  @override
  Future<({File file, String quality, bool isSpecialSource})?> findCachedAudio(
    Song song, {
    String? preferredQuality,
  }) async => cachedResult;

  @override
  Future<bool> openCached(
    Song song,
    File cacheFile, {
    Future<Song> Function()? fallbackResolve,
  }) async {
    if (!openCachedResult) return false;
    _completedState = false;
    _playingLocalCache = true;
    cachedOpened.add(song);
    _playing.add(true);
    return true;
  }

  @override
  Future<void> open(Song song) async {
    final error = openError;
    if (error != null) {
      openError = null;
      throw error;
    }
    _completedState = false;
    _playingLocalCache = false;
    opened.add(song);
    _playing.add(true);
  }

  @override
  Future<void> play() async {
    playRequests++;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    pauseRequests++;
    _playing.add(false);
  }

  @override
  Future<void> setSpeed(double speed) async {
    speedRequests.add(speed);
  }

  void complete() {
    _completedState = true;
    _playing.add(false);
    _completed.add(null);
  }

  void markCompleted() {
    _completedState = true;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    seekRequests.add(position);
    _position.add(position);
  }

  void finish(Duration duration) => _position.add(duration);

  void seekTo(Duration position) => _position.add(position);

  void showTechnicalNotice(String message) => _technicalNotices.add(message);

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _completed.close();
    await _position.close();
    await _technicalNotices.close();
    await super.dispose();
  }
}

class _FakePlaybackStateService extends PlaybackStateService {
  final saved = <PlaybackSnapshot>[];

  @override
  Future<PlaybackSnapshot?> load() async => null;

  @override
  Future<void> save(PlaybackSnapshot snapshot) async {
    saved.add(snapshot);
  }

  @override
  Future<void> clear() async {}
}

class _ClimaxDemoRepository extends DemoMusicRepository {
  @override
  Future<List<SongClimaxSegment>> getSongClimax(String hash) async => const [
    SongClimaxSegment(start: Duration(seconds: 42), end: Duration(seconds: 58)),
  ];
}

class _SlowOpenAudioPlayerService extends _FakeAudioPlayerService {
  final _openGate = Completer<void>();

  @override
  Future<void> open(Song song) async {
    await _openGate.future;
    await super.open(song);
  }

  void completeOpen() => _openGate.complete();
}
