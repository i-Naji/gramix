import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/features/find/far_songs.dart';

import 'songs.dart';

void main() {
  test('goes on through pages without a song', () async {
    final asked = <int>[];
    final list = FarSongs((from) async {
      asked.add(from);
      return switch (from) {
        0 => (songs: <Song>[], next: 90, total: null),
        90 => (songs: <Song>[], next: 80, total: null),
        80 => (songs: [song(3)], next: 70, total: null),
        _ => (songs: <Song>[], next: 0, total: null),
      };
    });
    await list.more();
    expect(asked, [0, 90, 80]);
    expect(list.songs, hasLength(1));
    expect(list.ended, isFalse);
    await list.more();
    expect(list.ended, isTrue);
  });

  test('stops looking after a while, and can go on', () async {
    var asked = 0;
    final list = FarSongs((from) async {
      asked++;
      return (songs: <Song>[], next: 1000 - asked, total: null);
    });
    await list.more();
    expect(asked, 10);
    expect((list.loaded, list.ended), (true, false));
    await list.more();
    expect(asked, 20);
  });
}
