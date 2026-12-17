import 'dart:io';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/player/full_player.dart';
import 'package:gramix/ui/features/player/mini_player.dart';

/// Where the two players and their covers are, read while painting.
class PlayerPlaces {
  final frame = GlobalKey(), card = GlobalKey(), page = GlobalKey();
  final small = GlobalKey(), big = GlobalKey();

  /// While the cover moves, neither player shows its own.
  final flying = ValueNotifier(false);

  final slow = ValueNotifier(false);

  double title = 0, artist = 0;

  void dispose() {
    flying.dispose();
    slow.dispose();
  }

  static Rect? _in(GlobalKey of, GlobalKey parent) {
    final box = of.currentContext?.findRenderObject() as RenderBox?;
    final root = parent.currentContext?.findRenderObject();
    if (box == null || root == null || !box.attached || !box.hasSize) {
      return null;
    }
    return MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );
  }

  Size? get size =>
      (frame.currentContext?.findRenderObject() as RenderBox?)?.size;
  Rect? get cardRect => _in(card, frame);
  Rect? get smallRect => _in(small, frame);
  Rect? get bigRect => _in(big, page);
}

/// Hides a cover while the moving one takes its place.
class CoverSpot extends StatelessWidget {
  const CoverSpot(this.places, this.spot, {super.key, required this.child});
  final PlayerPlaces? places;
  final GlobalKey? spot;
  final Widget child;
  @override
  Widget build(BuildContext context) => places == null
      ? child
      : ValueListenableBuilder(
          key: spot,
          valueListenable: places!.flying,
          builder: (_, flying, cover) =>
              Opacity(opacity: flying ? 0 : 1, child: cover),
          child: child,
        );
}

/// Something that fades in or out on a part of the way.
class Part extends StatelessWidget {
  const Part(
    this.open,
    this.from,
    this.to, {
    super.key,
    this.leaves = false,
    this.by = 0,
    required this.child,
  });

  /// Null outside a [PlayerLift], where nothing moves.
  final Animation<double>? open;
  final double from, to;
  final bool leaves;

  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (open == null) return child;
    final part = open!.drive(CurveTween(curve: _soft(from, to)));
    return FadeTransition(
      alwaysIncludeSemantics: true,
      opacity: leaves ? ReverseAnimation(part) : part,
      child: by == 0
          ? child
          : AnimatedBuilder(
              animation: part,
              builder: (_, child) => Transform.translate(
                offset: Offset(0, by * ((leaves ? 0 : 1) - part.value)),
                child: child,
              ),
              child: child,
            ),
    );
  }
}

class _Soft extends Curve {
  const _Soft();
  @override
  double transformInternal(double t) => t * t * (3 - 2 * t);
}

Curve _soft(double from, double to) => Interval(from, to, curve: const _Soft());

/// The page shrinks while the player comes over it.
class StepBack extends StatelessWidget {
  const StepBack(this.open, {super.key, required this.child});
  final Animation<double> open;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: open,
    builder: (_, page) => Transform.scale(
      scale: 1 - .025 * _soft(0, .65).transform(open.value),
      child: page,
    ),
    child: RepaintBoundary(child: child),
  );
}

/// The tabs slide away, as glass can't fade.
class SlideAway extends StatelessWidget {
  const SlideAway(this.open, {super.key, required this.child});
  final Animation<double> open;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: open,
    builder: (_, tabs) => FractionalTranslation(
      translation: Offset(0, _soft(0, .5).transform(open.value)),
      child: tabs,
    ),
    child: child,
  );
}

class Shade extends StatelessWidget {
  const Shade(this.open, {super.key});
  final Animation<double> open;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: open,
      builder: (_, _) => open.value == 0 || open.value == 1
          ? const SizedBox.shrink()
          : ColoredBox(
              color: Colors.black.withValues(
                alpha: .18 * _soft(0, .65).transform(open.value),
              ),
              child: const SizedBox.expand(),
            ),
    ),
  );
}

/// Where the glass of the small player has become the big one's sky.
const _solid = .36;

/// The small player growing into the big one. Laid out once, then painted.
class PlayerLift extends StatelessWidget {
  const PlayerLift(
    this.audio, {
    super.key,
    required this.open,
    required this.places,
    this.folded = false,
    required this.child,
  });
  final Playback audio;
  final Animation<double> open;
  final PlayerPlaces places;

  final bool folded;

  final Widget child;

