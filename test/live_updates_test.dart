import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/live_updates.dart';
import 'package:gramix/data/telegram/telegram.dart';

import 'fake_client.dart';
import 'songs.dart';

Json audio(int id, {int chat = 1, String title = 'New'}) => {
  '@type': 'message',
  'id': id,
  'chat_id': chat,
  'date': 100 + id,
  'content': {
    '@type': 'messageAudio',
    'audio': {
      'title': title,
      'duration': 1,
      'audio': {
        'id': id,
        'size': 9,
        'remote': {'id': 'r$id', 'unique_id': 'u$chat-$id'},
      },
    },
  },
};

Json text(int id) => {
  '@type': 'message',
  'id': id,
  'chat_id': 1,
  'date': 1,
  'content': {'@type': 'messageText'},
};

void main() {
  late Library library;
  late FakeClient client;
  late LiveUpdates live;
  late int fresh;
  setUp(() {
    library = Library(LibraryDb(NativeDatabase.memory()));
    client = FakeClient();
    fresh = 0;
    live = LiveUpdates(client, library, onNewChat: () => fresh++)..start();
    addTearDown(() async {
      await live.stop();
      await library.close();
    });
  });

  Future<List<String>> after(Json update) async {
    client.posts.add(update);
    await pumpEventQueue();
    await live.settled;
    return [for (final s in await library.page()) '${s.key} ${s.title}'];
  }

  test('a new song shows up, with its chat', () async {
    expect(await after({'@type': 'updateNewMessage', 'message': audio(5)}), [
      '1:5 New',
    ]);
    expect(await library.chatIds(), {1});
    expect(await library.unfinished(), [(id: 1, from: 0)]);
    await after({'@type': 'updateNewMessage', 'message': audio(6)});
    expect(fresh, 1);
  });

  test('other posts change nothing', () async {
    expect(
      await after({'@type': 'updateNewMessage', 'message': text(5)}),
      isEmpty,
    );
    expect(client.log, isEmpty);
  });

  test('secret chats and unsent posts stay out', () async {
    client.secret.add(3);
    expect(
      await after({'@type': 'updateNewMessage', 'message': audio(5, chat: 3)}),
      isEmpty,
    );
    expect(
      await after({
        '@type': 'updateNewMessage',
        'message': audio(6)
          ..['sending_state'] = {'@type': 'messageSendingStatePending'},
      }),
      isEmpty,
    );
    expect(
      await after({
        '@type': 'updateMessageSendSucceeded',
        'message': audio(7),
        'old_message_id': 6,
      }),
      ['1:7 New'],
    );
  });

  test('only a real delete removes a song', () async {
    await library.save([song(1), song(2)]);
    Json delete({required bool real, required bool cache}) => {
      '@type': 'updateDeleteMessages',
      'chat_id': 1,
      'message_ids': [1],
      'is_permanent': real,
      'from_cache': cache,
    };
    expect(await after(delete(real: false, cache: true)), hasLength(2));
    expect(await after(delete(real: true, cache: true)), hasLength(2));
    expect(await after(delete(real: true, cache: false)), ['1:2 Song 2']);
  });

  test('an edit changes the song, or takes it out', () async {
    await library.save([song(1)]);
    client.replies['getMessage'] = audio(1, title: 'Better');
    Json edit(Json message) => {
      '@type': 'updateMessageContent',
      'chat_id': 1,
      'message_id': 1,
      'new_content': message['content'],
    };
    expect(await after(edit(audio(1))), ['1:1 Better']);
    expect(await after(edit(text(1))), isEmpty);
  });

  test('one failure does not stop the next update', () async {
    client.answer = const Problem('no');
    await after({
      '@type': 'updateMessageContent',
      'chat_id': 1,
      'message_id': 1,
      'new_content': audio(1)['content'],
    });
    expect(await after({'@type': 'updateNewMessage', 'message': audio(5)}), [
      '1:5 New',
    ]);
  });

  test('new views and reactions reach the song', () async {
    await after({'@type': 'updateNewMessage', 'message': audio(5)});
    await after({
      '@type': 'updateMessageInteractionInfo',
      'chat_id': 1,
      'message_id': 5,
      'interaction_info': {'view_count': 7},
    });
    expect((await library.page()).single.fame.views, 7);
  });
}
