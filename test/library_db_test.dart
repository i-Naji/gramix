import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart';
import 'package:gramix/data/telegram/song.dart';

import 'songs.dart';

void main() {
  test('songs are still there after closing the file', () async {
    final folder = await Directory.systemTemp.createTemp('gramix-library-');
    addTearDown(() => folder.delete(recursive: true));
    LibraryDb open() =>
        LibraryDb(NativeDatabase(File('${folder.path}/library.sqlite')));

    var db = open();
    await db
        .into(db.songs)
        .insert(
          SongsCompanion.insert(
            chat: -100,
            message: 7,
            uniqueId: 'u',
            remoteId: 'r',
            title: 'Surf',
            artist: 'Sea',
            mime: 'audio/mpeg',
            size: 10,
            duration: 3,
            date: 1700000000,
            words: 'surf sea',
            listed: true,
          ),
        );
    await db.close();
    db = open();
    expect((await db.select(db.songs).getSingle()).title, 'Surf');
    await db.close();
  });

  test('songs that are added show up right after', () async {
    final folder = await Directory.systemTemp.createTemp('gramix-library-');
    addTearDown(() => folder.delete(recursive: true));
    final library = Library(LibraryDb.open(folder.path));
    final all = Completer<void>();
    final counting = library.count().listen((count) {
      if (count == 20) all.complete();
    });
    for (var i = 0; i < 20; i++) {
      await library.save([song(i)], chats: const [Chat(1, 'One')]);
      expect(await library.page(), hasLength(i + 1));
    }
    await all.future.timeout(const Duration(seconds: 15));
    await counting.cancel();
    await library.close();
  });
}
