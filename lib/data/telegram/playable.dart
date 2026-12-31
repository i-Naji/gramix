import 'dart:async';

import 'package:gramix/data/telegram/covers.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/telegram_bytes.dart';
import 'package:gramix/playback/playback.dart';

/// A song the player can open. Looks up its file first, as ids expire.
Playable playable(
  FutureOr<TelegramClient> Function() connect,
  Song song, {
  void Function()? onGone,
}) {
  TelegramClient? asked;
  Future<Song?>? lookup;

  Future<(TelegramClient, Song)> current() async {
    final client = await connect();
    if (asked != client) {
      lookup = song.fileId != 0 && asked == null ? Future.value(song) : null;
      asked = client;
    }
    final Song? found;
    try {
      found = await (lookup ??= client.refresh(song));
    } catch (_) {
      if (asked == client) lookup = null;
      rethrow;
    }
    if (found != null) {
      if (found.sameFile(song)) return (client, found);
      throw const SongGone();
    }
    onGone?.call();
    throw const SongGone();
  }

  return (
    song: song,
    open: () async {
      final (client, now) = await current();
      return TelegramBytes(
        client.call,
        now,
        client.fileUpdates(now.fileId),
        online: () => const {
          'connectionStateReady',
          'connectionStateUpdating',
        }.contains(client.connection),
      );
    },
    cover: () async {
      final (client, now) = await current();
      return Covers(client.call).file(now);
    },
  );
}

/// Makes sure TDLib knows a chat, which it forgets after a restart.
Future<void> loadChat(Invoke call, int id) async {
  try {
    await call({'@type': 'getChat', 'chat_id': id});
  } on FloodWait {
    rethrow;
  } on Problem {
    try {
      await call({
        ...switch (id) {
          > 0 => {'@type': 'createPrivateChat', 'user_id': id},
          > -1000000000000 => {
            '@type': 'createBasicGroupChat',
            'basic_group_id': -id,
          },
          _ => {
            '@type': 'createSupergroupChat',
            'supergroup_id': -id - 1000000000000,
          },
        },
        'force': false,
      });
    } on NotFound {
      throw const Problem('This chat can\'t be opened.');
    }
  }
}

/// Whether a chat doesn't allow saving its content.
Future<bool> isProtected(Invoke call, int id) async {
  await loadChat(call, id);
  final chat = await call({'@type': 'getChat', 'chat_id': id});
  return chat['has_protected_content'] == true;
}

/// Finds the file of a saved song. Null when its post was deleted.
Future<Song?> refreshSong(Invoke call, Song song) async {
  if (song.messageId <= 0 && song.remoteId.isNotEmpty) {
    final asking = isProtected(
      call,
      song.chatId,
    ).then<bool?>((yes) => yes, onError: (_) => null);
    final file = await _remoteFile(call, song);
    final locked = await asking;
    return song.withFile(file, canSave: locked == null ? null : !locked);
  }
  try {
    await loadChat(call, song.chatId);
    final message = await call({
      '@type': 'getMessage',
      'chat_id': song.chatId,
      'message_id': song.messageId,
    });
    return songsFrom([message]).firstOrNull;
  } on NotFound {
    return null;
  } catch (_) {
    if (song.remoteId.isEmpty) rethrow;
    int? id;
    try {
      id = await _remoteFile(call, song);
    } catch (_) {
      // The first error says more.
    }
    if (id == null) rethrow;
    return song.withFile(id);
  }
}

Future<int> _remoteFile(Invoke call, Song song) async {
  final file = await call({
    '@type': 'getRemoteFile',
    'remote_file_id': song.remoteId,
    'file_type': {'@type': 'fileTypeAudio'},
  });
  return file['id'] as int;
}
