import 'dart:math';

import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// The songs of a far [list] after one of them, or before it.
Future<List<Song>> farSongs(
  TelegramClient client,
  SongList list,
  Song after, {
  required bool shuffled,
  required bool backwards,
}) async {
  final songs = switch (list) {
    SongList(:final channel?) => await _next(
      after,
      (from) => client.chatAudio(channel, from: from, newer: backwards),
    ),
    _ => <Song>[],
  };
  if (!shuffled || songs.isEmpty) return songs;
  final last = songs.removeLast();
  return songs
    ..shuffle()
    ..add(last);
}

/// The songs of a library [list] after one of them, or before it.
Future<List<Song>> nextSongs(
  Library library,
  TelegramClient? client,
  SongList list,
  Song after, {
  required bool shuffled,
  required bool backwards,
}) => library.page(
  query: list.query,
  within: list.within,
  after: shuffled ? null : after,
  limit: 200,
  shuffled: shuffled,
  order: list.order,
  backwards: backwards,
);

/// The next page that has songs not in [without].
Future<List<Song>> _next(
  Song? after,
  Future<ChatAudioPage> Function(int from) page, {
  Future<Set<int>> Function(List<Song>)? without,
}) async {
  for (var from = max(0, after?.messageId ?? 0); ;) {
    final found = await page(from);
    final not = await without?.call(found.songs) ?? const <int>{};
    final songs = [
      for (final song in found.songs)
        if (song.key != after?.key && !not.contains(song.messageId)) song,
    ];
    if (songs.isNotEmpty || found.next == 0 || found.next == from) return songs;
    from = found.next;
  }
}
