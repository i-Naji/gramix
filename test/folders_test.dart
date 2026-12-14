import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

class _Slow extends FakeClient {
  final chats = Completer<List<int>>();
  @override
  Future<List<int>> folderChats(int folder) {
    asks++;
    return chats.future;
  }

  int asks = 0;
}

void main() {
  test('a folder is loaded until Telegram has no more', () async {
    var loads = 0;
    final chats = await chatsIn((request) async {
      expect(request['chat_list'], {
        '@type': 'chatListFolder',
        'chat_folder_id': 3,
      });
      if (request['@type'] == 'getChats') {
        return {
          'chat_ids': [1, 2],
        };
      }
      if (++loads == 3) throw const NotFound();
      return {'@type': 'ok'};
    }, 3);
    expect(loads, 3);
    expect(chats, [1, 2]);
  });

  test('folders have a name', () {
    expect(
      foldersFrom({
        'chat_folders': [
          {
            'id': 2,
            'name': {
              'text': {'text': 'Music'},
            },
          },
        ],
      }),
      [(id: 2, name: 'Music')],
    );
  });

  test('the folders follow what changes in Telegram', () async {
    final library = Library(LibraryDb(NativeDatabase.memory()));
    final client = FakeClient()
      ..folders = [(id: 2, name: 'Music')]
      ..inFolder[2] = [1];
    await library.save([song(1)], chats: const [Chat(1, 'Tapes')]);
    final sync = LibrarySync(library, busy: () => false)..start(client);
    addTearDown(sync.close);
    await pumpEventQueue();
    await sync.findFolders();
    expect((await library.folders().first).single.name, 'Music');

    client.folders = [(id: 2, name: 'Night music')];
    client.posts.add({'@type': 'updateChatFolders'});
    await pumpEventQueue();
    await sync.findFolders();
    expect((await library.folders().first).single.name, 'Night music');

    client.inFolder.clear();
    await sync.findFolders();
    expect(await library.folders().first, hasLength(1));
  });

  test('a new connection asks again when the last one got no answer', () async {
    final library = Library(LibraryDb(NativeDatabase.memory()));
    await library.save([song(1)], chats: const [Chat(1, 'Tapes')]);
    final old = _Slow()..folders = [(id: 2, name: 'Music')];
    final sync = LibrarySync(library, busy: () => false)..start(old);
    addTearDown(sync.close);
    await pumpEventQueue();
    await sync.detach();
    sync.start(
      FakeClient()
        ..folders = [(id: 2, name: 'Night music')]
        ..inFolder[2] = [1],
    );
    await pumpEventQueue();
    old.chats.completeError(const Problem('Closed.'));
    await pumpEventQueue();
    expect((await library.folders().first).single.name, 'Night music');
  });

  test('folders that got no answer are asked for when it is back', () async {
    final library = Library(LibraryDb(NativeDatabase.memory()));
    await library.save([song(1)], chats: const [Chat(1, 'Tapes')]);
    final client = FakeClient()..folders = [(id: 2, name: 'Music')];
    final sync = LibrarySync(library, busy: () => false)..start(client);
    addTearDown(sync.close);
    await pumpEventQueue();
    expect(await library.folders().first, isEmpty);
    client.inFolder[2] = [1];
    sync.online();
    await pumpEventQueue();
    expect(await library.folders().first, hasLength(1));
  });

  test(
    'a connection that comes back while it asks makes it ask again',
    () async {
      final library = Library(LibraryDb(NativeDatabase.memory()));
      final client = _Slow()..folders = [(id: 2, name: 'Music')];
      final sync = LibrarySync(library, busy: () => false)..start(client);
      addTearDown(sync.close);
      await pumpEventQueue();
      expect(client.asks, 1);
      sync.online();
      client.chats.completeError(const Problem('Lost.'));
      await pumpEventQueue();
      expect(client.asks, 2);
    },
  );
}
