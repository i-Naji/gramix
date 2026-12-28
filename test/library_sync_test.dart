import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/telegram/song.dart';

import 'fake_client.dart';
import 'songs.dart';

void main() {
  test('the search for songs waits while you ask for something', () async {
    final library = Library(LibraryDb(NativeDatabase.memory()));
    addTearDown(library.close);
    var now = DateTime(2026);
    final client = FakeClient()
      ..chatList = [1]
      ..history[1] = {
        0: (songs: [song(1)], next: 0, total: 1),
      };
    final sync = LibrarySync(library, busy: () => false, clock: () => now);
    final answer = Completer<int>();
    final question = sync.first(() => answer.future);
    sync.start(client);
    addTearDown(sync.detach);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(client.log, isNot(contains('history 1 0')));
    answer.complete(7);
    expect(await question, 7);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(client.log, isNot(contains('history 1 0')));
    now = now.add(const Duration(seconds: 3));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(client.log, contains('history 1 0'));
  });

  test('a chat you open has its first songs at once', () async {
    final library = Library(LibraryDb(NativeDatabase.memory()));
    addTearDown(library.close);
    await library.save([], chats: const [Chat(1, 'One')]);
    final client = FakeClient()
      ..listing = Completer()
      ..chatList = [1]
      ..history[1] = {
        0: (songs: [song(9), song(8)], next: 8, total: 9),
      };
    final sync = LibrarySync(library, busy: () => false)..start(client);
    addTearDown(sync.detach);
    await sync.freshen(1);
    expect(await library.depthNow(1), (
      from: 8,
      kept: 2,
      total: 9,
      keepAll: false,
    ));
  });
}
