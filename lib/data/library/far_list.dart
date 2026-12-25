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
    SongList(:final tag?) => await _next(
      after,
      (from) => taggedSongs(client.call, tag, from: from, newer: backwards),
    ),
    SongList(:final profile?) => await _onProfile(
      client,
      profile,
      after,
      backwards: backwards,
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

/// Songs on a profile have a position and no message id.
Future<List<Song>> _onProfile(
  TelegramClient client,
  int user,
  Song after, {
  required bool backwards,
}) async {
  final all = <String, Song>{};
  for (var from = 0; ;) {
    final page = await profileSongs(client.call, user, offset: from);
    final had = all.length;
    for (final song in page.songs) {
      all.putIfAbsent(song.key, () => song);
    }
    if (page.next == 0 || all.length == had) break;
    from = page.next;
  }
  final songs = [...all.values];
  final at = songs.indexWhere((song) => song.key == after.key);
  final rest = !backwards
      ? songs.skip(at + 1)
      : at < 0
      ? const <Song>[]
      : songs.take(at).toList().reversed;
  return rest.take(200).toList();
}
