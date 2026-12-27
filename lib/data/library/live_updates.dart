import 'dart:async';

import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// Applies Telegram's updates to the library.
class LiveUpdates {
  LiveUpdates(this.client, this.library, {this.onNewChat, this.onFolders});
  final TelegramClient client;
  final Library library;

  final void Function()? onNewChat;

  final void Function()? onFolders;

  StreamSubscription<Json>? _updates;
  Future<void> _work = Future.value();
  Set<int>? _known;

  Future<void> get settled => _work;

  void start() => _updates ??= client.messageUpdates.listen((update) {
    // One after another, so an edit never overtakes its post.
    _work = _work
        .then((_) => _updates == null ? null : _apply(update))
        .then((_) {}, onError: (Object _) {});
  });

  Future<void> stop() async {
    await _updates?.cancel();
    _updates = null;
  }

  Future<void> _apply(Json update) async {
    switch (update) {
      case {'@type': 'updateChatFolders'}:
      case _ when movesArchive(update):
        onFolders?.call();
      case {'@type': 'updateNewMessage', 'message': final Json post}:
        // A post that is still being sent gets another id later.
        if (post['sending_state'] == null) await _add(post);
      case {'@type': 'updateMessageSendSucceeded', 'message': final Json post}:
        await _add(post);
      case {
        '@type': 'updateDeleteMessages',
        'is_permanent': true,
        'from_cache': false,
        'chat_id': final int chat,
        'message_ids': final List<Object?> ids,
      }:
        await library.remove(chat, ids.cast<int>());
      case {
        '@type': 'updateMessageInteractionInfo',
        'chat_id': final int chat,
        'message_id': final int id,
        'interaction_info': final info,
      }:
        await library.setFame(chat, id, fameFrom(info));
      case {
        '@type': 'updateMessageContent',
        'chat_id': final int chat,
        'message_id': final int id,
        'new_content': final Json content,
      }:
        if (content['@type'] != 'messageAudio') {
          await library.remove(chat, [id]);
          return;
        }
        await _add(
          await client.call({
            '@type': 'getMessage',
            'chat_id': chat,
            'message_id': id,
          }),
        );
    }
  }

  Future<void> _add(Json post) async {
    final songs = songsFrom([post]);
    if (songs.isEmpty) return;
    final chat = songs.single.chatId;
    final known = _known ??= await library.chatIds();
    if (known.contains(chat)) {
      if (_updates != null) await library.save(songs, back: true);
      return;
    }
    final info = await client.chat(chat);
    if (info == null || _updates == null) return;
    await library.save(songs, chats: [info], back: true);
    known.add(chat);
    onNewChat?.call();
  }
}
