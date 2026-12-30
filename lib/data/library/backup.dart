import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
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

typedef _Kept = ({
  Map<String, List<Song>> songs,
  List<({Chat chat, String? link})> chats,
  List<({String file, int at})> likes,
  List<({String name, List<String> files})> playlists,
});

/// Reads everything before anything is written.
_Kept _read(Json kept) {
  if (kept['gramix'] case final int version when version > _version) {
    throw const Problem('This backup is from a newer Gramix. Update it first.');
  }
  try {
    if (kept['gramix'] != _version) throw const FormatException();
    final songs = <String, List<Song>>{};
    for (final song in (kept['songs'] as List).cast<Json>()) {
      (songs[song['unique'] as String] ??= []).add(Song.fromJson(song));
    }
    return (
      songs: songs,
      chats: [
        for (final chat in (kept['chats'] as List).cast<Json>())
          (
            chat: Chat(
              chat['id'] as int,
              chat['title'] as String,
              kind:
                  ChatKind.values.asNameMap()[chat['kind']] ?? ChatKind.unknown,
            ),
            link: chat['link'] as String?,
          ),
      ],
      likes: [
        for (final like in (kept['likes'] as List).cast<Json>())
          if (songs.containsKey(like['song']))
            (file: like['song'] as String, at: like['at'] as int),
      ],
      playlists: [
        for (final list in (kept['playlists'] as List).cast<Json>())
          (
            name: list['name'] as String,
            files: [
              for (final file in (list['songs'] as List).cast<String>())
                if (songs.containsKey(file)) file,
            ],
          ),
      ],
    );
  } catch (_) {
    throw const Problem('This backup can\'t be read.');
  }
}

/// Adds a backup to [library] without removing anything.
Future<void> putBack(Library library, Json kept) async {
  final (:songs, :chats, :likes, :playlists) = _read(kept);
  final db = library.db;
  for (final (:chat, link: _) in chats) {
    if (library.met(chat.id) == null) library.meet(chat);
  }
  Future<void> keep(String file) async {
    for (final post in songs[file]!) {
      await library.keep(post);
    }
  }

  const step = 200;
  for (var i = 0; i < likes.length; i += step) {
    await db.transaction(() async {
      for (final (:file, :at) in likes.skip(i).take(step)) {
        await keep(file);
        await db
            .into(db.likes)
            .insert(
              LikesCompanion.insert(file: file, date: at),
              mode: InsertMode.insertOrIgnore,
            );
      }
    });
  }
  // Two playlists can have the same name.
  final filled = <int>{};
  for (final (:name, :files) in playlists) {
    final same =
        await (db.select(db.playlists)
              ..where((p) => p.name.equals(name) & p.id.isNotIn(filled))
              ..orderBy([(p) => OrderingTerm.asc(p.id)])
              ..limit(1))
            .getSingleOrNull();
    final list = same?.id ?? await library.addPlaylist(name);
    filled.add(list);
    for (var i = 0; i < files.length; i += step) {
      await db.transaction(() async {
        for (final file in files.sublist(i, min(i + step, files.length))) {
          await keep(file);
          await library.addTo(list, songs[file]!.first);
        }
      });
    }
  }
}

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

/// The newest backup in your Saved Messages, or null.
Future<FoundBackup?> lastBackup(TelegramClient client) async {
  final from = await _savedMessages(client.call);
  final found = await client.call({
    '@type': 'searchChatMessages',
    'chat_id': from,
    'query': _tag,
    'from_message_id': 0,
    'offset': 0,
    'limit': 20,
    'filter': {'@type': 'searchMessagesFilterDocument'},
  });
  for (final message in found['messages'] as List) {
    if (message case {
      'date': final int date,
      'content': {
        '@type': 'messageDocument',
        'document': {'document': {'id': final int id}},
      },
    }) {
      final file = await client.call({
        '@type': 'downloadFile',
        'file_id': id,
        'priority': 32,
        'offset': 0,
        'limit': 0,
        'synchronous': true,
      });
      if (file['local']['is_downloading_completed'] != true) {
        throw const Problem('The backup could not be downloaded. Try again.');
      }
      final Json kept;
      try {
        final path = file['local']['path'] as String;
        kept = jsonDecode(await File(path).readAsString()) as Json;
      } catch (_) {
        // The one before it may be fine.
        continue;
      }
      try {
        _read(kept);
      } on Problem {
        if (kept['gramix'] case final int now when now > _version) rethrow;
        continue;
      }
      return (date: date, kept: kept);
    }
  }
  return null;
}

Future<void> restoreBackup(
  TelegramClient client,
  Library library,
  Json kept,
) async {
  await putBack(library, kept);
  for (final (chat: _, :link) in _read(kept).chats) {
    if (link == null) continue;
    try {
      await client.call({'@type': 'getMessageLinkInfo', 'url': link});
    } catch (_) {
      // Songs of a chat that can't be opened stay in the lists.
    }
  }
}
