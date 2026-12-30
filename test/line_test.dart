import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/ui/core/fade_line.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/theme.dart';

const _long = 'A very long name that nobody can read in one go on a phone';

final _soft = paints..something((call, _) => call == #saveLayer);

void main() {
  Future<void> show(WidgetTester tester, Widget line, {bool still = false}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: gramixTheme(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Center(child: SizedBox(width: 200, child: line)),
          ),
        ),
      );
  RenderFadeLine line(WidgetTester tester) =>
      tester.renderObject(find.byType(FadeLine));

  testWidgets('a long name fades out at its end', (tester) async {
    await show(tester, const Line.title(_long));
    expect(line(tester).size.width, 200);
    expect(line(tester).hidden, greaterThan(0));
    expect(line(tester), _soft);
    expect(
      tester.widget<Text>(find.text(_long)).overflow,
      isNot(TextOverflow.ellipsis),
    );
  });

  for (final (language, name) in [
    ('an English', _long),
    ('a Persian', 'آهنگی با یک نام خیلی خیلی طولانی که جا نمی‌شود'),
  ]) {
    testWidgets('nothing is left behind the soft end of $language name', (
      tester,
    ) async {
      final page = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: gramixTheme(),
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: page,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9.5),
                child: SizedBox(width: 200, child: Line.title(name)),
              ),
            ),
          ),
        ),
      );
      final box =
          page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final (width, bytes) = (await tester.runAsync(() async {
        final image = await box.toImage();
        return (image.width, (await image.toByteData())!);
      }))!;
      double darkest(int x) => [
        for (var y = 0; y < box.size.height; y++)
          bytes.getUint8((y * width + x) * 4 + 3) / 255,
      ].reduce(max);
      final rtl = name != _long;
      for (var x = 0; x < 11; x++) {
        expect(darkest(rtl ? x : width - 1 - x), lessThan(.12), reason: '$x');
      }
      expect(
        [for (var x = 90; x < 130; x++) darkest(x)].reduce(max),
        greaterThan(.9),
      );
    });
  }

  testWidgets('a short name costs nothing extra', (tester) async {
    await show(tester, const Line.title('Sea', moves: true));
    expect(line(tester).hidden, 0);
    expect(line(tester), isNot(_soft));
    await tester.pump(const Duration(seconds: 5));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a name in a list stays where it is', (tester) async {
    await show(tester, const Line.title(_long));
    await tester.pump(const Duration(seconds: 5));
    expect(tester.hasRunningAnimations, isFalse);
    expect(line(tester).shift, 0);
  });

  testWidgets('the name of what plays goes by, and rests', (tester) async {
    await show(tester, const Line.title(_long, moves: true));
    await tester.pump(const Duration(seconds: 1));
    expect(line(tester).shift, 0);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(line(tester).shift, greaterThan(0));
    await tester.pumpAndSettle();
    expect(line(tester).shift, 0);
  });

  testWidgets('it stops after a few rounds', (tester) async {
    await show(tester, const Line.title(_long, moves: true));
    var rounds = 0;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 6));
      if (tester.hasRunningAnimations) rounds++;
      await tester.pumpAndSettle();
    }
    expect(rounds, 3);
  });

  testWidgets('another name starts over', (tester) async {
    await show(tester, const Line.title(_long, moves: true));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(line(tester).shift, greaterThan(0));
    await show(tester, const Line.title('$_long too', moves: true));
    await tester.pump();
    expect(line(tester).shift, 0);
  });

  testWidgets('nothing moves for people who turned that off', (tester) async {
    await show(tester, const Line.title(_long, moves: true), still: true);
    await tester.pump(const Duration(seconds: 6));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a Persian name fades on the left', (tester) async {
    await show(tester, Line.title('یک اسم خیلی بلند ' * 5));
    expect(line(tester).hidden, greaterThan(0));
    expect(line(tester).start, lessThan(0));
    await show(tester, const Line.title('دریا'));
    expect(line(tester).start, 0);
  });

  testWidgets('fits where the room is not known', (tester) async {
    await show(
      tester,
      const IntrinsicHeight(
        child: Row(
          children: [
            Line('Sea'),
            Flexible(child: Line(_long)),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      MaterialApp(
        theme: gramixTheme(),
        home: const Material(
          child: ListTile(title: Line.title(_long), subtitle: Line(_long)),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a copy stands where the moving one is', (tester) async {
    var at = 0.0;
    await show(
      tester,
      Line.title(_long, moves: true, onMoved: (to) => at = to),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    final shift = line(tester).shift;
    expect(shift, greaterThan(0));
    await show(tester, Line.title(_long, moved: at));
    expect(line(tester).shift, moreOrLessEquals(shift));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(line(tester).shift, moreOrLessEquals(shift));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a line break of any kind is a space', (tester) async {
    await show(tester, const Line.title('One\r\ntwo\nthree'));
    expect(find.text('One two three'), findsOneWidget);
  });
}
