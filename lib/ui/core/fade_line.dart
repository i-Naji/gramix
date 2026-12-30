import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// One line that fades out where it is cut off.
class FadeLine extends SingleChildRenderObjectWidget {
  const FadeLine({
    super.key,
    required this.direction,
    this.moved,
    this.onHidden,
    required Widget super.child,
  });
  final TextDirection direction;

  /// How far the line has moved. 1 is a whole round.
  final Animation<double>? moved;

  final ValueChanged<double>? onHidden;

  @override
  RenderFadeLine createRenderObject(BuildContext context) =>
      RenderFadeLine(direction, moved, onHidden);

  @override
  void updateRenderObject(BuildContext context, RenderFadeLine renderObject) =>
      renderObject
        ..direction = direction
        ..moved = moved
        ..onHidden = onHidden;
}

class RenderFadeLine extends RenderProxyBox {
  RenderFadeLine(this._direction, this._moved, this.onHidden);

  static const _soft = 28.0;

  /// The gap before the text starts again.
  static const gap = 48.0;

  ValueChanged<double>? onHidden;

  TextDirection _direction;
  set direction(TextDirection to) {
    if (to == _direction) return;
    _direction = to;
    markNeedsPaint();
  }

  Animation<double>? _moved;
  set moved(Animation<double>? to) {
    if (to == _moved) return;
    if (attached) {
      _moved?.removeListener(markNeedsPaint);
      to?.addListener(markNeedsPaint);
    }
    _moved = to;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _moved?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _moved?.removeListener(markNeedsPaint);
    super.detach();
  }

  double _hidden = 0;

  double get hidden => _hidden;

  double get shift =>
      _hidden == 0 ? 0 : (_moved?.value ?? 0) * (child!.size.width + gap);

  /// A right-to-left line that is too long ends on the left.
  double get start =>
      _hidden > 0 && _direction == TextDirection.rtl ? -_hidden : 0;

  static BoxConstraints _free(BoxConstraints room) =>
      BoxConstraints(minHeight: room.minHeight, maxHeight: room.maxHeight);

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child!.getMinIntrinsicHeight(double.infinity);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child!.getMaxIntrinsicHeight(double.infinity);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(child!.getDryLayout(_free(constraints)));

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => child!.getDryBaseline(_free(constraints), baseline);

  @override
  void performLayout() {
    final line = child!..layout(_free(constraints), parentUsesSize: true);
    size = constraints.constrain(line.size);
    final over = line.size.width - size.width;
    final hidden = over > .5 ? over : 0.0;
    if (hidden == _hidden) return;
    _hidden = hidden;
    onHidden?.call(hidden);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.translateByDouble(start, 0, 0, 1);

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      _hidden == 0 ? null : Offset.zero & size;

  @override
  void paint(PaintingContext context, Offset offset) {
    final line = child!;
    if (_hidden == 0) return context.paintChild(line, offset);
    final box = offset & size;
    final rtl = _direction == TextDirection.rtl;
    final gone = shift, round = line.size.width + gap;
    final way = rtl ? 1.0 : -1.0;
    // Persian marks reach over and under the line, so only cut the ends.
    final room = Rect.fromLTRB(
      box.left,
      box.top - 4,
      box.right,
      box.bottom + 4,
    );
    final canvas = context.canvas
      ..save()
      ..clipRect(room)
      ..saveLayer(room, Paint());
    final first = offset.translate(start + way * gone, 0);
    if (gone < line.size.width) context.paintChild(line, first);
    if (gone > 0) context.paintChild(line, first.translate(-way * round, 0));
    final soft = min(_soft, size.width / 3) / size.width;
    final leaves = (min(gone, round - gone) / 12).clamp(0.0, 1.0);
    final colors = [
      Color.from(alpha: 1 - leaves, red: 0, green: 0, blue: 0),
      const Color(0xff000000),
      const Color(0xff000000),
      const Color(0x00000000),
    ];
    canvas
      ..drawRect(
        room.inflate(1),
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = LinearGradient(
            begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
            end: rtl ? Alignment.centerLeft : Alignment.centerRight,
            colors: colors,
            stops: [0, soft, 1 - soft, 1],
          ).createShader(box),
      )
      ..restore()
      ..restore();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('hidden', hidden));
  }
}

/// A [FadeLine] that moves when it is too long.
class MovingLine extends StatefulWidget {
  const MovingLine({
    super.key,
    required this.text,
    required this.direction,
    this.onMoved,
    required this.child,
  });
  final ValueChanged<double>? onMoved;

  final String text;
  final TextDirection direction;
  final Widget child;
  @override
  State<MovingLine> createState() => _MovingLineState();
}

class _MovingLineState extends State<MovingLine>
    with SingleTickerProviderStateMixin {
  static const _rest = Duration(seconds: 2);
  static const _rounds = 3;

  /// Pixels per second.
  static const _speed = 40;

  late final _moved = AnimationController(vsync: this);
  final _line = GlobalKey();
  Timer? _wait;
  int _left = _rounds;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    _moved.addListener(() => widget.onMoved?.call(_moved.value));
    _moved.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      _moved.value = 0;
      _left--;
      _next();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still == _still) return;
    _still = still;
    _restart();
  }

  @override
  void didUpdateWidget(MovingLine old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _restart();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _moved.dispose();
    super.dispose();
  }

  void _restart() {
    _left = _rounds;
    _moved.value = 0;
    _next();
  }

  void _next() {
    _wait?.cancel();
    if (_still || _left == 0) return;
    _wait = Timer(_rest, () {
      final line = _line.currentContext?.findRenderObject() as RenderFadeLine?;
      if (line == null || !line.hasSize || line.hidden == 0) return;
      final round = line.child!.size.width + RenderFadeLine.gap;
      _moved
        ..duration = Duration(milliseconds: (round / _speed * 1000).round())
        ..forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FadeLine(
      key: _line,
      direction: widget.direction,
      moved: _moved,
      // Called during layout, when nothing may change yet.
      onHidden: (_) => scheduleMicrotask(() {
        if (mounted) _restart();
      }),
      child: widget.child,
    ),
  );
}
