import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gramix/ui/core/look.dart';

/// The evening sky behind the login pages.
class LoginSky extends StatelessWidget {
  const LoginSky({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0, -.75),
        radius: 1.15,
        colors: [const Color(0xff0d3a78), context.look.paper],
      ),
    ),
    child: child,
  );
}

/// Two covers and a record, with a wave below.
class CoversArt extends StatefulWidget {
  const CoversArt({super.key});
  @override
  State<CoversArt> createState() => _CoversArtState();
}

class _CoversArtState extends State<CoversArt>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = 1;
    } else if (_open.isDismissed) {
      _open.forward();
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _Covers(_open, context.look.accent),
        size: Size.infinite,
      ),
    ),
  );
}

class _Covers extends CustomPainter {
  _Covers(this.open, this.accent) : super(repaint: open);
  final Animation<double> open;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOutCubic.transform(open.value);
    _stars(canvas, Offset.zero & size, 46);
    // Drawn on a sheet of 372 by 290.
    final scale = min(size.width / 372, size.height / 290);
    canvas
      ..translate(
        size.width / 2,
        size.height / 2 + (size.height - 290 * scale) * .15,
      )
      ..scale(scale)
      ..translate(0, -26);
    canvas
      ..save()
      ..translate(82 * t, 8)
      ..rotate((t - 1) * 1.2);
    _record(canvas);
    canvas
      ..restore()
      ..save()
      ..translate(-96 * t, 14)
      ..rotate(-.24 * t);
    _dunes(canvas);
    canvas
      ..restore()
      ..save()
      ..translate(-6, 0);
    _lake(canvas);
    canvas.restore();
    _wave(canvas, t);
  }

  void _stars(Canvas canvas, Rect area, int count) {
    final random = Random(5);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      canvas.drawCircle(
        area.topLeft +
            Offset(
              random.nextDouble() * area.width,
              random.nextDouble() * area.height,
            ),
        .5 + random.nextDouble() * .7,
        paint
          ..color = Colors.white.withValues(
            alpha: .15 + random.nextDouble() * .5,
          ),
      );
    }
  }

  void _record(Canvas canvas) {
    const radius = 98.0;
    final disc = Rect.fromCircle(center: Offset.zero, radius: radius);
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0xff0a101c), Color(0xff43536e), Color(0xff0a101c), //
            Color(0xff0c1424), Color(0xff43536e), Color(0xff0a101c),
          ],
        ).createShader(disc),
    );
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black38;
    for (var r = 44.0; r < radius; r += 4.5) {
      canvas.drawCircle(Offset.zero, r, groove);
    }
    canvas
      ..drawCircle(Offset.zero, 34, Paint()..color = accent)
      ..drawCircle(Offset.zero, 5, Paint()..color = const Color(0xff0a101c));
  }

  void _sleeve(
    Canvas canvas,
    Rect cover,
    List<Color> sky,
    void Function() scene,
  ) {
    final shape = RRect.fromRectAndRadius(cover, const Radius.circular(17));
    canvas
      ..drawShadow(Path()..addRRect(shape), Colors.black, 9, false)
      ..save()
      ..clipRRect(shape)
      ..drawRect(
        cover,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: sky,
          ).createShader(cover),
      );
    scene();
    canvas
      ..restore()
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white24,
      );
  }

  /// Land with its edge at these heights, from left to right.
  void _land(
    Canvas canvas,
    Rect cover,
    List<double> heights,
    Color color, {
    bool soft = false,
  }) {
    final step = cover.width / (heights.length - 1);
    Offset at(int i) =>
        Offset(cover.left + step * i, cover.top + cover.height * heights[i]);
    final path = Path()..moveTo(cover.left, cover.bottom);
    path.lineTo(cover.left, at(0).dy);
    for (var i = 1; i < heights.length; i++) {
      final a = at(i - 1), b = at(i);
      if (soft) {
        path.cubicTo(a.dx + step / 2, a.dy, b.dx - step / 2, b.dy, b.dx, b.dy);
      } else {
        path.lineTo(b.dx, b.dy);
      }
    }
    path
      ..lineTo(cover.right, cover.bottom)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _dunes(Canvas canvas) {
    final cover = Rect.fromCenter(center: Offset.zero, width: 150, height: 150);
    _sleeve(
      canvas,
      cover,
      const [Color(0xff4a1846), Color(0xffc23b5c), Color(0xfff48a50)],
      () {
        canvas.drawCircle(
          const Offset(-14, -12),
          27,
          Paint()..color = const Color(0xffffd779),
        );
        for (final (heights, color) in const [
          ([.62, .56, .64, .58, .66], Color(0xffc4413f)),
          ([.74, .68, .72, .8, .7], Color(0xff8e2a3d)),
          ([.9, .8, .86, .84, .92], Color(0xff571a33)),
        ]) {
          _land(canvas, cover, heights, color, soft: true);
        }
      },
    );
  }

  void _lake(Canvas canvas) {
    final cover = Rect.fromCenter(center: Offset.zero, width: 196, height: 196);
    _sleeve(
      canvas,
      cover,
      const [
        Color(0xff141f66), Color(0xff3d5fd0), Color(0xff9d8fd8), //
        Color(0xfff4a9b4),
      ],
      () {
        _stars(canvas, cover.topLeft & const Size(196, 90), 24);
        canvas
          ..drawCircle(
            const Offset(24, -28),
            38,
            Paint()..color = const Color(0x22fff0cf),
          )
          ..drawCircle(
            const Offset(24, -28),
            27,
            Paint()..color = const Color(0xfffff0cf),
          );
        _land(canvas, cover, const [
          .56, .48, .54, .42, .5, .46, .57, .49, .55, .44, .52, //
        ], const Color(0xff7b83d6));
        _land(canvas, cover, const [
          .6, .55, .62, .52, .6, .64, .57, .63, .53, .61, .56, //
        ], const Color(0xff4c5cb8));
        final water = Rect.fromLTRB(cover.left, 28, cover.right, cover.bottom);
        canvas.drawRect(
          water,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xffffb7a8), Color(0xff6e6fc4)],
            ).createShader(water),
        );
        final shine = Paint()
          ..color = const Color(0xaafff0cf)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        for (final (y, half) in const [
          (34.0, 20.0),
          (39.0, 13.0),
          (44.0, 8.0),
        ]) {
          canvas.drawLine(Offset(24 - half, y), Offset(24 + half, y), shine);
        }
        canvas
          ..drawPath(
            Path()..addPolygon(const [
              Offset(-14, 37), Offset(-14, 23), Offset(-5, 37), //
            ], true),
            Paint()..color = Colors.white,
          )
          ..drawPath(
            Path()..addPolygon(const [
              Offset(-20, 39),
              Offset(-3, 39),
              Offset(-6, 43),
              Offset(-17, 43), //
            ], true),
            Paint()..color = const Color(0xff20275f),
          );
        _land(canvas, cover, const [
          .72, .76, .74, .82, .86, .84, .87, .82, .78, .8, .73, //
        ], const Color(0xff202a70));
        _land(canvas, cover, const [
          .84, .87, .92, .9, .95, .93, .96, .91, .93, .87, .89, //
        ], const Color(0xff0f1440));
      },
    );
  }

  void _wave(Canvas canvas, double t) {
    final random = Random(11);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.6;
    const bars = 55;
    for (var i = 0; i < bars; i++) {
      final edge = sin(pi * i / (bars - 1));
      final height = 1 + (3 + random.nextDouble() * 12) * edge * t;
      final x = (i - bars / 2) * 5;
      canvas.drawLine(
        Offset(x, 146 - height),
        Offset(x, 146 + height),
        paint..color = i < 21 ? accent : const Color(0xff33425e),
      );
    }
  }

  @override
  bool shouldRepaint(_Covers old) => old.accent != accent;
}

/// The small picture above the title of a step.
class StepArt extends StatelessWidget {
  const StepArt(this.icon, {super.key});
  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      child: CustomPaint(
        painter: _SideWaves(context.look.accent),
        child: SizedBox(
          width: 280,
          height: 88,
          child: Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff7fdcff), Color(0xff1479ea)],
                ),
              ),
              child: Icon(icon, size: 42, color: Colors.white),
            ),
          ),
        ),
      ),
    ),
  );
}

class _SideWaves extends CustomPainter {
  _SideWaves(this.accent);
  final Color accent;
  static const _heights = [
    17.0,
    10.0,
    20.0,
    8.0,
    13.0,
    6.0,
    9.0,
    4.0,
    3.0,
    2.0,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    for (final (i, height) in _heights.indexed) {
      paint.color = accent.withValues(alpha: .85 - i * .075);
      for (final side in const [-1, 1]) {
        final x = size.width / 2 + side * (52 + i * 8.5);
        canvas.drawLine(
          Offset(x, size.height / 2 - height),
          Offset(x, size.height / 2 + height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SideWaves old) => old.accent != accent;
}
