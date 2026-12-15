import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/covers.dart';
import 'package:gramix/data/telegram/telegram.dart';

void main() {
  Song song(int? cover) => Song(
    messageId: 1,
    size: 1,
    duration: 1,
    title: 'Song',
    mime: 'audio/mpeg',
    coverFileId: cover,
  );

  test('downloads the cover politely', () async {
    late Json asked;
    final covers = Covers((r) async {
      asked = r;
      return {
        'local': {'path': '/c/a b.jpg', 'is_downloading_completed': true},
      };
    });
    expect(await covers.file(song(12)), Uri.file('/c/a b.jpg'));
    expect((asked['@type'], asked['file_id']), ('downloadFile', 12));
    expect((asked['priority'], asked['synchronous']), (1, true));
  });

  test('no cover and a failed one are both nothing', () async {
    final broken = Covers((_) async => throw const Problem('gone'));
    expect(await broken.file(song(null)), isNull);
    expect(await broken.file(song(12)), isNull);
  });
}
