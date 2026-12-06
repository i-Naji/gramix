import 'package:flutter/material.dart';
import 'package:gramix/ui/core/look.dart';

/// The logo, drawn from paths so it looks the same on every phone.
class GramixName extends StatelessWidget {
  const GramixName({super.key, this.height = 40});

  /// The height of the block without the tail of the g.
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    label: 'Gramix',
    child: CustomPaint(
      size: Size(_width, _tall + 2 * _below) * (height / _tall),
      painter: _NamePainter(context.look.text, context.look.fill),
    ),
  );
}

// Small letters are 100 high, and their lines 28 wide.
const _width = 615.0;
const _tall = 192.0;
const _above = 68.0;
const _below = 26.0;

final _bowl = Rect.fromLTRB(14, 13, 86, 87);

final _g = Path()
  ..addOval(_bowl)
  ..moveTo(86, 0)
  ..lineTo(86, 100)
  ..cubicTo(86, 122, 72, 135, 50, 135)
  ..cubicTo(35, 135, 24, 130, 14, 120);

final _r = Path()
  ..moveTo(14, 0)
  ..lineTo(14, 100)
  ..moveTo(14, 54)
  ..cubicTo(14, 27, 29, 14, 57, 14);

final _a = Path()
  ..addOval(_bowl)
  ..moveTo(86, 0)
  ..lineTo(86, 100);

final _m = Path()
  ..moveTo(14, 0)
  ..lineTo(14, 100)
  ..moveTo(14, 50)
  ..cubicTo(14, 26, 25, 13, 42, 13)
  ..cubicTo(61, 13, 71, 25, 71, 46)
  ..lineTo(71, 100)
  ..moveTo(71, 50)
  ..cubicTo(71, 26, 82, 13, 99, 13)
  ..cubicTo(118, 13, 128, 25, 128, 46)
  ..lineTo(128, 100);

final _i = Path()
  ..moveTo(14, 0)
  ..lineTo(14, 100);

final _x = Path()
  ..addPolygon(const [
    Offset.zero, Offset(34, 0), Offset(94, 100), Offset(60, 100), //
  ], true)
  ..addPolygon(const [
    Offset(60, 0), Offset(94, 0), Offset(34, 100), Offset(0, 100), //
  ], true);

/// The dot of the i.
final _play = Path()
  ..addPolygon(const [
    Offset(4.5, -45), Offset(27, -32), Offset(4.5, -19), //
  ], true);

final _gra = Path()
  ..addPath(_g, Offset.zero)
  ..addPath(_r, const Offset(112, 0))
  ..addPath(_a, const Offset(174, 0));

final _mi = Path()
  ..addPath(_m, const Offset(310, 0))
  ..addPath(_i, const Offset(464, 0));

class _NamePainter extends CustomPainter {
  const _NamePainter(this.ink, this.block);
  final Color ink;
  final Color block;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28;
    final white = Paint()..color = Colors.white;
    canvas
      ..save()
      ..scale(size.width / _width)
      ..translate(0, _below + _above)
      ..drawRRect(
        RRect.fromLTRBR(288, -_above, _width, 124, const Radius.circular(30)),
        Paint()..color = block,
      )
      ..drawPath(_gra, line..color = ink)
      ..drawPath(_mi, line..color = Colors.white)
      ..drawPath(_x.shift(const Offset(499, 0)), white);
    final play = _play.shift(const Offset(464, 0));
    canvas
      ..drawPath(play, white)
      ..drawPath(
        play,
        line
          ..strokeWidth = 10
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_NamePainter old) => old.ink != ink || old.block != block;
}
