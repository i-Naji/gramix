import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/features/library/feed.dart';

IconData kindIcon(ChatKind kind) => switch (kind) {
  ChatKind.channel => Icons.campaign_outlined,
  ChatKind.group => Icons.group_outlined,
  ChatKind.saved => Icons.bookmark_border_rounded,
  ChatKind.person => Icons.person_outline_rounded,
  ChatKind.unknown => Icons.chat_bubble_outline_rounded,
};

String kindName(ChatKind kind) => switch (kind) {
  ChatKind.channel => 'Channel',
  ChatKind.group => 'Group',
  ChatKind.saved => 'Saved',
  ChatKind.person || ChatKind.unknown => 'Chat',
};

/// Longer queues make every save slow.
const queueLength = 500;

/// [list] is where the songs are from, if there is more of it than [songs].
Future<void> playSongs(
  WidgetRef ref,
  List<Song> songs, {
  int start = 0,
  bool shuffled = false,
  SongList? list,
}) {
  final session = ref.read(sessionProvider.notifier);
  return ref
      .read(playbackProvider)
      .playAll(
        [for (final song in songs) session.playableFrom(song)],
        start: start,
        shuffle: shuffled,
        source: list == null ? null : session.sourceOf(list),
        list: list,
      );
}

/// Plays a list that is loaded only in part, from [index] on.
Future<void> playLoaded(
  WidgetRef ref,
  List<Song> songs,
  int index, {
  required bool shuffled,
  required SongList list,
}) {
  final from = max(0, min(index - 100, songs.length - queueLength));
  return playSongs(
    ref,
    songs.skip(from).take(queueLength).toList(),
    start: index - from,
    shuffled: shuffled,
    list: list,
  );
}

/// Plays [from] and what comes after it, or everything [within].
Future<bool> playWithin(
  WidgetRef ref,
  Within within, {
  Song? from,
  String query = '',
  bool? shuffled,
  SongOrder order = SongOrder.newest,
}) async {
  final library = ref.read(libraryProvider);
  if (library == null) return true;
  final mix = shuffled ?? isShuffled(ref);
  // A tapped song starts at once. The player asks for the rest.
  final songs = from != null
      ? [from]
      : await library.page(
          query: query,
          within: within,
          limit: queueLength,
          shuffled: mix,
          order: order,
        );
  if (songs.isEmpty) return false;
  if (!ref.context.mounted) return true;
  await playSongs(
    ref,
    songs,
    shuffled: mix,
    list: SongList(within, query: query, order: order),
  );
  return true;
}

bool isShuffled(WidgetRef ref) =>
    ref.read(playbackProvider).playQueue.value.shuffled;
