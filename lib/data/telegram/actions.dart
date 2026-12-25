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
