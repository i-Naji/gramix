import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

/// A public channel or group. [members] is 0 when it isn't known.
typedef FoundChat = ({Chat chat, int members, bool joined, int? songs});

enum Joined { yes, asked, no }

/// Public channels and groups by name, without your own.
Future<List<FoundChat>> findChats(Invoke call, String query) async => _chats(
  call,
  await call({
    '@type': 'searchPublicChats',
    'query': query,
    'type_filter': null,
  }),
);

/// Channels that share many subscribers with this one.
Future<List<FoundChat>> similarChats(Invoke call, int channel) async => _chats(
  call,
  await call({'@type': 'getChatSimilarChats', 'chat_id': channel}),
);

Future<List<FoundChat>> _chats(Invoke call, Json found) async {
  final chats = await Future.wait([
    for (final id in (found['chat_ids'] as List).cast<int>())
      if (id < 0)
        foundChat(
          call,
          id,
          count: true,
        ).then((c) => c, onError: (Object _) => null),
  ]);
  // Leaves out channels without music.
  return [
    for (final chat in chats.nonNulls)
      if (chat.songs != 0) chat,
    for (final chat in chats.nonNulls)
      if (chat.songs == 0) chat,
  ];
}

/// Null when Telegram doesn't answer soon.
Future<int?> _songsIn(Invoke call, int id) async {
  try {
    final found = await call({
      '@type': 'getChatMessageCount',
      'chat_id': id,
      'filter': {'@type': 'searchMessagesFilterAudio'},
      'return_local': false,
    }).timeout(const Duration(milliseconds: 1200));
    return switch (found['count']) {
      final int n when n >= 0 => n,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

/// Null when it isn't a channel or a group.
Future<FoundChat?> foundChat(Invoke call, int id, {bool count = false}) async {
  final chat = await _chat(call, id);
  if (chat == null || !canLink(id)) return null;
  final (group, songs) = await (
    call({'@type': 'getSupergroup', 'supergroup_id': -id - 1000000000000}),
    count ? _songsIn(call, id) : Future<int?>.value(),
  ).wait;
  return (
    chat: chat,
    members: group['member_count'] as int? ?? 0,
    joined: switch (group['status']) {
      {
        '@type':
            'chatMemberStatusMember' ||
            'chatMemberStatusAdministrator' ||
            'chatMemberStatusCreator',
      } =>
        true,
      {'is_member': final bool member} => member,
      _ => false,
    },
    songs: songs,
  );
}

Future<Chat?> _chat(Invoke call, int id) async =>
    chatFrom(await call({'@type': 'getChat', 'chat_id': id}), me: 0);

/// Songs in your own chats, also by caption and file name.
Future<({List<Song> songs, String next})> findSongs(
  Invoke call,
  String query, {
  String offset = '',
  bool open = false,
}) async {
  final page = await call({
    '@type': 'searchMessages',
    'chat_list': open ? {'@type': 'chatListMain'} : null,
    'query': query,
    'offset': offset,
    'limit': 100,
    'filter': {'@type': 'searchMessagesFilterAudio'},
    'chat_type_filter': null,
    'min_date': 0,
    'max_date': 0,
  });
  return (
    songs: songsFrom((page['messages'] as List).cast<Json>()),
    next: page['next_offset'] as String? ?? '',
  );
}

/// The music on a profile. Pages start at a position, not a message.
Future<ChatAudioPage> profileSongs(
  Invoke call,
  int user, {
  int offset = 0,
}) async {
  final page = await call({
    '@type': 'getUserProfileAudios',
    'user_id': user,
    'offset': offset,
    'limit': 100,
  });
  final audios = (page['audios'] as List).cast<Json>();
  return (
    songs: [
      for (final audio in audios) ?songOf(audio, chatId: user, from: call),
    ],
    next: audios.isEmpty ? 0 : offset + audios.length,
    total: page['total_count'] as int?,
  );
}

Future<Joined> joinChat(Invoke call, int chat) async {
  final result = await call({'@type': 'joinChat', 'chat_id': chat});
  return switch (result['@type']) {
    'chatJoinResultSuccess' || 'ok' => Joined.yes,
    'chatJoinResultRequestSent' => Joined.asked,
    _ => Joined.no,
  };
}
