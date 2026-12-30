import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// Marks the file so it can be found again.
const _tag = '#gramix_backup';
const _version = 1;

/// The likes and playlists of [library]. Songs without a file are left out.
Future<Json> keptOf(Library library) => library.db.transaction(() async {
  final db = library.db;
  final likes = await (db.select(
    db.likes,
  )..orderBy([(l) => OrderingTerm.asc(l.date)])).get();
  final lists = await (db.select(
    db.playlists,
  )..orderBy([(p) => OrderingTerm.asc(p.id)])).get();
  final places = await (db.select(
    db.playlistSongs,
  )..orderBy([(s) => OrderingTerm.asc(s.position)])).get();
  final songs = await library.songsInUse();
  final files = {for (final song in songs) song.uniqueId};
  final chats = <Json>[];
  for (final id in {for (final s in songs) s.chatId}) {
    if (await library.chat(id) case final chat?) {
      chats.add({'id': id, 'title': chat.title, 'kind': chat.kind.name});
    }
  }
  chats.sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
  return {
    'gramix': _version,
    'songs': [for (final song in songs) song.toJson()..remove('cover')],
    'chats': chats,
    'likes': [
      for (final like in likes)
        if (files.contains(like.file)) {'song': like.file, 'at': like.date},
    ],
    'playlists': [
      for (final list in lists)
        {
          'name': list.name,
          'songs': [
            for (final place in places)
              if (place.playlist == list.id && files.contains(place.file))
                place.file,
          ],
        },
    ],
  };
});

({int likes, int playlists}) countOf(Json kept) => (
  likes: (kept['likes'] as List).length,
  playlists: (kept['playlists'] as List).length,
);

Future<int> _savedMessages(Invoke call) async {
  final me = (await call({'@type': 'getMe'}))['id'] as int;
  await loadChat(call, me);
  return me;
}

Future<void> sendBackup(
  TelegramClient client,
  Library library,
  String folder,
) async {
  final kept = await keptOf(library);
  if (countOf(kept) == (likes: 0, playlists: 0)) {
    throw const Problem('You have no liked songs or playlists yet.');
  }
  final songs = [
    for (final song in (kept['songs'] as List).cast<Json>())
      Song.fromJson(song),
  ];
  for (final chat in (kept['chats'] as List).cast<Json>()) {
    final id = chat['id'] as int;
    // A new phone can only open a chat you are not in through its link.
    if (!await library.isStranger(id)) continue;
    final song = songs.where((s) => s.chatId == id && hasLink(s)).firstOrNull;
    if (song == null) continue;
    if (await client.linkTo(song) case final link?) chat['link'] = '$link';
  }
  final now = DateTime.now();
  String two(int n) => '$n'.padLeft(2, '0');
  final day = '${now.year}-${two(now.month)}-${two(now.day)}';
  final file = File('$folder/Gramix $day.json');
  await file.writeAsString(jsonEncode(kept), flush: true);
  try {
    final to = await _savedMessages(client.call);
    final arrived = await delivered(client.messageUpdates, () async {
      final sent = await client.call({
        '@type': 'sendMessage',
        'chat_id': to,
        'input_message_content': {
          '@type': 'inputMessageDocument',
          'document': {
            '@type': 'inputDocument',
            'document': {'@type': 'inputFileLocal', 'path': file.path},
            'disable_content_type_detection': true,
          },
          'caption': {
            '@type': 'formattedText',
            'text': 'Your likes and playlists in Gramix $_tag',
            'entities': <Json>[],
          },
        },
      });
      return (chat: to, id: sent['id'] as int);
    }, patience: const Duration(minutes: 2));
    if (!arrived) {
      throw const Problem('The backup did not arrive. Try again.');
    }
  } finally {
    await file.delete().then((_) {}, onError: (Object _) {});
  }
}

typedef FoundBackup = ({int date, Json kept});
