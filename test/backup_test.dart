import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/backup.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

const far = -1000000000007, me = 9;

void main() {
  late Library library, other;
  late FakeClient client;
  late Directory folder;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('gramix-backup-');
    addTearDown(() => folder.delete(recursive: true));
    library = Library(LibraryDb(NativeDatabase.memory()));
    other = Library(LibraryDb(NativeDatabase.memory()));
    addTearDown(library.close);
    addTearDown(other.close);
    client = FakeClient()
      ..answers['getMe'] = ((_) => {'id': me})
      ..answers['getChat'] = ((r) => {'id': r['chat_id']});
    await library.save(
      [for (var i = 1; i < 6; i++) song(i, artist: 'Raha')],
      chats: const [Chat(1, 'Tapes', kind: ChatKind.group)],
    );
  });

  Future<int> fill() async {
    library.meet(const Chat(far, 'Far away', kind: ChatKind.channel));
    await library.like(song(2, artist: 'Raha'), true, at: 20);
    await library.like(song(8, chat: far, title: 'Pine'), true, at: 30);
    final list = await library.addPlaylist('Focus');
    for (final i in [3, 1, 2]) {
      await library.addTo(list, song(i, artist: 'Raha'));
    }
    return list;
  }

  Future<List<String>> inside(Library library, Within within) async => [
    for (final s in await library.page(within: within)) s.title,
  ];

  Json written(Json kept) => jsonDecode(jsonEncode(kept)) as Json;

  test('likes and playlists come back in a new library', () async {
    await fill();
    final kept = written(await keptOf(library));
    expect(countOf(kept), (likes: 2, playlists: 1));
    await putBack(other, kept);
    expect(await inside(other, const Within(liked: true)), ['Pine', 'Song 2']);
    final list = (await other.playlists().first).single;
    expect((list.name, list.songs), ('Focus', 3));
    expect(
      [
        for (final p in await (other.db.select(
          other.db.playlistSongs,
        )..orderBy([(p) => OrderingTerm.asc(p.position)])).get())
          p.file,
      ],
      ['u1-3', 'u1-1', 'u1-2'],
    );
    final pine = (await other.page(query: 'pine')).single;
    expect((pine.chatId, pine.messageId, pine.date), (far, 8, 8));
    expect((await other.chat(far))?.title, 'Far away');
  });

  test('what is there already stays, also when it is done twice', () async {
    await fill();
    final kept = written(await keptOf(library));
    await other.save([song(5), song(1)]);
    await other.like(song(5), true, at: 50);
    final mine = await other.addPlaylist('Focus');
    await other.addTo(mine, song(5));
    await other.addTo(mine, song(1));
    for (var i = 0; i < 2; i++) {
      await putBack(other, kept);
    }
    expect(await other.likes().first, {'u1-5', 'u1-2', 'u$far-8'});
    final list = (await other.playlists().first).single;
    expect((list.id, list.songs), (mine, 4));
    await other.like(song(2), true, at: 99);
    await putBack(other, kept);
    final likes = await other.db.select(other.db.likes).get();
    expect({for (final l in likes) l.file: l.date}['u1-2'], 99);
  });

  test('every post with a song goes along, also an older one', () async {
    library.meet(const Chat(far, 'Far away', kind: ChatKind.channel));
    final copy = Song.fromJson({
      ...song(2, artist: 'Raha').toJson(),
      'chat': far,
      'message': 40,
      'date': 1,
    });
    await library.like(copy, true, at: 20);
    final kept = written(await keptOf(library));
    expect(countOf(kept), (likes: 1, playlists: 0));
    await putBack(other, kept);
    expect(await other.page(within: const Within(liked: true)), hasLength(1));
    await other.remove(1, [2]);
    final left = await other.page(within: const Within(liked: true));
    expect((left.single.chatId, left.single.messageId), (far, 40));
  });

  test('two playlists with one name stay two', () async {
    for (final i in [1, 2]) {
      final list = await library.addPlaylist('Focus');
      await library.addTo(list, song(i, artist: 'Raha'));
    }
    final kept = written(await keptOf(library));
    for (var i = 0; i < 2; i++) {
      await putBack(other, kept);
      final lists = await other.playlists().first;
      expect(
        [for (final l in lists) (l.name, l.songs)],
        [('Focus', 1), ('Focus', 1)],
      );
    }
  });

  test('a file that is not a backup changes nothing', () async {
    for (final wrong in <Json>[
      {},
      {'gramix': 2},
      {'gramix': 1, 'songs': 'x'},
      {
        'gramix': 1,
        'songs': [
          {'chat': 1},
        ],
        'chats': <Json>[],
        'likes': <Json>[],
        'playlists': <Json>[],
      },
    ]) {
      await expectLater(putBack(other, wrong), throwsA(isA<Problem>()));
    }
    expect(await other.page(), isEmpty);
    expect(await other.playlists().first, isEmpty);
  });

  test('goes to Saved Messages, with links to far chats', () async {
    await fill();
    client.link = Uri.parse('https://t.me/faraway/8');
    late Json content;
    client.answers['sendMessage'] = (r) {
      content = r['input_message_content'] as Json;
      final path = content['document']['document']['path'] as String;
      final sent = jsonDecode(File(path).readAsStringSync()) as Json;
      expect(sent['chats'], [
        {'id': 1, 'title': 'Tapes', 'kind': 'group'},
        {
          'id': far,
          'title': 'Far away',
          'kind': 'channel',
          'link': 'https://t.me/faraway/8',
        },
      ]);
      expect(r['chat_id'], me);
      Future<void>.delayed(
        const Duration(milliseconds: 5),
        () => client.posts.add({
          '@type': 'updateMessageSendSucceeded',
          'old_message_id': 5,
          'message': {'id': 6, 'chat_id': me},
        }),
      );
      return {'id': 5};
    };
    await sendBackup(client, library, folder.path);
    expect(content['caption']['text'], contains('#gramix_backup'));
    expect(folder.listSync(), isEmpty);
  });

  test('an empty one is not sent', () async {
    await expectLater(
      sendBackup(client, library, folder.path),
      throwsA(isA<Problem>()),
    );
    expect(client.asked('sendMessage'), isEmpty);
  });

  test('the newest one that can be read is found again', () async {
    await fill();
    final file = File('${folder.path}/b.json')
      ..writeAsStringSync(jsonEncode(await keptOf(library)));
    Json document(int id, String path) => {
      'id': id,
      'date': id * 100,
      'content': {
        '@type': 'messageDocument',
        'document': {
          'document': {
            'id': id,
            'local': {'path': path, 'is_downloading_completed': true},
          },
        },
      },
    };
    final broken = File('${folder.path}/a.json')..writeAsStringSync('no');
    client.answers['searchChatMessages'] = (r) {
      expect((r['chat_id'], r['query']), (me, '#gramix_backup'));
      return {
        'messages': [
          {
            'id': 9,
            'content': {'@type': 'messageText'},
          },
          document(3, broken.path),
          document(2, file.path),
        ],
      };
    };
    client.answers['downloadFile'] = (r) =>
        document(
              r['file_id'] as int,
              r['file_id'] == 3 ? broken.path : file.path,
            )['content']['document']['document']
            as Json;
    final whole = client.answers['downloadFile']!;
    client.answers['downloadFile'] = (_) => {
      'id': 3,
      'local': {'path': '', 'is_downloading_completed': false},
    };
    await expectLater(lastBackup(client), throwsA(isA<Problem>()));
    client.answers['downloadFile'] = whole;
    final found = await lastBackup(client);
    expect(found?.date, 200);
    await restoreBackup(client, other, found!.kept);
    expect(await other.likes().first, hasLength(2));
    expect(client.asked('getMessageLinkInfo'), isEmpty);
    client.answers['searchChatMessages'] = (_) => {'messages': <Json>[]};
    expect(await lastBackup(client), isNull);
  });

  test('far chats are looked up by their link', () async {
    await fill();
    final kept = written(await keptOf(library));
    (kept['chats'] as List).last['link'] = 'https://t.me/faraway/8';
    client.answers['getMessageLinkInfo'] = (_) => const Problem('Gone.');
    await restoreBackup(client, other, kept);
    expect(
      client.asked('getMessageLinkInfo').single['url'],
      'https://t.me/faraway/8',
    );
    expect(await other.likes().first, hasLength(2));
  });
}
