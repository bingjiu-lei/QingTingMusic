import '../models/song.dart';
import '../models/lyric.dart';
import '../models/search_catalog_item.dart';
import '../models/music_playlist.dart';
import '../services/kugou_api_client.dart';
import '../services/bilibili_service.dart';
import '../services/netease_service.dart';
import 'music_repository.dart';
import '../models/artist_directory.dart';
import '../models/personal_fm_batch.dart';
import '../models/rank_chart_item.dart';

class KugouMusicRepository implements MusicRepository {
  KugouMusicRepository(
    this.apiClient, {
    BilibiliService? bilibiliService,
    NeteaseService? neteaseService,
  }) : bilibiliService = bilibiliService ?? BilibiliService(),
       neteaseService = neteaseService ?? NeteaseService();

  final KugouApiClient apiClient;
  final BilibiliService bilibiliService;
  final NeteaseService neteaseService;

  @override
  Future<ArtistDirectory> getArtistDirectory({int type = 0, int sexType = 0}) =>
      apiClient.getArtistDirectory(type: type, sexType: sexType);

  @override
  Future<List<RankChartItem>> getAllRanks() => apiClient.getAllRanks();

  @override
  Future<List<RankChartItem>> getFeaturedRanks() =>
      apiClient.getFeaturedRanks();

  @override
  Future<List<Song>> getRankSongs(
    int rankId, {
    int page = 1,
    int pageSize = 50,
  }) => apiClient.getRankSongs(rankId, page: page, pageSize: pageSize);

  @override
  Future<List<Song>> getHotSongs() async => const [];

  @override
  Future<List<Song>> getNewSongs() async => const [];

  @override
  Future<List<Song>> getDailyRecommendations() {
    return apiClient.getDailyRecommendations();
  }

  @override
  Future<List<Song>> getPersonalFmSongs({
    String action = 'play',
    Song? contextSong,
    int playtimeSeconds = 0,
    bool isOverplay = false,
    String mode = 'normal',
    int songPoolId = 0,
    int remainSongCount = 0,
  }) {
    return apiClient.getPersonalFmSongs(
      action: action,
      contextSong: contextSong,
      playtimeSeconds: playtimeSeconds,
      isOverplay: isOverplay,
      mode: mode,
      songPoolId: songPoolId,
      remainSongCount: remainSongCount,
    );
  }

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
  }) {
    return apiClient.getPersonalFmBatch(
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
      hashLikeList: hashLikeList,
    );
  }

  @override
  Future<List<String>> searchSuggestions(String keyword) {
    return apiClient.searchSuggestions(keyword);
  }

  @override
  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) {
    return apiClient.searchSongs(keyword, page: page, pageSize: pageSize);
  }

  @override
  Future<List<Song>> searchBilibiliSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) {
    return bilibiliService.search(keyword, page: page, pageSize: pageSize);
  }

  @override
  Future<List<Song>> searchNeteaseSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) {
    return neteaseService.search(keyword, page: page, pageSize: pageSize);
  }

  @override
  Future<List<SearchCatalogItem>> searchCatalog(
    String keyword,
    SearchCategory category, {
    int page = 1,
    int pageSize = 30,
  }) {
    return apiClient.searchCatalog(
      keyword,
      category,
      page: page,
      pageSize: pageSize,
    );
  }

  @override
  Future<List<Song>> getCatalogSongs(SearchCatalogItem item) {
    return apiClient.getCatalogSongs(item);
  }

  @override
  Future<List<Song>> getCatalogSongsPage(
    SearchCatalogItem item, {
    int page = 1,
    int pageSize = 100,
  }) {
    return apiClient.getCatalogSongsPage(item, page: page, pageSize: pageSize);
  }

  @override
  Future<List<SearchCatalogItem>> getArtistAlbums(SearchCatalogItem artist) {
    return apiClient.getArtistAlbums(artist);
  }

  @override
  Future<List<SearchCatalogItem>> getArtistAlbumsPage(
    SearchCatalogItem artist, {
    required int page,
    int pageSize = 50,
  }) {
    return apiClient.getArtistAlbumsPage(
      artist,
      page: page,
      pageSize: pageSize,
    );
  }

  @override
  Future<List<SearchCatalogItem>> getSimilarArtists(SearchCatalogItem artist) {
    return apiClient.getSimilarArtists(artist);
  }

  @override
  Future<List<Song>> getArtistMvs(
    SearchCatalogItem artist, {
    int page = 1,
    int pageSize = 30,
  }) {
    return apiClient.getArtistMvs(artist, page: page, pageSize: pageSize);
  }

  @override
  Future<List<Song>> getFavoriteMvs() => apiClient.getFavoriteMvs();

  @override
  Future<void> collectMv(Song song) => apiClient.collectMv(song);

  @override
  Future<void> uncollectMv(Song song) => apiClient.uncollectMv(song);

  @override
  Future<List<MusicPlaylist>> getUserPlaylists() {
    return apiClient.getUserPlaylists();
  }

  @override
  Future<List<Song>> getPlaylistSongs(MusicPlaylist playlist) {
    return apiClient.getPlaylistSongs(playlist);
  }

  @override
  Future<List<Song>> getCloudSongs() {
    return apiClient.getCloudSongs();
  }

  @override
  Future<List<SearchCatalogItem>> getFollowedArtists() {
    return apiClient.getFollowedArtists();
  }

  @override
  Future<void> collectCatalog(SearchCatalogItem item) {
    return apiClient.collectCatalog(item);
  }

  @override
  Future<void> uncollectCatalog(SearchCatalogItem item) {
    return apiClient.uncollectCatalog(item);
  }

  @override
  Future<void> addSongToPlaylist(MusicPlaylist playlist, Song song) {
    return apiClient.addSongToPlaylist(playlist, song);
  }

  @override
  Future<void> removeSongFromPlaylist(MusicPlaylist playlist, Song song) {
    return apiClient.removeSongFromPlaylist(playlist, song);
  }

  @override
  Future<void> createPlaylist(String name, {bool isPrivate = false}) {
    return apiClient.createPlaylist(name, isPrivate: isPrivate);
  }

  @override
  Future<void> deletePlaylist(MusicPlaylist playlist) {
    return apiClient.deletePlaylist(playlist);
  }

  @override
  Future<void> deleteCloudSong(Song song) {
    return apiClient.deleteCloudSong(song);
  }

  @override
  Future<List<SongClimaxSegment>> getSongClimax(String hash) {
    return apiClient.getSongClimax(hash);
  }

  @override
  Future<String?> getAlbumReleaseDate(String albumId) {
    return apiClient.getAlbumReleaseDate(albumId);
  }

  @override
  Future<Song> resolvePlayback(Song song) {
    if (song.playbackSource == 'bilibili' || song.id.startsWith('bili_')) {
      return bilibiliService.resolvePlayback(song);
    }
    if (song.playbackSource == 'netease' || song.id.startsWith('netease_')) {
      return neteaseService.resolvePlayback(song);
    }
    return apiClient.resolvePlayback(song);
  }

  @override
  Future<List<LyricLine>> getLyrics(Song song) {
    if (song.playbackSource == 'bilibili' || song.id.startsWith('bili_')) {
      return Future.value(const []);
    }
    if (song.playbackSource == 'netease' || song.id.startsWith('netease_')) {
      return neteaseService.getLyrics(song);
    }
    return apiClient.getLyrics(song);
  }

  @override
  Future<List<String>> getArtistPortraits(Song song) {
    return apiClient.getArtistPortraits(song);
  }
}
