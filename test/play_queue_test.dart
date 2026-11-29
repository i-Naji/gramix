import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/playback/play_queue.dart';

List<String> items(PlayQueue<String> q) => [for (final e in q.entries) e.item];
int idOf(PlayQueue<String> q, String item) =>
    q.entries.firstWhere((e) => e.item == item).id;

void main() {
  const letters = ['a', 'b', 'c', 'd', 'e'];

  test('starts where you tapped', () {
    final q = PlayQueue.of(letters, start: 2);
    expect(q.current?.item, 'c');
    expect(q.upNext?.item, 'd');
    expect(items(q), letters);
  });

  test('an empty queue has nothing to play', () {
    final q = PlayQueue<String>.empty();
    expect(q.current, isNull);
    expect(q.upNext, isNull);
    expect(q.advance(), isNull);
    expect(q.skipPrevious(), isNull);
    expect(q.addLast('a').current?.item, 'a');
  });

  test('shuffle keeps the current song first and loses nothing', () {
    for (var seed = 0; seed < 20; seed++) {
      final q = PlayQueue.of(
        letters,
        start: 3,
      ).withShuffle(true, random: Random(seed));
      expect(q.current?.item, 'd');
      expect(q.index, 0);
      expect(items(q)..sort(), letters);
    }
  });

  test('shuffle off goes back to the original order', () {
    final q = PlayQueue.of(
      letters,
      start: 1,
      shuffle: true,
      random: Random(4),
    ).skipNext()!;
    final playing = q.current!.id;
    final back = q.withShuffle(false);
    expect(items(back), letters);
    expect(back.current?.id, playing);
  });

  test('songs added while shuffled survive turning shuffle off', () {
    final q = PlayQueue.of(
      ['a', 'b', 'c'],
      shuffle: true,
      random: Random(1),
    ).playNext('x').addLast('y').withShuffle(false);
    expect(items(q), ['a', 'x', 'y', 'b', 'c']);
  });

  test('repeat one replays by itself but next still moves on', () {
    final q = PlayQueue.of(letters).withRepeat(Repeat.one);
    expect(q.upNext?.id, q.current?.id);
    expect(q.advance()?.current?.item, 'a');
    expect(q.skipNext()?.current?.item, 'b');
  });

  test('repeat all wraps around both ways', () {
    final last = PlayQueue.of(letters, start: 4).withRepeat(Repeat.all);
    expect(last.upNext?.item, 'a');
    expect(last.advance()?.current?.item, 'a');
    expect(last.skipNext()?.current?.item, 'a');
    expect(last.jumpTo(last.entries.first.id).skipPrevious()?.index, 4);
  });

  test('repeat off stops after the last song', () {
    final last = PlayQueue.of(letters, start: 4);
    expect(last.upNext, isNull);
    expect(last.advance(), isNull);
    expect(last.skipNext(), isNull);
    expect(PlayQueue.of(letters).skipPrevious(), isNull);
  });

  test('the latest play next goes first', () {
    final q = PlayQueue.of(['a', 'z']).playNext('b').playNext('c');
    expect(items(q), ['a', 'c', 'b', 'z']);
  });

  test('two copies of a song are separate', () {
    final q = PlayQueue.of(['a', 'b']).addLast('b');
    final copies = q.entries.where((e) => e.item == 'b').toList();
    expect(copies[0].id, isNot(copies[1].id));
    final left = q.remove(copies[0].id);
    expect(items(left), ['a', 'b']);
    expect(left.entries.last.id, copies[1].id);
  });

  test('removing the current song moves to the one after it', () {
    final q = PlayQueue.of(letters, start: 1);
    expect(q.remove(q.current!.id).current?.item, 'c');
    final last = PlayQueue.of(letters, start: 4);
    expect(last.remove(last.current!.id).current?.item, 'd');
    final only = PlayQueue.of(['a']);
    expect(only.remove(only.current!.id).current, isNull);
  });

  test('removing the last song goes on at the start with repeat all', () {
    final q = PlayQueue.of(letters, start: 4).withRepeat(Repeat.all);
    expect(q.remove(q.current!.id).current?.item, 'a');
    expect(q.remove(idOf(q, 'b')).current?.item, 'e');
  });

  test('removing an earlier song keeps the current one', () {
    final q = PlayQueue.of(letters, start: 2);
    final left = q.remove(idOf(q, 'a'));
    expect(left.current?.item, 'c');
    expect(left.index, 1);
  });

  test('moving songs never changes what is playing', () {
    final q = PlayQueue.of(letters, start: 2);
    expect(items(q.move(0, 4)), ['b', 'c', 'd', 'e', 'a']);
    expect(q.move(0, 4).current?.item, 'c');
    expect(q.move(4, 0).current?.item, 'c');
    expect(items(q.move(2, 0)), ['c', 'a', 'b', 'd', 'e']);
    expect(q.move(2, 0).current?.item, 'c');
  });

  test('unknown ids and positions change nothing', () {
    final q = PlayQueue.of(letters, start: 2);
    expect(q.jumpTo(999).current?.item, 'c');
    expect(items(q.remove(999)), letters);
    expect(items(q.move(9, 0)), letters);
  });

  test('edits leave the old queue alone', () {
    final q = PlayQueue.of(letters);
    q.playNext('x');
    q.withShuffle(true);
    expect(items(q), letters);
    expect(() => q.entries.clear(), throwsUnsupportedError);
  });

  test('clearing leaves the current song and what came before', () {
    final q = PlayQueue.of(letters, start: 2).clearNext();
    expect(items(q), ['a', 'b', 'c']);
    expect(q.current?.item, 'c');
    final mixed = PlayQueue.of(letters, start: 2, shuffle: true).clearNext();
    expect(items(mixed.withShuffle(false)), ['c']);
    expect(PlayQueue<String>.empty().clearNext().entries, isEmpty);
  });

  group('songs added by hand', () {
    List<String> waiting(PlayQueue<String> q) => [
      for (final e in q.waiting) e.item,
    ];

    test('come right after this song, in the order they were added', () {
      final q = PlayQueue.of(letters, start: 1).addLast('x').addLast('y');
      expect(items(q), ['a', 'b', 'x', 'y', 'c', 'd', 'e']);
      expect(items(q.playNext('z')), ['a', 'b', 'z', 'x', 'y', 'c', 'd', 'e']);
      expect(waiting(q), ['x', 'y']);
      expect(waiting(q.skipNext()!), ['y']);
      expect(waiting(q.skipNext()!.skipNext()!), isEmpty);
    });

    test('stay next when you jump in the list or go back', () {
      final q = PlayQueue.of(letters, start: 1).addLast('x').addLast('y');
      final on = q.jumpTo(idOf(q, 'd'));
      expect(items(on), ['a', 'b', 'c', 'd', 'x', 'y', 'e']);
      expect(on.current?.item, 'd');
      final back = q.skipPrevious()!;
      expect(items(back), ['a', 'x', 'y', 'b', 'c', 'd', 'e']);
      expect(back.current?.item, 'a');
    });

    test('are skipped when you tap a later one of them', () {
      final q = PlayQueue.of(letters).addLast('x').addLast('y').addLast('z');
      final to = q.jumpTo(idOf(q, 'y'));
      expect(items(to), items(q));
      expect(waiting(to), ['z']);
    });

    test('are not mixed with the list by shuffle', () {
      for (var seed = 0; seed < 20; seed++) {
        final q = PlayQueue.of(
          letters,
          start: 1,
        ).addLast('x').addLast('y').withShuffle(true, random: Random(seed));
        expect(items(q).take(3), ['b', 'x', 'y']);
        expect(waiting(q), ['x', 'y']);
        final later = q.jumpTo(q.entries.last.id);
        final playing = later.current!.item;
        final plain = later.withShuffle(false);
        expect(plain.current?.item, playing);
        expect(waiting(plain), ['x', 'y']);
        expect(
          items(plain).where((i) => letters.contains(i)),
          letters,
          reason: 'seed $seed',
        );
      }
    });

    test('that were heard are mixed in like any other song', () {
      for (var seed = 0; seed < 20; seed++) {
        final q = PlayQueue.of(letters)
            .addLast('x')
            .skipNext()!
            .skipNext()!
            .withShuffle(true, random: Random(seed));
        expect(waiting(q), isEmpty);
        expect(items(q)..sort(), [...letters, 'x']);
      }
    });

    test('stay in front when the order turns around', () {
      final q = PlayQueue.of(letters, start: 1).addLast('x').addLast('y');
      expect(items(q.reversed()), ['e', 'd', 'c', 'b', 'x', 'y', 'a']);
      expect(q.reversed().current?.item, 'b');
    });

    test('are cleared apart from the list', () {
      final q = PlayQueue.of(letters, start: 1).addLast('x').addLast('y');
      expect(items(q.clearNext()), ['a', 'b', 'x', 'y']);
      expect(items(q.clearWaiting()), letters);
      expect(q.clearWaiting().current?.item, 'b');
    });

    test('change sides when they are dragged', () {
      final q = PlayQueue.of(letters).addLast('x').addLast('y');
      final joined = q.move(4, 2, added: true);
      expect(waiting(joined), ['x', 'c', 'y']);
      final left = q.move(1, 3, added: false);
      expect(items(left), ['a', 'y', 'b', 'x', 'c', 'd', 'e']);
      expect(waiting(left), ['y']);
      final edge = q.move(2, 2, added: false);
      expect(items(edge), items(q));
      expect(waiting(edge), ['x']);
    });

    test('go with you to another list', () {
      final old = PlayQueue.of(letters).addLast('x').addLast('y');
      final q = PlayQueue.of(['k', 'l'], start: 1).withWaitingOf(old);
      expect(items(q), ['k', 'l', 'x', 'y']);
      expect(waiting(q), ['x', 'y']);
      expect({for (final e in q.entries) e.id}, hasLength(4));
    });

    test('are known again after a restart', () {
      final q = PlayQueue.of(letters, start: 1, added: {2, 3});
      expect(waiting(q), ['c', 'd']);
    });
  });
}
