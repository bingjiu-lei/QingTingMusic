import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:qing_ting_music/controllers/recommendation_controller.dart';
import 'package:qing_ting_music/data/demo_music_repository.dart';
import 'package:qing_ting_music/models/personal_fm_batch.dart';
import 'package:qing_ting_music/models/song.dart';

void main() {
  test(
    'initial startFm sends login and stores mark_list, sync_point, and cur_mark',
    () async {
      final first = _song('s1', hash: 'HASH_1');
      final second = _song('s2', hash: 'HASH_2');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(
          songs: [first, second],
          markList: 'mark-1',
          syncPoint: 12345,
          curMarks: {'hash_1': 'cm-1', 'hash_2': 'cm-2'},
        ),
        PersonalFmBatch(
          songs: [
            first,
            _song('s3', hash: 'HASH_3'),
          ],
          markList: 'mark-2',
          syncPoint: 23456,
          curMarks: {'hash_3': 'cm-3'},
        ),
      ]);
      final controller = RecommendationController(repository);

      final played = await controller.startFm();
      expect(played?.id, first.id);
      expect(repository.requests.first.action, 'login');
      expect(repository.requests.first.newSyncPoint, isNull);
      expect(repository.requests.first.markList, isNull);

      final restarted = await controller.restartFm();
      expect(restarted?.id, 's3');
      expect(repository.requests[1].action, 'login');
      expect(repository.requests[1].newSyncPoint, 12345);
      expect(repository.requests[1].markList, 'mark-1');
    },
  );

  test(
    'syncFmPlayback forwards previous playback context and deduplicates seen songs',
    () async {
      final s1 = _song('s1', hash: 'HASH_1');
      final s2 = _song('s2', hash: 'HASH_2');
      final s3 = _song('s3', hash: 'HASH_3');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(
          songs: [s1, s2],
          markList: 'mark-a',
          syncPoint: 500,
          curMarks: {'hash_1': 'cm-1', 'hash_2': 'cm-2'},
        ),
        PersonalFmBatch(
          songs: [s1, s3],
          markList: 'mark-b',
          syncPoint: 600,
          curMarks: {'hash_3': 'cm-3'},
        ),
      ]);
      final controller = RecommendationController(repository);

      await controller.startFm();
      final additions = await controller.syncFmPlayback(
        s2,
        previousSong: s1,
        playtimeSeconds: 170,
        isOverplay: true,
      );

      expect(additions.map((song) => song.id), [s3.id]);
      expect(controller.fmSongs.map((song) => song.id), [s2.id, s3.id]);
      final req = repository.requests[1];
      expect(req.action, 'play');
      expect(req.contextSong?.id, s1.id);
      expect(req.playtimeSeconds, 170);
      expect(req.isOverplay, isTrue);
      expect(req.markList, 'mark-a');
      expect(req.curMark, 'cm-1');
      expect(req.remainSongCount, 1);
    },
  );

  test(
    'selectFmProfile uses change_song_pool for pool switch and login for mode switch, even while loading',
    () async {
      final pending = Completer<PersonalFmBatch>();
      final s1 = _song('s1', hash: 'H1');
      final s2 = _song('s2', hash: 'H2');
      final s3 = _song('s3', hash: 'H3');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(
          songs: [s1],
          markList: 'm1',
          syncPoint: 10,
          curMarks: {'h1': 'c1'},
        ),
        PersonalFmBatch(songs: [s2], markList: 'm2', syncPoint: 20),
        PersonalFmBatch(songs: [s3], markList: 'm3', syncPoint: 30),
      ]);
      final controller = RecommendationController(repository);

      await controller.startFm();
      expect(repository.requests.last.action, 'login');

      final poolSwitched = await controller.selectFmProfile(
        mode: 'normal',
        songPoolId: 2,
      );
      expect(poolSwitched?.id, s2.id);
      expect(repository.requests.last.action, 'change_song_pool');
      expect(repository.requests.last.contextSong?.id, s1.id);
      expect(repository.requests.last.curMark, 'c1');
      expect(repository.requests.last.songPoolId, 2);

      repository.overrideNext = pending.future;
      final inFlight = controller.selectFmProfile(mode: 'small', songPoolId: 2);
      expect(controller.loadingFm, isTrue);

      repository.overrideNext = null;
      final switchedAgain = await controller.selectFmProfile(
        mode: 'peak',
        songPoolId: 1,
      );
      pending.complete(PersonalFmBatch(songs: [_song('stale')]));
      await inFlight;

      expect(switchedAgain?.id, s3.id);
      expect(repository.requests.last.action, 'login');
      expect(repository.requests.last.mode, 'peak');
      expect(repository.requests.last.songPoolId, 1);
      expect(controller.fmSongs.map((song) => song.id), [s3.id]);
    },
  );

  test(
    'dislike FM reports garbage with cur_mark and never re-adds disliked track',
    () async {
      final current = _song('current', hash: 'HASH_CUR');
      final queued = _song('queued', hash: 'HASH_Q');
      final fetched = _song('fetched', hash: 'HASH_NEW');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(
          songs: [current, queued],
          markList: 'm-initial',
          syncPoint: 7,
          curMarks: {'hash_cur': 'cm-cur'},
        ),
        PersonalFmBatch(
          songs: [current, fetched],
          markList: 'm-after-garbage',
          syncPoint: 8,
        ),
      ]);
      final controller = RecommendationController(repository);
      await controller.startFm();

      final next = await controller.dislikeFm(current, playtimeSeconds: 42);

      expect(next?.id, queued.id);
      expect(controller.fmSongs.map((song) => song.id), [
        queued.id,
        fetched.id,
      ]);
      final req = repository.requests.last;
      expect(req.action, 'garbage');
      expect(req.contextSong?.id, current.id);
      expect(req.playtimeSeconds, 42);
      expect(req.remainSongCount, 1);
      expect(req.curMark, 'cm-cur');
      expect(req.markList, 'm-initial');
    },
  );

  test(
    'reportFmLikeFeedback updates hash_like_list and sends click_red/cancel_red',
    () async {
      final s1 = _song('s1', hash: 'HASH_A');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(songs: [s1], markList: 'm1', syncPoint: 1),
        const PersonalFmBatch(songs: [], markList: 'm2', syncPoint: 2),
        const PersonalFmBatch(songs: [], markList: 'm3', syncPoint: 3),
      ]);
      final controller = RecommendationController(repository);
      await controller.startFm();

      await controller.reportFmLikeFeedback(s1, liked: true);
      expect(repository.requests[1].action, 'click_red');
      expect(repository.requests[1].hashLikeList, ['hash_a']);

      await controller.reportFmLikeFeedback(s1, liked: false);
      expect(repository.requests[2].action, 'cancel_red');
      expect(repository.requests[2].hashLikeList, isEmpty);
    },
  );

  test(
    'clearAccountState resets FM sync state and seen/disliked filters',
    () async {
      final s1 = _song('s1', hash: 'HASH_1');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(
          songs: [s1],
          markList: 'm1',
          syncPoint: 99,
          curMarks: {'hash_1': 'cm-1'},
        ),
        PersonalFmBatch(songs: [s1], markList: 'm2', syncPoint: 100),
        PersonalFmBatch(songs: [s1], markList: 'm3', syncPoint: 101),
      ]);
      final controller = RecommendationController(repository);
      await controller.startFm();
      await controller.dislikeFm(s1);

      controller.clearAccountState();

      final restarted = await controller.startFm();
      expect(restarted?.id, s1.id);
      expect(repository.requests.last.action, 'login');
      expect(repository.requests.last.newSyncPoint, isNull);
      expect(repository.requests.last.markList, isNull);
      expect(repository.requests.last.hashLikeList, isEmpty);
    },
  );

  test(
    'restoreFmSession restores queue, profile, and seen deduplication for syncFmPlayback',
    () async {
      final heard = _song('heard', hash: 'HASH_HEARD');
      final current = _song('current', hash: 'HASH_CUR');
      final next = _song('next', hash: 'HASH_NEXT');
      final fresh = _song('fresh', hash: 'HASH_FRESH');
      final repository = _RecordingFmRepository([
        PersonalFmBatch(songs: [heard, current, fresh], markList: 'm-restored'),
      ]);
      final controller = RecommendationController(repository);

      controller.restoreFmSession(
        songs: [current, next],
        seenSongs: [heard, current, next],
        mode: 'small',
        songPoolId: 1,
      );

      expect(controller.fmMode, 'small');
      expect(controller.fmSongPoolId, 1);
      expect(controller.fmSongs.map((s) => s.id), [current.id, next.id]);

      final additions = await controller.syncFmPlayback(
        current,
        previousSong: heard,
        playtimeSeconds: 95,
        isOverplay: false,
      );

      expect(additions.map((s) => s.id), [fresh.id]);
      expect(controller.fmSongs.map((s) => s.id), [
        current.id,
        next.id,
        fresh.id,
      ]);
      expect(repository.requests.single.action, 'play');
      expect(repository.requests.single.mode, 'small');
      expect(repository.requests.single.songPoolId, 1);
    },
  );
}

