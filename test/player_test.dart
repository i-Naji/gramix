import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/mix.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/player/full_player.dart';
import 'package:gramix/ui/features/player/seek_bar.dart';
import 'package:gramix/ui/features/player/wave_bar.dart';

import 'fake_player.dart';
import 'songs.dart';

void main() {
  late ControlledPlayer player;
  late Playback audio;
  late Shelf shelf;

  Future<void> show(
    WidgetTester tester,
    String names, {
    int at = 0,
    Fame fame = noFame,
  }) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    player = ControlledPlayer()..duration = const Duration(seconds: 200);
    shelf = Shelf();
    audio = Playback(createPlayer: () => player);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackProvider.overrideWithValue(audio),
          sessionProvider.overrideWith(_Out.new),
          fameProvider.overrideWith((_, _) => Stream.value(fame)),
        ],
        child: MaterialApp(
          home: FullPlayer(
            audio,
            onClose: () {},
            onDrag: (_) {},
            onDragEnd: (_) {},
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await audio.playAll(shelf.songs(names), start: at);
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip(label));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.ancestor(
    of: find.byTooltip(label),
    matching: find.byType(IconButton),
  );
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<IconButton>(button(label)).onPressed != null;

  testWidgets('every button has a name and a big enough target', (
    tester,
  ) async {
    await show(tester, 'AB');
    for (final label in [
      'Turn shuffle on',
      'Previous',
      'Pause',
      'Next',
      'Repeat all',
      'Close the player',
    ]) {
      final size = tester.getSize(button(label));
      expect(size.shortestSide, greaterThanOrEqualTo(48), reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text does not break the names of the tools', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, 'AB');
    final label = tester.renderObject<RenderParagraph>(find.text('Queue'));
    final ends = label.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 5),
    );
    expect(ends.map((box) => box.top).toSet(), hasLength(1));
    expect(label.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the buttons do what they say', (tester) async {
    await show(tester, 'ABC');
    await tap(tester, 'Next');
    expect(find.text('B'), findsOneWidget);
    await tap(tester, 'Pause');
    expect(player.playing, isFalse);
    await tap(tester, 'Play');
    expect(player.playing, isTrue);
    await tap(tester, 'Turn shuffle on');
    expect(audio.playQueue.value.shuffled, isTrue);
    expect(find.byTooltip('Turn shuffle off'), findsOneWidget);
    await tap(tester, 'Repeat all');
    await tap(tester, 'Repeat one');
    expect(audio.playbackState.value.repeatMode, AudioServiceRepeatMode.one);
    await tap(tester, 'Turn repeat off');
    expect(find.byTooltip('Repeat all'), findsOneWidget);
  });

  testWidgets('the menu has the sleep timer, and the page says when it runs', (
    tester,
  ) async {
    await show(tester, 'AB');
    expect(find.text('Sleep timer'), findsNothing);
    await tap(tester, 'More');
    await tester.tap(find.text('Sleep timer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 minutes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Until '), findsOneWidget);
    await tester.tap(find.textContaining('Until '));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn the timer off'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Until '), findsNothing);
  });

  testWidgets('the menu has all of a long name', (tester) async {
    await show(tester, 'A');
    final name = 'A name that goes on and on ' * 6;
    await tester.runAsync(() async {
      await audio.playAll([
        (
          song: Song(
            messageId: 3,
            chatId: -1000000000005,
            size: 1,
            duration: 200,
            title: name,
            mime: 'audio/mpeg',
          ),
          open: shelf.song('A').open,
          cover: null,
        ),
      ]);
      await pumpEventQueue();
    });
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    final whole = tester.renderObject<RenderParagraph>(find.text(name).last);
    expect(whole.didExceedMaxLines, isFalse);
    expect(whole.size.height, greaterThan(60));
    expect(find.text('View in chat'), findsOneWidget);
  });

  testWidgets('the speed is chosen under the wave', (tester) async {
    await show(tester, 'AB');
    await tester.tap(find.text('1×'));
    await tester.pumpAndSettle();
    expect(find.text('The song takes 3:20.'), findsOneWidget);
    await tester.tap(find.text('1.5×'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(player.speed, 1.5);
    expect(find.text('The song takes 2:13 instead of 3:20.'), findsOneWidget);
    await tap(tester, 'Faster');
    expect(player.speed, 1.55);
    await tester.drag(find.byType(Slider), const Offset(600, 0));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(player.speed, 2.5);
    expect(enabled(tester, 'Faster'), isFalse);
  });

  testWidgets('a drag that outlives its chat changes nothing', (tester) async {
    await show(tester, 'A');
    final other = shelf.song('B');
    await tester.runAsync(
      () => audio.playNext((
        song: song(2, chat: 7),
        open: other.open,
        cover: null,
      )),
    );
    await tester.tap(find.text('1×'));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await finger.moveBy(const Offset(40, 0));
    await tester.pump();
    await tester.runAsync(audio.skipToNext);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    await finger.moveBy(const Offset(10, 0));
    await finger.up();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect((audio.speed.value, audio.usualSpeed), (1, 1));
  });

  testWidgets('ten seconds back and forward', (tester) async {
    await show(tester, 'AB');
    await tap(tester, 'Forward 10 seconds');
    await tap(tester, 'Forward 10 seconds');
    await tap(tester, 'Back 10 seconds');
    expect(player.position.inSeconds, 10);
  });

  testWidgets('a song that loads can be stopped and started again', (
    tester,
  ) async {
    await show(tester, 'ABC');
    player.loads.add(Completer());
    await tester.runAsync(() async {
      unawaited(audio.jumpTo(audio.playQueue.value.entries.last.id));
      await pumpEventQueue();
    });
    await tester.pump();
    expect(enabled(tester, 'Previous'), isTrue);
    await tester.tap(find.byTooltip('Cancel loading'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(audio.loading.value, isFalse);
    expect(find.text('C'), findsOneWidget);
    await tap(tester, 'Play');
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('the next song is shown, and a tap goes there', (tester) async {
    await show(tester, 'AB');
    expect(find.text('Up next'), findsOneWidget);
    await tester.ensureVisible(find.text('B'));
    await tester.tap(find.text('B'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(audio.playQueue.value.index, 1);
    expect(find.text('Up next'), findsNothing);
  });

  testWidgets('the time stands over the finger while it seeks', (tester) async {
    await show(tester, 'A');
    final wave = tester.getTopLeft(find.byType(WaveBar));
    final finger = await tester.startGesture(wave + const Offset(60, 24));
    await finger.moveBy(const Offset(40, 0));
    await finger.moveBy(const Offset(36, 0));
    await tester.pump();
    final times = find.text('1:40');
    expect(times, findsNWidgets(2));
    expect(tester.getBottomLeft(times.first).dy, lessThan(wave.dy + 24));
    expect(player.count('seek'), 0);
    await finger.up();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(player.count('seek'), 1);
  });

  testWidgets('holding next runs through the song', (tester) async {
    await show(tester, 'AB');
    final finger = await tester.startGesture(
      tester.getCenter(find.byTooltip('Next')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 2));
    expect(audio.position.inSeconds, greaterThan(10));
    expect(player.count('seek'), 0);
    await finger.up();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(player.count('seek'), 1);
    expect(audio.playQueue.value.index, 0);
  });

  testWidgets('the queue can be searched and turned around', (tester) async {
    await show(tester, 'ABC');
    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    await tap(tester, 'Search the queue');
    await tester.enterText(find.byType(TextField), 'c');
    await tester.pumpAndSettle();
    expect(find.text('B'), findsNothing);
    await tester.tap(find.text('C').last);
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(audio.playQueue.value.current?.item.song.title, 'C');
    await tap(tester, 'Turn the order around');
    expect(audio.playQueue.value.skipNext()?.current?.item.song.title, 'B');
  });

  testWidgets('next is off at the end unless the list repeats', (tester) async {
    await show(tester, 'AB', at: 1);
    expect(enabled(tester, 'Next'), isFalse);
    await tap(tester, 'Repeat all');
    expect(enabled(tester, 'Next'), isTrue);
  });

  testWidgets('time passing redraws only the seek bar', (tester) async {
    await show(tester, 'AB');
    final rebuilt = <Widget>[];
    debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e.widget);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    player.position = const Duration(seconds: 65);
    player.tick();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(find.text('1:05'), findsOneWidget);
    expect(rebuilt.whereType<Text>().map((t) => t.data), isNot(contains('A')));
    expect(rebuilt.whereType<IconButton>(), isEmpty);
  });

  testWidgets('the wave seeks by tap and by screen reader', (tester) async {
    await show(tester, 'A');
    final bar = find.byType(WaveBar);
    await tester.tapAt(tester.getTopLeft(bar) + const Offset(136, 24));
    player.tick();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(audio.position.inSeconds, closeTo(100, 2));
    final node = tester.getSemantics(find.bySemanticsLabel('Position').first);
    expect(node.value, startsWith('1:'));
  });

  testWidgets('a double tap of a screen reader does not seek', (tester) async {
    await show(tester, 'A');
    final node = tester.getSemantics(find.bySemanticsLabel('Position').first);
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.tap), isFalse);
  });

  testWidgets('large text cuts no time and no artist off', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(
      tester,
      'A',
      fame: (views: 376000, reactions: 87100, emoji: '👍'),
    );
    await tester.runAsync(() => audio.setSpeed(1.25));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final text in ['0:00', '3:20', 'Artist']) {
      final box = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      expect(
        box.size.width,
        greaterThanOrEqualTo(box.getMaxIntrinsicWidth(double.infinity)),
        reason: text,
      );
    }
  });

  group('a mixed song', () {
    const mix = Mix(
      from: Duration(seconds: 10),
      to: Duration(seconds: 190),
      into: Duration(seconds: 19),
      out: Duration(seconds: 172),
    );

    testWidgets('shows and seeks only in what is heard', (tester) async {
      await show(tester, 'A');
      expect(find.text('3:20'), findsOneWidget);
      audio.mix.value = mix;
      await tester.runAsync(() => audio.seek(const Duration(seconds: 100)));
      player.tick();
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      expect(find.text('3:00'), findsOneWidget);
      expect(find.text('1:30'), findsOneWidget);
      // The left end is where the song is first heard.
      final bar = tester.getRect(find.byType(WaveBar));
      await tester.tapAt(bar.topLeft + const Offset(0, 24));
      await tester.runAsync(pumpEventQueue);
      expect(audio.position.inSeconds, 10);
      await tester.tapAt(bar.topRight + const Offset(-.5, 24));
      await tester.runAsync(pumpEventQueue);
      expect(audio.position.inSeconds, closeTo(190, 1));
    });

    testWidgets('keeps its bar under the finger', (tester) async {
      await show(tester, 'A');
      audio.mix.value = mix;
      await tester.pump();
      final bar = tester.getRect(find.byType(WaveBar));
      final finger = await tester.startGesture(
        bar.topLeft + const Offset(40, 24),
      );
      await finger.moveBy(const Offset(40, 0));
      await finger.moveTo(bar.topLeft + Offset(bar.width / 2, 24));
      audio.mix.value = null;
      await tester.pump();
      expect(find.text('3:00'), findsOneWidget);
      await finger.up();
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      expect(audio.position.inSeconds, closeTo(100, 1));
      expect(find.text('3:20'), findsOneWidget);
    });

    testWidgets('is forgotten with the next song', (tester) async {
      await show(tester, 'AB');
      audio.mix.value = mix;
      await tap(tester, 'Next');
      expect(audio.mix.value, isNull);
    });

    test('knows which parts two songs share', () {
      expect(mix.shared, [(start: 0.0, end: .05), (start: .9, end: 1.0)]);
      expect(const Mix(to: Duration(seconds: 9)).shared, isEmpty);
      expect(const Mix(to: Duration.zero).shared, isEmpty);
    });

    test('even the shortest change colours a bar', () {
      const spans = [(start: .5, end: .5001)];
      final seen = [
        for (var i = 0; i < 58; i++)
          if (mixed(Look.dark, spans, (i + .5) / 58, near: .5 / 58) != null) i,
      ];
      expect(seen, hasLength(1));
    });
  });

  test('a song always has the same wave', () {
    expect(waveOf('a'), waveOf('a'));
    expect(waveOf('a'), isNot(waveOf('b')));
  });
}

class _Out extends SessionController {
  @override
  SessionState build() => const SessionState(stage: SessionStage.signedOut);
}
