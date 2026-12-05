import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/playback/listening.dart';

import 'songs.dart';

void main() {
  void run(void Function(FakeAsync time, Listening it, List<int> heard) body) =>
      fakeAsync((time) {
        final heard = <int>[];
        final it = Listening(
          (song) => heard.add(song.messageId),
          clock: time.getClock(DateTime(2026)).now,
        );
        body(time, it, heard);
        it.stop();
      });

  final long = song(1, duration: 200), short = song(2, duration: 20);

  test('a song counts after half a minute of sound', () {
    run((time, it, heard) {
      it.update(long, playing: true);
      time.elapse(const Duration(seconds: 20));
      it.update(long, playing: false);
      time.elapse(const Duration(minutes: 5));
      expect(heard, isEmpty);
      it.update(long, playing: true);
      time.elapse(const Duration(seconds: 9));
      expect(heard, isEmpty);
      it.update(long, playing: true);
      time.elapse(const Duration(seconds: 2));
      expect(heard, [1]);
      it
        ..update(long, playing: false)
        ..update(long, playing: true);
      time.elapse(const Duration(minutes: 2));
      expect(heard, [1]);
    });
  });

  test('half of a short song is enough, a skipped one does not count', () {
    run((time, it, heard) {
      it.update(long, playing: true);
      time.elapse(const Duration(seconds: 25));
      it.update(short, playing: true);
      time.elapse(const Duration(seconds: 11));
      expect(heard, [2]);
    });
  });

  test('a song on repeat counts every time', () {
    run((time, it, heard) {
      for (var i = 0; i < 3; i++) {
        it.update(long, playing: true, at: Duration.zero);
        time.elapse(const Duration(seconds: 40));
        it.update(long, playing: true, at: const Duration(seconds: 40));
        time.elapse(const Duration(seconds: 160));
      }
      expect(heard, [1, 1, 1]);
    });
  });
}
