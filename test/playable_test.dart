import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/playable.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/data/telegram/telegram_bytes.dart';

import 'fake_client.dart';

Json message(int file) => {
  'chat_id': 7,
  'id': 8,
  'content': {
    '@type': 'messageAudio',
    'audio': {
      'title': 'Song',
      'duration': 60,
      'audio': {
        'id': file,
        'size': 100,
        'remote': {'id': 'remote', 'unique_id': 'unique'},
      },
    },
  },
};

void main() {
  final fresh = songsFrom([message(31)]).single;
  final saved = Song.fromJson(fresh.toJson());

  group('finding a saved song again', () {
    Future<Song?> find(Map<String, FutureOr<Json> Function()> replies) =>
        refreshSong((r) async => replies[r['@type']]!(), saved);

    test('through its post', () async {
      final song = await find({
        'getChat': () => {},
        'getMessage': () => message(44),
      });
      expect((song?.fileId, song?.key), (44, saved.key));
    });

    test('a deleted post is gone', () async {
      expect(
        await find({
          'getChat': () => {},
          'getMessage': () => throw const NotFound(),
        }),
        isNull,
      );
    });

    test('through its file when the chat is out of reach', () async {
      final song = await find({
        'getChat': () => throw const Problem('Chat not found'),
        'getRemoteFile': () => {'id': 55},
      });
      expect((song?.fileId, song?.title), (55, 'Song'));
    });

    test('a slow connection is not a deleted post', () async {
      await expectLater(
        find({
          'getChat': () => {},
          'getMessage': () => throw TimeoutException('slow'),
          'getRemoteFile': () => throw const Problem('no'),
        }),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  test('a fresh song opens without asking', () async {
    final client = FakeClient();
    final bytes = await playable(() => client, fresh).open();
    expect((bytes as TelegramBytes).song.fileId, 31);
    expect(client.log, isEmpty);
  });

  test('a saved song looks up its file once', () async {
    final client = FakeClient()..fresh = fresh;
    final item = playable(() => client, saved);
    final bytes = await item.open();
    await item.cover!();
    expect((bytes as TelegramBytes).song.fileId, 31);
    expect(client.log.where((e) => e == 'refresh').length, 1);
  });

  test('a post that has another song now is not played in its place', () async {
    final client = FakeClient()..fresh = fresh;
    var gone = 0;
    final old = Song.fromJson({...saved.toJson(), 'unique': 'old'});
    expect(old.uniqueId, 'old');
    await expectLater(
      playable(() => client, old, onGone: () => gone++).open(),
      throwsA(isA<SongGone>()),
    );
    expect(gone, 0);
  });

  group('a song without a post', () {
    final alone = Song.fromJson({...saved.toJson(), 'message': -1});
    Future<Song?> find(Object chat) => refreshSong(
      (r) async => switch (r['@type']) {
        'getRemoteFile' => {'id': 5},
        _ => chat is Json ? chat : throw chat,
      },
      alone,
    );

    test('can be saved unless its chat is protected', () async {
      expect((await find(<String, dynamic>{}))?.canSave, isTrue);
      final locked = await find(<String, dynamic>{
        'has_protected_content': true,
      });
      expect((locked?.fileId, locked?.canSave), (5, false));
    });

    test('still plays when we can\'t tell', () async {
      final song = await find(TimeoutException('slow'));
      expect((song?.fileId, song?.canSave), (5, null));
    });

    test('says that the connection is slow', () async {
      await expectLater(
        refreshSong(
          (r) async => r['@type'] == 'getRemoteFile'
              ? throw TimeoutException('slow')
              : {},
          alone,
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('keeps its cover for as long as the connection', () async {
      final first = FakeClient(), second = FakeClient();
      first.replies['getUserProfileAudios'] = {
        'audios': [
          {
            ...message(31)['content']['audio'] as Json,
            'album_cover_thumbnail': {
              'file': {'id': 77},
            },
          },
        ],
      };
      final song = (await profileSongs(first.call, 7)).songs.single;
      for (final (client, covers) in [(first, 1), (second, 0)]) {
        client.fresh = song.withFile(5);
        await playable(() => client, song.withFile(0)).cover!();
        expect(client.asked('downloadFile'), hasLength(covers));
      }
    });
  });

  test('a file without a name of its own is known by its size', () async {
    final old = Song.fromJson({...saved.toJson(), 'unique': '', 'size': 99});
    await expectLater(
      playable(() => FakeClient()..fresh = fresh, old).open(),
      throwsA(isA<SongGone>()),
    );
    final same = Song.fromJson({...saved.toJson(), 'unique': ''});
    expect(
      await playable(() => FakeClient()..fresh = fresh, same).open(),
      isA<TelegramBytes>(),
    );
  });

  test('a saved song without a post is gone', () async {
    await expectLater(
      playable(FakeClient.new, saved).open(),
      throwsA(isA<SongGone>()),
    );
  });

  test('a song from a chat that is not loaded opens the chat first', () async {
    for (final (chat, request, field, id) in [
      (77, 'createPrivateChat', 'user_id', 77),
      (-45, 'createBasicGroupChat', 'basic_group_id', 45),
      (-1001234567890, 'createSupergroupChat', 'supergroup_id', 1234567890),
    ]) {
      final asked = <Json>[];
      final found = await refreshSong(
        (r) async {
          asked.add(r);
          return switch (r['@type']) {
            'getChat' => throw const Problem('Chat not found'),
            'getMessage' => {
              'id': 5,
              'chat_id': chat,
              'content': {
                '@type': 'messageAudio',
                'audio': {
                  'audio': {'id': 31, 'size': 9},
                },
              },
            },
            _ => {'@type': 'chat'},
          };
        },
        Song(
          chatId: chat,
          messageId: 5,
          size: 9,
          duration: 1,
          title: 'x',
          mime: 'audio/mpeg',
        ),
      );
      expect(found?.fileId, 31);
      expect(asked[1]['@type'], request);
      expect(asked[1][field], id);
    }
  });

  test('a deleted song is reported once it is noticed', () async {
    var gone = 0;
    final item = playable(
      FakeClient.new,
      const Song(
        chatId: 1,
        messageId: 1,
        size: 1,
        duration: 1,
        title: 'x',
        mime: 'audio/mpeg',
      ),
      onGone: () => gone++,
    );
    await expectLater(() async => item.open(), throwsA(isA<SongGone>()));
    expect(gone, 1);
  });

  test('a song waits for the connection, and survives a new one', () async {
    final wait = Completer<TelegramClient>();
    FutureOr<TelegramClient> now = wait.future;
    final item = playable(() => now, saved);
    final opening = Future.value(item.open());
    final first = FakeClient()..fresh = fresh;
    wait.complete(first);
    await opening;
    now = FakeClient()..fresh = fresh.withFile(99);
    expect(((await item.open()) as TelegramBytes).song.fileId, 99);
  });
}
