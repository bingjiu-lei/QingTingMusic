import 'song.dart';

class PersonalFmBatch {
  const PersonalFmBatch({
    required this.songs,
    this.markList = '',
    this.syncPoint = 0,
    this.curMarks = const {},
  });

  final List<Song> songs;
  final String markList;
  final int syncPoint;

  /// Per-song `cur_mark` keyed by lowercase `song.hash` (falling back to `song.id`).
  final Map<String, String> curMarks;
}
