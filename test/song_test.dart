import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/song.dart';

Map<String, dynamic> message({bool cover = true}) => {
  'chat_id': -1001234567890,
  'id': 77594624,
  'content': {
    '@type': 'messageAudio',
    'audio': {
      'title': 'کوچه‌های باران',
      'performer': 'گروه نسیم',
      'file_name': 'track.mp3',
      'duration': 304,
      if (cover) 'album_cover_minithumbnail': {'data': 'AQID'},
      if (cover)
        'album_cover_thumbnail': {
          'file': {'id': 12},
        },
      'audio': {
        'id': 9,
        'size': 5000000,
        'remote': {'id': 'remote-id', 'unique_id': 'unique-id'},
      },
    },
  },
};

void main() {
  test('a song remembers the post it came from', () {
    final song = songsFrom([message()]).single;
    expect(song.key, '-1001234567890:77594624');
    expect((song.fileId, song.coverFileId), (9, 12));
    expect((song.remoteId, song.uniqueId), ('remote-id', 'unique-id'));
    expect(song.tinyCover, [1, 2, 3]);
    expect(song.mime, 'audio/mpeg');
  });

  test('a song without a cover, or with a broken one, still plays', () {
    final plain = songsFrom([message(cover: false)]).single;
    expect(plain.tinyCover, isNull);
    expect(plain.coverFileId, isNull);
    final odd = message();
    odd['content']['audio']['album_cover_minithumbnail'] = {'data': '%%%'};
    expect(songsFrom([odd]).single.tinyCover, isNull);
  });

  test('views and reactions are counted, with the most used one', () {
    Map<String, dynamic> reaction(Map<String, dynamic> type, int count) => {
      'type': type,
      'total_count': count,
    };
    final post = message()
      ..['interaction_info'] = {
        'view_count': 12400,
        'reactions': {
          'reactions': [
            reaction({'@type': 'reactionTypeCustomEmoji'}, 90),
            reaction({'@type': 'reactionTypeEmoji', 'emoji': '🔥'}, 10),
            reaction({'@type': 'reactionTypeEmoji', 'emoji': '👍'}, 40),
          ],
        },
      };
    expect(songsFrom([post]).single.fame, (
      views: 12400,
      reactions: 140,
      emoji: '👍',
    ));
    expect(songsFrom([message()]).single.fame, noFame);
  });

  test('saved songs leave out ids that change every session', () {
    final song = songsFrom([message()]).single;
    final text = jsonEncode(song.toJson());
    final back = Song.fromJson(jsonDecode(text) as Map<String, dynamic>);
    expect(back.key, song.key);
    expect((back.title, back.artist), (song.title, song.artist));
    expect((back.size, back.duration, back.mime), (5000000, 304, 'audio/mpeg'));
    expect((back.remoteId, back.uniqueId), ('remote-id', 'unique-id'));
    expect(back.tinyCover, [1, 2, 3]);
    expect((back.fileId, back.coverFileId), (0, null));
    expect(back.withFile(31).fileId, 31);
    expect(back.withFile(31).key, song.key);
  });
}
