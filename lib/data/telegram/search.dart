import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

/// A public channel or group. [members] is 0 when it isn't known.
typedef FoundChat = ({Chat chat, int members, bool joined, int? songs});

/// How many post searches are [left] today, or how long to [wait].
typedef PostSearches = ({int left, Duration wait, bool free});

typedef FoundPosts = ({
  List<Song> songs,
  List<Chat> chats,
  String next,
  PostSearches? searches,
});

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

PostSearches _searches(Json limits) => (
  left: limits['remaining_free_query_count'] as int? ?? 0,
  wait: Duration(seconds: limits['next_free_query_in'] as int? ?? 0),
  free: limits['is_current_query_free'] == true,
);

/// Asks without using up a search.
Future<PostSearches> postSearches(Invoke call, String query) async => _searches(
  await call({'@type': 'getPublicPostSearchLimits', 'query': query}),
);

/// Songs in all public channels. Null when no free search is left.
Future<FoundPosts?> findPosts(
  Invoke call,
  String query, {
  String offset = '',
}) async {
  final posts = <Json>[];
  PostSearches? searches;
  var next = offset;
  // Most posts have no song. More pages of a search are free.
  for (var part = 0; part < 5; part++) {
    final page = await call({
      '@type': 'searchPublicPosts',
      'query': query,
      'offset': next,
      'limit': 100,
      'star_count': 0,
    });
    if (page['are_limits_exceeded'] == true) return null;
    if (page['search_limits'] case final Json limits) {
      searches = _searches(limits);
    }
    posts.addAll((page['messages'] as List).cast<Json>());
    final last = next;
    next = page['next_offset'] as String? ?? '';
    if (next.isEmpty || next == last || songsFrom(posts).isNotEmpty) break;
  }
  final songs = songsFrom(posts);
  final chats = await Future.wait([
    for (final id in {for (final song in songs) song.chatId})
      _chat(call, id).then((c) => c, onError: (Object _) => null),
  ]);
  return (
    songs: songs,
    chats: [...chats.nonNulls],
    next: next,
    searches: searches,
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

/// Contacts who have music on their profile, as they are found.
Stream<Chat> friendsWithSongs(
  Invoke call, {
  Duration gap = const Duration(milliseconds: 150),
}) async* {
  final contacts = await call({'@type': 'getContacts'});
  for (final id in (contacts['user_ids'] as List).cast<int>()) {
    Chat? friend;
    try {
      final info = await call({'@type': 'getUserFullInfo', 'user_id': id});
      if (info['first_profile_audio'] != null) {
        await call({
          '@type': 'createPrivateChat',
          'user_id': id,
          'force': false,
        }).then((_) {}, onError: (Object _) {});
        friend = await _chat(call, id);
      }
    } on FloodWait {
      return;
    } catch (_) {
      // Perhaps a deleted account.
    }
    if (friend != null) yield friend;
    await Future<void>.delayed(gap);
  }
}

Future<Joined> joinChat(Invoke call, int chat) async {
  final result = await call({'@type': 'joinChat', 'chat_id': chat});
  return switch (result['@type']) {
    'chatJoinResultSuccess' || 'ok' => Joined.yes,
    'chatJoinResultRequestSent' => Joined.asked,
    _ => Joined.no,
  };
}
