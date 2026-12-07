import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qing_ting_music/models/music_playlist.dart';
import 'package:qing_ting_music/models/song.dart';
import 'package:qing_ting_music/widgets/add_to_playlist_dialog.dart';

void main() {
  final song = Song(
    id: 'song-1',
    title: 'Rewind',
    artist: 'Wonder Girls',
    album: 'REBOOT',
    audioUrl: 'https://example.com/song.mp3',
    duration: const Duration(minutes: 3, seconds: 30),
  );

  final playlistA = MusicPlaylist(
    id: 'p-1',
    listId: 'p-1',
    name: 'KPOP',
    songCount: 10,
    kind: MusicPlaylistKind.createdPlaylist,
  );

  final playlistB = MusicPlaylist(
    id: 'p-2',
    listId: 'p-2',
    name: '经典老歌',
    songCount: 5,
    kind: MusicPlaylistKind.createdPlaylist,
  );

  testWidgets(
    'renders compact song header and icon-only add/remove state without redundant labels',
    (tester) async {
      final removedPlaylists = <MusicPlaylist>[];
      final addedPlaylists = <MusicPlaylist>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddToPlaylistDialog(
              song: song,
              playlists: [playlistA, playlistB],
              containingPlaylistIds: const {'p-1'},
              onAddToPlaylist: (p) async => addedPlaylists.add(p),
              onRemoveFromPlaylist: (p) async => removedPlaylists.add(p),
            ),
          ),
        ),
      );

      expect(find.text('Rewind'), findsOneWidget);
      expect(find.text('Wonder Girls'), findsOneWidget);
      expect(find.text('KPOP'), findsOneWidget);
      expect(find.text('经典老歌'), findsOneWidget);
      expect(find.text('收藏与歌单管理'), findsOneWidget);
      expect(find.text('已收录'), findsNothing);
      expect(find.text('添加'), findsNothing);
      expect(find.text('完成'), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);

      // Tapping already added playlist prompts confirmation dialog
      await tester.tap(find.text('KPOP'));
      await tester.pumpAndSettle();

      expect(find.text('移出歌单'), findsOneWidget);
      expect(find.text('确定要将《Rewind》从歌单「KPOP」中移出吗？'), findsOneWidget);

      // Cancel first
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(removedPlaylists, isEmpty);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      // Tap again and confirm
      await tester.tap(find.text('KPOP'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认移出'));
      await tester.pumpAndSettle();

      expect(removedPlaylists, [playlistA]);
      expect(find.byIcon(Icons.check_rounded), findsNothing);

      // Tap unadded playlist adds directly
      await tester.tap(find.text('经典老歌'));
      await tester.pumpAndSettle();

      expect(addedPlaylists, [playlistB]);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'supports both remove-only and remove-and-skip on the currently playing playlist row',
    (tester) async {
      final removedOnly = <MusicPlaylist>[];
      MusicPlaylist? skippedPlaylist;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddToPlaylistDialog(
              song: song,
              playlists: [playlistB, playlistA],
              containingPlaylistIds: const {'p-1'},
              currentPlayingPlaylist: playlistA,
              isCurrentPlayingSong: true,
              onRemoveFromPlaylist: (p) async => removedOnly.add(p),
              onRemoveAndSkipCurrent: (p) async => skippedPlaylist = p,
            ),
          ),
        ),
      );

      expect(find.text('正在播放「KPOP」'), findsNothing);
      expect(find.text('播放中'), findsOneWidget);
      expect(find.byKey(const ValueKey('remove-only-p-1')), findsOneWidget);
      expect(find.text('移出并切歌'), findsOneWidget);

      // Tapping remove-only prompts remove confirmation without skipping
      await tester.tap(find.byKey(const ValueKey('remove-only-p-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认移出'));
      await tester.pumpAndSettle();

      expect(removedOnly, [playlistA]);
      expect(skippedPlaylist, isNull);
    },
  );

  testWidgets(
    'remove-and-skip requires confirmation and calls onRemoveAndSkipCurrent',
    (tester) async {
      MusicPlaylist? skippedPlaylist;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddToPlaylistDialog(
              song: song,
              playlists: [playlistA, playlistB],
              containingPlaylistIds: const {'p-1'},
              currentPlayingPlaylist: playlistA,
              isCurrentPlayingSong: true,
              onRemoveAndSkipCurrent: (p) async => skippedPlaylist = p,
            ),
          ),
        ),
      );

      await tester.tap(find.text('移出并切歌'));
      await tester.pumpAndSettle();

      expect(find.text('从当前歌单移除并切歌'), findsOneWidget);
      expect(
        find.text('确定要将《Rewind》从正在播放的歌单「KPOP」中移除，并自动切入下一首吗？'),
        findsOneWidget,
      );

      await tester.tap(find.text('确认移除'));
      await tester.pumpAndSettle();

      expect(skippedPlaylist, playlistA);
    },
  );

  test(
    'canAddToPlaylist allows copyright-substituted Kugou songs but blocks MV and external sources',
    () {
      final substituted = song.copyWith(
        isSpecialSource: true,
        playbackQuality: 'MV',
      );
      final mv = song.copyWith(isMv: true, isSpecialSource: true);
      final bilibili = Song(
        id: 'bili_BV1xx',
        title: 'B站歌曲',
        artist: 'UP主',
        album: 'B站',
        duration: const Duration(minutes: 3),
        audioUrl: '',
        playbackSource: 'bilibili',
        isSpecialSource: true,
      );
      final netease = Song(
        id: 'netease_123',
        title: '云音乐歌曲',
        artist: '歌手',
        album: '云音乐',
        duration: const Duration(minutes: 3),
        audioUrl: '',
        playbackSource: 'netease',
        isSpecialSource: true,
      );

      expect(substituted.canAddToPlaylist, isTrue);
      expect(substituted.isEligibleForCloudUpload, isTrue);
      expect(mv.canAddToPlaylist, isFalse);
      expect(bilibili.canAddToPlaylist, isFalse);
      expect(netease.canAddToPlaylist, isFalse);
    },
  );
}
