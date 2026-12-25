import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// Answers like Telegram would, and remembers what was asked.
class Server {
  final log = <Json>[];
  final answers = <String, Object Function(Json)>{};
  Future<Json> call(Json request) async {
    log.add(request);
    final answer = answers[request['@type']]?.call(request);
    if (answer is Json) return answer;
    throw answer ?? const NotFound();
  }

  Iterable<Json> asked(String type) => log.where((r) => r['@type'] == type);
}

const channel = -1000000000007, room = -1000000000008, person = 5;

Json chat(int id) => {
  'id': id,
  'title': 'Chat $id',
  'type': id > 0
      ? {'@type': 'chatTypePrivate', 'user_id': id}
      : {
          '@type': 'chatTypeSupergroup',
          'supergroup_id': -id - 1000000000000,
          'is_channel': id == channel,
        },
};

Json audio(String title, {int file = 3}) => {
  'title': title,
  'performer': 'Raha',
  'duration': 60,
  'mime_type': 'audio/mpeg',
  'audio': {
    'id': file,
    'size': 9,
    'remote': {'id': 'r$title', 'unique_id': 'u$title'},
  },
};

Json post(int id, {String? song, int chat = channel}) => {
  'id': id,
  'chat_id': chat,
  'date': id,
  'content': song == null
      ? {'@type': 'messageText'}
      : {'@type': 'messageAudio', 'audio': audio(song)},
};

