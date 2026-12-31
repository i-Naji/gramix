import 'package:gramix/data/telegram/song.dart';

/// Whether the end of [a] may sound together with the start of [b].
bool goTogether(Song a, Song b) {
  if (a.key == b.key) return false;
  for (final song in [a, b]) {
    // Jingles, and talks or whole sets. 0 is not known.
    if (song.duration > 0 && song.duration < 45) return false;
    if (song.duration > 15 * 60) return false;
  }
  // Songs that one artist posted at once, in their order: an album.
  final album =
      a.chatId == b.chatId &&
      a.artist.isNotEmpty &&
      a.artist == b.artist &&
      a.messageId < b.messageId &&
      b.date - a.date <= 10;
  return !album;
}
