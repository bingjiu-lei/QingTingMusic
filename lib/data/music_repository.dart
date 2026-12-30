import '../models/song.dart';
import '../models/lyric.dart';
import '../models/search_catalog_item.dart';
import '../models/music_playlist.dart';
import '../models/artist_directory.dart';
import '../models/personal_fm_batch.dart';
import '../models/rank_chart_item.dart';

abstract interface class MusicRepository {
  Future<ArtistDirectory> getArtistDirectory({int type = 0, int sexType = 0});
  Future<List<RankChartItem>> getAllRanks();
  Future<List<RankChartItem>> getFeaturedRanks();
  Future<List<Song>> getRankSongs(
    int rankId, {
    int page = 1,
    int pageSize = 50,
  });
  Future<List<Song>> getHotSongs();

  Future<List<Song>> getNewSongs();

  Future<List<Song>> getDailyRecommendations();

  Future<List<Song>> getPersonalFmSongs({
    String action = 'play',
    Song? contextSong,
    int playtimeSeconds = 0,
    bool isOverplay = false,
    String mode = 'normal',
    int songPoolId = 0,
    int remainSongCount = 0,
  });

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
  });

  Future<List<String>> searchSuggestions(String keyword);

  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  });

  Future<List<Song>> searchBilibiliSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  });

  Future<List<Song>> searchNeteaseSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  });

  Future<List<SearchCatalogItem>> searchCatalog(
    String keyword,
    SearchCategory category, {
    int page = 1,
    int pageSize = 30,
  });

  Future<List<Song>> getCatalogSongs(SearchCatalogItem item);

  Future<List<Song>> getCatalogSongsPage(
    SearchCatalogItem item, {
    int page = 1,
    int pageSize = 100,
  });

  Future<List<SearchCatalogItem>> getArtistAlbums(SearchCatalogItem artist);

  Future<List<SearchCatalogItem>> getArtistAlbumsPage(
    SearchCatalogItem artist, {
    required int page,
    int pageSize = 50,
  });

  Future<List<SearchCatalogItem>> getSimilarArtists(SearchCatalogItem artist);

  Future<List<Song>> getArtistMvs(
    SearchCatalogItem artist, {
    int page = 1,
    int pageSize = 30,
  });

  Future<List<Song>> getFavoriteMvs();

  Future<void> collectMv(Song song);

  Future<void> uncollectMv(Song song);

  Future<List<MusicPlaylist>> getUserPlaylists();

  Future<List<Song>> getPlaylistSongs(MusicPlaylist playlist);

  Future<List<Song>> getCloudSongs();

  Future<List<SearchCatalogItem>> getFollowedArtists();

  Future<void> collectCatalog(SearchCatalogItem item);

  Future<void> uncollectCatalog(SearchCatalogItem item);

  Future<void> addSongToPlaylist(MusicPlaylist playlist, Song song);

  Future<void> removeSongFromPlaylist(MusicPlaylist playlist, Song song);

  Future<void> createPlaylist(String name, {bool isPrivate = false});

  Future<void> deletePlaylist(MusicPlaylist playlist);

  Future<void> deleteCloudSong(Song song);

  /// 仅返回数据源明确标注的高潮片段；空列表代表该歌曲没有可用标记。
  Future<List<SongClimaxSegment>> getSongClimax(String hash);

  Future<String?> getAlbumReleaseDate(String albumId);

  Future<Song> resolvePlayback(Song song);

  Future<List<LyricLine>> getLyrics(Song song);

  Future<List<String>> getArtistPortraits(Song song);
}