void main() {
  late Server server;
  setUp(() {
    server = Server();
    server.answers['getChat'] = (r) => chat(r['chat_id'] as int);
    server.answers['getSupergroup'] = (r) => {
      'member_count': 1200,
      'status': {
        '@type': r['supergroup_id'] == 7
            ? 'chatMemberStatusLeft'
            : 'chatMemberStatusMember',
      },
    };
  });

  test('finds public channels and groups, but no people', () async {
    server.answers['searchPublicChats'] = (r) => {
      'chat_ids': [channel, person, room],
    };
    final found = await findChats(server.call, 'night');
    expect(server.asked('searchPublicChats').single['query'], 'night');
    expect([for (final f in found) f.chat.id], [channel, room]);
    expect(found.first.chat.kind, ChatKind.channel);
    expect([for (final f in found) f.members], [1200, 1200]);
    expect([for (final f in found) f.joined], [false, true]);
  });

  test('one chat that is gone does not spoil the others', () async {
    server.answers['searchPublicChats'] = (r) => {
      'chat_ids': [channel, room],
    };
    server.answers['getChat'] = (r) =>
        r['chat_id'] == channel ? const NotFound() : chat(room);
    final found = await findChats(server.call, 'night');
    expect([for (final f in found) f.chat.id], [room]);
  });

  test('chats with music come before those without', () async {
    const quiet = -1000000000009;
    server.answers['searchPublicChats'] = (r) => {
      'chat_ids': [quiet, channel, room],
    };
    server.answers['getChatMessageCount'] = (r) {
      expect(r['filter'], {'@type': 'searchMessagesFilterAudio'});
      return switch (r['chat_id']) {
        quiet => {'count': 0},
        channel => {'count': 1292},
        _ => const Problem('Slow.'),
      };
    };
    final found = await findChats(server.call, 'night');
    expect([for (final f in found) f.chat.id], [channel, room, quiet]);
    expect([for (final f in found) f.songs], [1292, null, 0]);
  });

  test('similar channels', () async {
    server.answers['getChatSimilarChats'] = (r) => {
      'chat_ids': r['chat_id'] == channel ? [room] : <int>[],
    };
    final found = await similarChats(server.call, channel);
    expect(found.single.chat.id, room);
  });

  group('posts of all Telegram', () {
    final limits = {
      'daily_free_query_count': 10,
      'remaining_free_query_count': 3,
      'next_free_query_in': 0,
      'star_count': 10,
      'is_current_query_free': false,
    };

    test('never pay with Stars', () async {
      server.answers['searchPublicPosts'] = (r) => {
        'messages': [post(1, song: 'Pine'), post(2)],
        'next_offset': '',
        'search_limits': limits,
        'are_limits_exceeded': false,
      };
      final found = await findPosts(server.call, 'pine');
      expect(server.asked('searchPublicPosts').single['star_count'], 0);
      expect(found!.songs.single.title, 'Pine');
      expect(found.chats.single.id, channel);
      expect(found.searches?.left, 3);
    });

    test('go on until there are songs, as that costs nothing', () async {
      server.answers['searchPublicPosts'] = (r) => {
        'messages': [
          if (r['offset'] == 'b') post(3, song: 'Moon') else post(1),
        ],
        'next_offset': r['offset'] == '' ? 'b' : 'c',
        'are_limits_exceeded': false,
      };
      final found = await findPosts(server.call, 'moon');
      expect(found!.songs.single.title, 'Moon');
      expect(found.next, 'c');
      expect(server.asked('searchPublicPosts').length, lessThan(6));
    });

    test('are null when the free searches are used up', () async {
      server.answers['searchPublicPosts'] = (r) => {
        'messages': <Json>[],
        'next_offset': '',
        'are_limits_exceeded': true,
      };
      expect(await findPosts(server.call, 'moon'), isNull);
    });

    test('say how many searches are left', () async {
      server.answers['getPublicPostSearchLimits'] = (r) => {
        ...limits,
        'remaining_free_query_count': 0,
        'next_free_query_in': 3600,
      };
      final now = await postSearches(server.call, 'x');
      expect(now, (left: 0, wait: const Duration(hours: 1), free: false));
      server.answers['getPublicPostSearchLimits'] = (r) => {
        ...limits,
        'remaining_free_query_count': 0,
        'is_current_query_free': true,
      };
      expect((await postSearches(server.call, 'x')).free, isTrue);
    });
  });

  group('songs on a profile', () {
    test('are different from each other without a post', () async {
      server.answers['getUserProfileAudios'] = (r) => {
        'total_count': 2,
        'audios': [audio('Pine'), audio('Moon', file: 4)],
      };
      final (:songs, next: _, total: _) = await profileSongs(
        server.call,
        person,
      );
      expect([for (final s in songs) s.title], ['Pine', 'Moon']);
      expect(songs.first.chatId, person);
      expect(songs.first.key, isNot(songs.last.key));
      expect(hasLink(songs.first), isFalse);
      expect(songs.first.fileId, 3);
    });

    test('are not at their end while Telegram has more', () async {
      server.answers['getUserProfileAudios'] = (r) => {
        'audios': [
          if (r['offset'] == 0) ...[
            audio('Pine'),
            {
              'audio': {'id': 0, 'size': 0},
            },
          ],
        ],
      };
      final page = await profileSongs(server.call, person);
      expect((page.songs.length, page.next), (1, 2));
      expect((await profileSongs(server.call, person, offset: 2)).next, 0);
    });

    test('are found again by their file', () async {
      server.answers['getRemoteFile'] = (r) => {
        'id': r['remote_file_id'] == 'rPine' ? 44 : 0,
      };
      server.answers['getUserProfileAudios'] = (r) => {
        'audios': [audio('Pine')],
      };
      final song = (await profileSongs(server.call, person)).songs.single;
      final fresh = await refreshSong(server.call, song);
      expect(fresh?.fileId, 44);
      expect(server.asked('getMessage'), isEmpty);
    });

    test('come from the friends who have some', () async {
      server.answers['getContacts'] = (r) => {
        'user_ids': [5, 6, 7],
      };
      server.answers['getUserFullInfo'] = (r) => switch (r['user_id']) {
        5 => {'first_profile_audio': audio('Pine')},
        6 => const NotFound(),
        _ => {'first_profile_audio': null},
      };
      final friends = await friendsWithSongs(
        server.call,
        gap: Duration.zero,
      ).toList();
      expect([for (final f in friends) f.id], [5]);
    });

    test('are not asked for any longer when Telegram wants a break', () async {
      server.answers['getContacts'] = (r) => {
        'user_ids': [5, 6, 7],
      };
      server.answers['getUserFullInfo'] = (r) => r['user_id'] == 5
          ? {'first_profile_audio': audio('Pine')}
          : FloodWait(const Duration(seconds: 30));
      final friends = await friendsWithSongs(
        server.call,
        gap: Duration.zero,
      ).toList();
      expect([for (final f in friends) f.id], [5]);
      expect(server.asked('getUserFullInfo'), hasLength(2));
    });
  });

  group('joining', () {
    test('tells whether an admin has to agree', () async {
      server.answers['joinChat'] = (r) => {'@type': 'chatJoinResultSuccess'};
      expect(await joinChat(server.call, channel), Joined.yes);
      server.answers['joinChat'] = (r) => {
        '@type': 'chatJoinResultRequestSent',
      };
      expect(await joinChat(server.call, channel), Joined.asked);
      server.answers['joinChat'] = (r) => {
        '@type': 'chatJoinResultGuardBotApprovalRequired',
      };
      expect(await joinChat(server.call, channel), Joined.no);
    });
  });

  test('a page of newer songs starts with the nearest', () async {
    server.answers['searchChatMessages'] = (r) => {
      'messages': [for (var i = 9; i >= 5; i--) post(i, song: 'S$i')],
      'next_from_message_id': 5,
    };
    final page = await chatAudioPage(
      server.call,
      channel,
      from: 5,
      newer: true,
    );
    expect([for (final s in page.songs) s.messageId], [6, 7, 8, 9]);
    final asked = server.asked('searchChatMessages').single;
    expect((asked['offset'], asked['limit']), (-99, 100));
  });
}
