import 'dart:async';

import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

/// The emoji you can react with, or the [problem] that stops you.
typedef ReactionChoices = ({List<String> emoji, bool tags, String? problem});

Json _emoji(String emoji) => {'@type': 'reactionTypeEmoji', 'emoji': emoji};

Json _post(Song song) => {'chat_id': song.chatId, 'message_id': song.messageId};

Future<ReactionChoices> reactionChoices(Invoke call, Song song) async {
  await loadPost(call, song);
  final found = await call({
    '@type': 'getMessageAvailableReactions',
    ..._post(song),
    'row_size': 8,
  });
  final why = found['unavailability_reason'];
  final emoji = <String>{
    if (why == null)
      for (final list in [
        'top_reactions',
        'recent_reactions',
        'popular_reactions',
      ])
        for (final choice in found[list] as List? ?? const [])
          if (choice['needs_premium'] != true)
            if (choice['type']?['emoji'] case final String emoji) emoji,
  };
  return (
    emoji: [...emoji],
    tags: found['are_tags'] == true,
    problem: switch (why) {
      {'@type': 'reactionUnavailabilityReasonGuest'} =>
        'Join this group to react in it.',
      {'@type': 'reactionUnavailabilityReasonAnonymousAdministrator'} =>
        'You can\'t react here as an anonymous admin.',
      _ when emoji.isEmpty => 'You can\'t react to this post.',
      _ => null,
    },
  );
}

Future<void> react(Invoke call, Song song, String emoji, bool on) async {
  await loadPost(call, song);
  await call({
    '@type': on ? 'addMessageReaction' : 'removeMessageReaction',
    ..._post(song),
    'reaction_type': _emoji(emoji),
    if (on) ...{'is_big': false, 'update_recent_reactions': true},
  });
}

/// Loads the post first and checks that it still has this song.
Future<void> loadPost(Invoke call, Song song) async {
  await loadChat(call, song.chatId);
  final post = await call({'@type': 'getMessage', ..._post(song)});
  if (songsFrom([post]).firstOrNull?.sameFile(song) != true) {
    throw const Problem('This post has another song now.');
  }
}

/// A message on its way, with its temporary id.
typedef Sent = ({int chat, int id});

/// Waits until the message has arrived. False when Telegram said nothing.
Future<bool> delivered(
  Stream<Json> updates,
  Future<Sent> Function() send, {
  Duration slow = const Duration(seconds: 20),
  Duration patience = const Duration(days: 1),
  void Function()? onSlow,
}) async {
  final ends = <Sent, bool>{};
  final done = Completer<bool?>();
  Sent? mine;
  Timer? late;
  // It can arrive before we know its id.
  final listening = updates.listen((update) {
    final (ids, ok) = switch (update) {
      {
        '@type': 'updateMessageSendSucceeded' || 'updateMessageSendFailed',
        'old_message_id': final int id,
        'message': {'chat_id': final int chat},
      } =>
        ([(chat: chat, id: id)], update['@type'].endsWith('Succeeded') as bool),
      {
        '@type': 'updateDeleteMessages',
        'is_permanent': true,
        'chat_id': final int chat,
        'message_ids': final List ids,
      } =>
        ([for (final id in ids) (chat: chat, id: id as int)], false),
      _ => (const <Sent>[], false),
    };
    for (final id in ids) {
      ends.putIfAbsent(id, () => ok);
      if (id == mine && !done.isCompleted) done.complete(ends[id]);
    }
  }, onDone: () => done.isCompleted ? null : done.complete(null));
  try {
    mine = await send();
    if (onSlow != null && ends[mine] == null) late = Timer(slow, onSlow);
    if (ends[mine] ?? await done.future.timeout(patience, onTimeout: () => null)
        case final ok?) {
      if (!ok) throw const Problem('Telegram did not accept it.');
      return true;
    }
    return false;
  } finally {
    late?.cancel();
    unawaited(listening.cancel());
  }
}

/// Sends a song to a chat, with the name of its source.
Future<Sent> sendSong(Invoke call, Song song, int to) async {
  await loadChat(call, to);
  const refused = Problem('This chat does not allow sending its songs on.');
  if (song.messageId <= 0) {
    if (await isProtected(call, song.chatId)) throw refused;
    final sent = await call({
      '@type': 'sendMessage',
      'chat_id': to,
      'input_message_content': {
        '@type': 'inputMessageAudio',
        'audio': {
          '@type': 'inputAudio',
          'audio': {'@type': 'inputFileRemote', 'id': song.remoteId},
          'duration': song.duration,
          'title': song.title,
          'performer': song.artist,
        },
      },
    });
    return (chat: to, id: sent['id'] as int);
  }
  await loadPost(call, song);
  final can = await call({'@type': 'getMessageProperties', ..._post(song)});
  if (can['can_be_forwarded'] != true) throw refused;
  final sent = await call({
    '@type': 'forwardMessages',
    'chat_id': to,
    'from_chat_id': song.chatId,
    'message_ids': [song.messageId],
    'send_copy': false,
    'remove_caption': false,
  });
  final message = (sent['messages'] as List).firstOrNull;
  if (message == null) {
    throw const Problem('The song could not be sent there.');
  }
  return (chat: to, id: message['id'] as int);
}

/// Chats a song can be sent to, the latest first.
Future<List<Chat>> placesToSend(Invoke call, {String query = ''}) async {
  final me = (await call({'@type': 'getMe'}))['id'] as int;
  final found = await call(
    query.isEmpty
        ? {'@type': 'getChats', 'chat_list': null, 'limit': 40}
        : {
            '@type': 'searchChats',
            'query': query,
            'type_filter': null,
            'limit': 40,
          },
  );
  final ids = {
    if (query.isEmpty) me,
    ...(found['chat_ids'] as List).cast<int>(),
  };
  Future<Chat?> place(int id) async {
    try {
      await loadChat(call, id);
      final found = await call({'@type': 'getChat', 'chat_id': id});
      final chat = chatFrom(found, me: me);
      if (id > 0 || chat == null) return chat;
      final group = await call(
        id < -1000000000000
            ? {'@type': 'getSupergroup', 'supergroup_id': -id - 1000000000000}
            : {'@type': 'getBasicGroup', 'basic_group_id': -id},
      );
      final channel = chat.kind == ChatKind.channel;
      final may = switch (group['status']) {
        {'@type': 'chatMemberStatusCreator'} => true,
        {'@type': 'chatMemberStatusAdministrator', 'rights': final Map can} =>
          !channel || can['can_post_messages'] == true,
        _ when channel => false,
        {'permissions': {'can_send_audios': false}} => false,
        _ => found['permissions']?['can_send_audios'] != false,
      };
      return may ? chat : null;
    } on Problem {
      return null;
    }
  }

  return [...(await Future.wait(ids.map(place))).nonNulls];
}

/// Telegram does this for Premium accounts only.
Future<ChatAudioPage> taggedSongs(
  Invoke call,
  String emoji, {
  int from = 0,
  bool newer = false,
}) async {
  final page = await call({
    '@type': 'searchSavedMessages',
    'saved_messages_topic_id': 0,
    'tag': _emoji(emoji),
    'query': '',
    'from_message_id': from,
    'offset': newer ? -99 : 0,
    'limit': 100,
  });
  return songPage(page, newerThan: newer ? from : null);
}
