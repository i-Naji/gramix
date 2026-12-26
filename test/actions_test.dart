import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

const channel = -1000000000007, room = -1000000000008, me = 9;

Json post(int id, {String? file}) => {
  'id': id,
  'chat_id': channel,
  'content': {
    '@type': 'messageAudio',
    'audio': {
      'title': 'Pine',
      'audio': {
        'id': 1,
        'size': 5,
        'remote': {'id': 'r', 'unique_id': file ?? 'u$channel-$id'},
      },
    },
  },
};

void main() {
  late FakeClient client;
  final pine = song(4, chat: channel, title: 'Pine');
  setUp(() {
    client = FakeClient()
      ..answers['getChat'] = ((r) => {
        'id': r['chat_id'],
        'title': 'Chat ${r['chat_id']}',
        'type': (r['chat_id'] as int) > 0
            ? {'@type': 'chatTypePrivate', 'user_id': r['chat_id']}
            : {
                '@type': 'chatTypeSupergroup',
                'supergroup_id': -(r['chat_id'] as int) - 1000000000000,
                'is_channel': r['chat_id'] == channel,
              },
      })
      ..answers['getMe'] = ((_) => {'id': me})
      ..answers['getMessage'] = ((r) => post(r['message_id'] as int));
  });

  group('reactions', () {
    Json choice(String emoji, {bool premium = false}) => {
      'type': {'@type': 'reactionTypeEmoji', 'emoji': emoji},
      'needs_premium': premium,
    };

    test('offers each emoji once, without the ones that cost', () async {
      client.answers['getMessageAvailableReactions'] = (_) => {
        'top_reactions': [
          choice('❤'),
          choice('🔥'),
          choice('💎', premium: true),
          {
            'type': {'@type': 'reactionTypePaid'},
          },
        ],
        'recent_reactions': [choice('🔥')],
        'popular_reactions': [choice('👍'), choice('❤')],
        'are_tags': false,
      };
      final choices = await reactionChoices(client.call, pine);
      expect(choices.emoji, ['❤', '🔥', '👍']);
      expect(choices.tags, isFalse);
      expect(choices.problem, isNull);
    });

    test('do not go to a post that has another song now', () async {
      client.answers['getMessage'] = (_) => post(4, file: 'other');
      await expectLater(
        react(client.call, pine, '🔥', true),
        throwsA(isA<Problem>()),
      );
      await expectLater(
        writeComment(client.call, pine, 'Nice'),
        throwsA(isA<Problem>()),
      );
      expect(client.asked('addMessageReaction'), isEmpty);
      expect(client.asked('sendMessage'), isEmpty);
    });

    test('says why there are none', () async {
      client.answers['getMessageAvailableReactions'] = (_) => {
        'top_reactions': [choice('🔥')],
        'recent_reactions': <Json>[],
        'popular_reactions': <Json>[],
        'are_tags': false,
        'unavailability_reason': {'@type': 'reactionUnavailabilityReasonGuest'},
      };
      final choices = await reactionChoices(client.call, pine);
      expect(choices.emoji, isEmpty);
      expect(choices.problem, 'Join this group to react in it.');
    });

    test('are put on a post and taken off again', () async {
      await react(client.call, pine, '🔥', true);
      final on = client.asked('addMessageReaction').single;
      expect((on['chat_id'], on['message_id']), (channel, 4));
      expect(on['reaction_type'], {
        '@type': 'reactionTypeEmoji',
        'emoji': '🔥',
      });
      await react(client.call, pine, '🔥', false);
      expect(client.asked('removeMessageReaction'), hasLength(1));
    });
  });

  group('sending a song', () {
    test('forwards its post', () async {
      client.answers['getMessageProperties'] = (_) => {
        'can_be_forwarded': true,
      };
      client.answers['forwardMessages'] = (_) => {
        'messages': [
          {'id': 1},
        ],
      };
      expect(await sendSong(client.call, pine, me), (chat: me, id: 1));
      final sent = client.asked('forwardMessages').single;
      expect(sent['chat_id'], me);
      expect(sent['from_chat_id'], channel);
      expect(sent['message_ids'], [4]);
    });

    test('does not get around a chat that forbids it', () async {
      client.answers['getMessageProperties'] = (_) => {
        'can_be_forwarded': false,
      };
      await expectLater(
        sendSong(client.call, pine, me),
        throwsA(
          isA<Problem>().having(
            (p) => p.message,
            'message',
            contains('does not allow'),
          ),
        ),
      );
      expect(client.asked('forwardMessages'), isEmpty);
      expect(client.asked('sendMessage'), isEmpty);
    });

    test('does not send a post that has another song now', () async {
      client.answers['getMessage'] = (_) => post(4, file: 'other');
      client.answers['getMessageProperties'] = (_) => {
        'can_be_forwarded': true,
      };
      await expectLater(
        sendSong(client.call, pine, me),
        throwsA(isA<Problem>()),
      );
      expect(client.asked('forwardMessages'), isEmpty);
    });

    test('offers no group where you can\'t send music', () async {
      final status = <int, Json>{
        1: {'@type': 'chatMemberStatusMember'},
        2: {'@type': 'chatMemberStatusCreator'},
        3: {
          '@type': 'chatMemberStatusRestricted',
          'permissions': {'can_send_audios': false},
        },
      };
      client.answers['getChats'] = (_) => {
        'chat_ids': [for (final id in status.keys) -1000000000000 - id],
      };
      client.answers['getChat'] = (r) => {
        'id': r['chat_id'],
        'title': 'Group',
        'type': r['chat_id'] == me
            ? {'@type': 'chatTypePrivate', 'user_id': me}
            : {'@type': 'chatTypeSupergroup', 'is_channel': false},
        'permissions': {'can_send_audios': r['chat_id'] == -1000000000003},
      };
      client.answers['getSupergroup'] = (r) => {
        'status': status[r['supergroup_id']],
      };
      final chats = await placesToSend(client.call);
      expect([for (final c in chats) c.id], [me, -1000000000002]);
    });

    test('fails when Telegram forwarded nothing', () async {
      client.answers['getMessageProperties'] = (_) => {
        'can_be_forwarded': true,
      };
      client.answers['forwardMessages'] = (_) => {
        'messages': [null],
      };
      await expectLater(
        sendSong(client.call, pine, me),
        throwsA(isA<Problem>()),
      );
    });

    test('from a profile sends the file', () async {
      const song = Song(
        chatId: 5,
        messageId: 0,
        size: 1,
        duration: 60,
        title: 'Moon',
        artist: 'Raha',
        mime: 'audio/mpeg',
        remoteId: 'r1',
      );
      client.answers['sendMessage'] = (_) => {'id': 1};
      await sendSong(client.call, song, room);
      final sent = client.asked('sendMessage').single;
      expect(sent['chat_id'], room);
      final audio = sent['input_message_content']['audio'];
      expect(audio['audio'], {'@type': 'inputFileRemote', 'id': 'r1'});
      expect((audio['title'], audio['performer']), ('Moon', 'Raha'));
    });

    test('without its post is not sent on from a protected chat', () async {
      client.answers['getChat'] = (_) => {'has_protected_content': true};
      const song = Song(
        chatId: channel,
        messageId: -1,
        size: 1,
        duration: 60,
        title: 'Moon',
        mime: 'audio/mpeg',
        remoteId: 'r1',
      );
      await expectLater(
        sendSong(client.call, song, me),
        throwsA(isA<Problem>()),
      );
      expect(client.asked('sendMessage'), isEmpty);
    });

    test('offers Saved Messages first, and no channel of others', () async {
      const mine = -1000000000010;
      client.answers['getChats'] = (_) => {
        'chat_ids': [5, channel, mine, room, me],
      };
      client.answers['getSupergroup'] = (r) => {
        'status': r['supergroup_id'] == 10
            ? {
                '@type': 'chatMemberStatusAdministrator',
                'rights': {'can_post_messages': true},
              }
            : {'@type': 'chatMemberStatusMember'},
        'is_channel': r['supergroup_id'] != 8,
      };
      final chats = await placesToSend(client.call);
      expect([for (final c in chats) c.id], [me, 5, mine, room]);
      expect(chats.first.kind, ChatKind.saved);
    });

    test('finds a chat by name', () async {
      client.answers['searchChats'] = (r) => {
        'chat_ids': r['query'] == 'sa' ? [5] : <int>[],
      };
      final chats = await placesToSend(client.call, query: 'sa');
      expect([for (final c in chats) c.id], [5]);
    });
  });

  group('what was sent', () {
    late StreamController<Json> updates;
    setUp(() => updates = StreamController<Json>.broadcast(sync: true));
    Json update(String type, int id, {int chat = room}) => {
      '@type': 'updateMessageSend$type',
      'old_message_id': id,
      'message': {'id': id + 100, 'chat_id': chat},
    };
    Future<bool> send(int id, [List<Json> before = const []]) =>
        delivered(updates.stream, () async {
          before.forEach(updates.add);
          return (chat: room, id: id);
        }, patience: const Duration(milliseconds: 50));

    test('has arrived when Telegram says so, however fast', () async {
      expect(await send(7, [update('Succeeded', 7)]), isTrue);
      expect(updates.hasListener, isFalse);
    });

    test('failed when Telegram says so', () async {
      await expectLater(
        send(8, [update('Failed', 8)]),
        throwsA(isA<Problem>()),
      );
      final late = send(9);
      await pumpEventQueue();
      updates.add(update('Failed', 9));
      await expectLater(late, throwsA(isA<Problem>()));
    });

    test('failed when Telegram throws it away', () async {
      await expectLater(
        send(8, [
          {
            '@type': 'updateDeleteMessages',
            'chat_id': room,
            'message_ids': [8],
            'is_permanent': true,
          },
        ]),
        throwsA(isA<Problem>()),
      );
    });

    test('is not mixed up with another chat', () async {
      expect(await send(7, [update('Failed', 7, chat: channel)]), isFalse);
    });

    test('can still fail after an hour', () {
      fakeAsync((time) {
        Object? problem;
        delivered(updates.stream, () async => (chat: room, id: 7)).then(
          (_) {},
          onError: (Object error) {
            problem = error;
          },
        );
        time.elapse(const Duration(hours: 1));
        updates.add(update('Failed', 7));
        time.flushMicrotasks();
        expect(problem, isA<Problem>());
      });
    });

    test('can still fail after a slow start', () async {
      var slow = 0;
      final sending = delivered(
        updates.stream,
        () async => (chat: room, id: 7),
        slow: const Duration(milliseconds: 5),
        onSlow: () => slow++,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(slow, 1);
      updates.add(update('Failed', 7));
      await expectLater(sending, throwsA(isA<Problem>()));
    });

    test('does not wait for a connection that is closed', () async {
      final sending = delivered(
        updates.stream,
        () async => (chat: room, id: 7),
      );
      await pumpEventQueue();
      await updates.close();
      expect(await sending.timeout(const Duration(seconds: 1)), isFalse);
    });

    test('is on its way when Telegram says nothing', () async {
      expect(await send(7), isFalse);
    });
  });

  group('comments', () {
    Json comment(int id, Json content, {Json? from}) => {
      'id': id,
      'chat_id': room,
      'date': id,
      'is_outgoing': id == 3,
      'sender_id': from ?? {'@type': 'messageSenderUser', 'user_id': 5},
      'content': content,
    };
    Json text(String text) => {
      '@type': 'messageText',
      'text': {'text': text, 'entities': <Json>[]},
    };

    setUp(() {
      client
        ..answers['getMessageThread'] = ((_) => {
          'chat_id': room,
          'message_thread_id': 70,
          'messages': [comment(1, text('The post itself'))],
        })
        ..answers['getUser'] = ((r) => {
          'id': r['user_id'],
          'first_name': 'Sara',
          'last_name': 'K',
        })
        ..answers['getMessageThreadHistory'] = ((r) => {
          'messages': [
            if (r['from_message_id'] == 0) ...[
              comment(3, text('So good')),
              comment(
                2,
                {
                  '@type': 'messagePhoto',
                  'caption': {'text': ''},
                },
                from: {'@type': 'messageSenderChat', 'chat_id': channel},
              ),
              comment(1, text('The post itself')),
            ],
          ],
        });
    });

    test('come newest first, with who wrote them', () async {
      final page = await comments(client.call, pine);
      expect([for (final c in page.comments) c.text], ['So good', 'A photo']);
      expect(page.comments.first.from.title, 'Sara K');
      expect(page.comments.first.mine, isTrue);
      expect(page.comments.last.from.title, 'Chat $channel');
      expect(page.next, 1);
      final last = await comments(client.call, pine, from: page.next);
      expect(last.comments, isEmpty);
      expect(last.next, 0);
    });

    test('are sent to the thread of the post', () async {
      client.answers['sendMessage'] = (r) => comment(3, text('Nice'));
      final (:sent, comment: mine) = await writeComment(
        client.call,
        pine,
        ' Nice ',
      );
      expect(sent, (chat: room, id: 3));
      final asked = client.asked('sendMessage').single;
      expect(asked['chat_id'], room);
      expect(asked['topic_id'], {
        '@type': 'messageTopicThread',
        'message_thread_id': 70,
      });
      expect(asked['input_message_content']['text']['text'], 'Nice');
      expect(mine.text, 'Nice');
    });

    test('are sent even if we can\'t tell who we are', () async {
      client.answers['sendMessage'] = (r) => comment(3, text('Nice'));
      client.answers['getUser'] = (_) => TimeoutException('slow');
      final (:sent, comment: _) = await writeComment(client.call, pine, 'Nice');
      expect(sent.id, 3);
    });
  });

  group('tags in Saved Messages', () {
    test('that are pictures or not used are left out', () async {
      client.answers['getSavedMessagesTags'] = (_) => {
        'tags': [
          {
            'tag': {'@type': 'reactionTypeEmoji', 'emoji': '🎧'},
            'label': 'Study',
            'count': 3,
          },
          {
            'tag': {'@type': 'reactionTypeCustomEmoji', 'custom_emoji_id': '7'},
            'label': '',
            'count': 3,
          },
          {
            'tag': {'@type': 'reactionTypeEmoji', 'emoji': '🔥'},
            'label': 'Gone',
            'count': 0,
          },
        ],
      };
      expect(await savedTags(client.call), [
        (emoji: '🎧', name: 'Study', count: 3),
      ]);
    });

    test('find their songs', () async {
      client.answers['searchSavedMessages'] = (r) => {
        'messages': [
          {
            'id': 8,
            'chat_id': me,
            'content': {
              '@type': 'messageAudio',
              'audio': {
                'title': 'Pine',
                'audio': {'id': 1, 'size': 5},
              },
            },
          },
          {
            'id': 7,
            'chat_id': me,
            'content': {'@type': 'messageText'},
          },
        ],
        'next_from_message_id': 7,
      };
      final page = await taggedSongs(client.call, '🎧');
      expect(client.asked('searchSavedMessages').single['tag'], {
        '@type': 'reactionTypeEmoji',
        'emoji': '🎧',
      });
      expect(page.songs.single.title, 'Pine');
      expect(page.next, 7);
    });
  });
}