  @override
  Widget build(BuildContext context) => Flow(
    delegate: _Moves(open, places),
    clipBehavior: Clip.none,
    children: [
      ClipRRect(
        clipper: _Pane(open, places),
        child: CustomPaint(
          foregroundPainter: _Edge(open, places, context.look.edge),
          child: const GlassFill(),
        ),
      ),
      ClipRRect(
        clipper: _Pane(open, places),
        child: KeyedSubtree(key: places.page, child: child),
      ),
      ValueListenableBuilder(
        valueListenable: places.flying,
        builder: (_, flying, _) => flying
            ? IgnorePointer(
                child: ExcludeSemantics(
                  child: ExcludeFocus(
                    child: Material(
                      type: MaterialType.transparency,
                      child: OnGlass(
                        child: MiniFace(
                          audio,
                          folded: folded,
                          places: places,
                          leaving: open,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
      IgnorePointer(
        child: ClipRect(
          clipper: _Inside(open, places),
          child: ClipRRect(
            clipper: _Corners(open, places),
            child: _Cover(audio),
          ),
        ),
      ),
    ],
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.audio);
  final Playback audio;
  @override
  Widget build(BuildContext context) => StreamBuilder<MediaItem?>(
    stream: audio.mediaItem,
    initialData: audio.mediaItem.value,
    builder: (context, item) {
      final song = audio.playQueue.value.current?.item.song;
      if (song == null) return const SizedBox.shrink();
      final size = coverSize(context);
      return SongArt(song, file: item.data?.artUri, size: size, radius: 0);
    },
  );
}

/// Loads the sharp cover before the big player needs it.
void warmCover(BuildContext context, Uri? file) {
  if (file == null || !file.isScheme('file')) return;
  final width = coverSize(context) * MediaQuery.devicePixelRatioOf(context);
  precacheImage(
    ResizeImage(FileImage(File.fromUri(file)), width: width.round()),
    context,
    onError: (_, _) {},
  ).ignore();
}

Rect _pane(double t, PlayerPlaces places, Size size) {
  final card =
      places.cardRect ??
      Rect.fromLTWH(10, size.height - 160, size.width - 20, 72);
  return Rect.lerp(card, Offset.zero & size, t)!;
}

/// The cover starts later than the player and lands before it.
double _ahead(double t) =>
    const Interval(.08, .92, curve: Curves.easeOutCubic).transform(t);

/// Where the cover is on its way.
Rect? _flight(double t, PlayerPlaces places, Size size) {
  final small = places.smallRect, big = places.bigRect;
  if (small == null || big == null) return null;
  final pane = _pane(t, places, size), card = _pane(0, places, size);
  return Rect.lerp(
    small.shift(pane.topLeft - card.topLeft),
    big.translate(0, pane.top),
    _ahead(t),
  );
}

RRect _shape(double t, PlayerPlaces places, Size size) {
  final pane = _pane(t, places, size);
  return RRect.fromRectAndRadius(
    pane.translate(0, -pane.top),
    Radius.circular(24 * (1 - _soft(.72, 1).transform(t))),
  );
}

class _Moves extends FlowDelegate {
  _Moves(this.open, this.places) : super(repaint: open);
  final Animation<double> open;
  final PlayerPlaces places;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints room) =>
      switch (i) {
        0 || 1 => BoxConstraints.tight(room.biggest),
        2 => BoxConstraints(
          minWidth: room.maxWidth - 2 * miniSide,
          maxWidth: room.maxWidth - 2 * miniSide,
          maxHeight: room.maxHeight,
        ),
        _ => room.loosen(),
      };

  @override
  void paintChildren(FlowPaintingContext context) {
    final t = open.value;
    final pane = _pane(t, places, context.size);
    final down = Matrix4.translationValues(0, pane.top, 0);
    if (t < _solid) context.paintChild(0, transform: down);
    context.paintChild(
      1,
      transform: down,
      opacity: _soft(0, _solid).transform(t),
    );
    if (t < _solid) {
      context.paintChild(
        2,
        transform: Matrix4.translationValues(pane.left, pane.top, 0),
      );
    }
    if (t == 1) return;
    final now = _flight(t, places, context.size);
    final own = context.getChildSize(3);
    if (now == null || own == null || own.isEmpty) return;
    final scale = now.width / own.width;
    context.paintChild(
      3,
      transform: Matrix4.translationValues(now.left, now.top, 0)
        ..scaleByDouble(scale, scale, 1, 1),
    );
  }

  @override
  bool shouldRepaint(_Moves old) => open != old.open || places != old.places;
}

class _Pane extends CustomClipper<RRect> {
  _Pane(this.open, this.places) : super(reclip: open);
  final Animation<double> open;
  final PlayerPlaces places;
  @override
  RRect getClip(Size size) => _shape(open.value, places, size);

  @override
  bool shouldReclip(_Pane old) => open != old.open || places != old.places;
}

class _Edge extends CustomPainter {
  _Edge(this.open, this.places, this.color) : super(repaint: open);
  final Animation<double> open;
  final PlayerPlaces places;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    _shape(open.value, places, size).deflate(.5),
    Paint()
      ..style = PaintingStyle.stroke
      ..color = color,
  );

  @override
  bool shouldRepaint(_Edge old) => color != old.color || places != old.places;
}

/// Keeps the cover in the pane.
class _Inside extends CustomClipper<Rect> {
  _Inside(this.open, this.places) : super(reclip: open);
  final Animation<double> open;
  final PlayerPlaces places;
  @override
  Rect getClip(Size size) {
    final room = places.size;
    final now = room == null ? null : _flight(open.value, places, room);
    if (now == null || now.isEmpty) return Offset.zero & size;
    final pane = _pane(open.value, places, room!);
    final scale = size.width / now.width;
    return Rect.fromLTRB(
      (pane.left - now.left) * scale,
      (pane.top - now.top) * scale,
      (pane.right - now.left) * scale,
      (pane.bottom - now.top) * scale,
    );
  }

  @override
  bool shouldReclip(_Inside old) => open != old.open || places != old.places;
}

class _Corners extends CustomClipper<RRect> {
  _Corners(this.open, this.places) : super(reclip: open);
  final Animation<double> open;
  final PlayerPlaces places;
  @override
  RRect getClip(Size size) {
    final small = places.smallRect, big = places.bigRect;
    var radius = 20.0;
    if (small != null && big != null && !size.isEmpty) {
      final t = _ahead(open.value);
      final width = lerpDouble(small.width, big.width, t)!;
      radius = lerpDouble(10, 20, t)! * size.width / width;
    }
    return RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
  }

  @override
  bool shouldReclip(_Corners old) => open != old.open || places != old.places;
}