Song _song(String id, {String? hash}) => Song(
  id: id,
  title: id,
  artist: 'artist',
  album: 'album',
  duration: const Duration(minutes: 3),
  audioUrl: '',
  hash: hash,
);

typedef _FmRequest = ({
  String action,
  Song? contextSong,
  int playtimeSeconds,
  bool isOverplay,
  String mode,
  int songPoolId,
  int remainSongCount,
  String? curMark,
  String? markList,
  int? newSyncPoint,
  List<String> hashLikeList,
});

class _RecordingFmRepository extends DemoMusicRepository {
  _RecordingFmRepository(this.responses);

  final List<PersonalFmBatch> responses;
  Future<PersonalFmBatch>? overrideNext;
  int _index = 0;
  final requests = <_FmRequest>[];

  @override
  Future<PersonalFmBatch> getPersonalFmBatch({
    String action = 'play',
    Song? contextSong,
    int playtimeSeconds = 0,
    bool isOverplay = false,
    String mode = 'normal',
    int songPoolId = 0,
    int remainSongCount = 0,
    String? curMark,
    String? markList,
    int? newSyncPoint,
    List<String> hashLikeList = const [],
  }) async {
    requests.add((
      action: action,
      contextSong: contextSong,
      playtimeSeconds: playtimeSeconds,
      isOverplay: isOverplay,
      mode: mode,
      songPoolId: songPoolId,
      remainSongCount: remainSongCount,
      curMark: curMark,
      markList: markList,
      newSyncPoint: newSyncPoint,
      hashLikeList: List.of(hashLikeList),
    ));
    final pending = overrideNext;
    if (pending != null) return pending;
    if (_index < responses.length) {
      return responses[_index++];
    }
    return const PersonalFmBatch(songs: []);
  }
}
