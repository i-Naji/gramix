import 'dart:async';
import 'dart:math';

import 'package:gramix/data/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/features/player/full_player.dart';
import 'package:gramix/ui/features/player/mini_player.dart';
import 'package:gramix/ui/features/player/player_lift.dart';

/// A page with the small player under it. The full one slides over both.
class PlayerFrame extends ConsumerStatefulWidget {
  const PlayerFrame({
    super.key,
    required this.child,
    this.bar,
    this.side,
    this.onChat,
    this.onArtist,
  });
  final Widget child;

  final Widget? bar;

  final Widget? side;

  final ValueChanged<Chat>? onChat;

  final ValueChanged<String>? onArtist;
  @override
  ConsumerState<PlayerFrame> createState() => PlayerFrameState();
}

class PlayerFrameState extends ConsumerState<PlayerFrame>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(vsync: this);
  final _places = PlayerPlaces();

  /// Settles without a bounce, a little faster on the way down.
  static SpringDescription _spring(double stiffness) =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: stiffness);
  late final StreamSubscription<Object?> _songs;

  /// Only one player at a time gets the keyboard and screen readers.
  bool get _ours => _open.value > .45;

  bool get isOpen => _open.value > 0;

  /// The small player shrinks while a list is read.
  bool _folded = false;

  bool get _small => _folded || context.low || ref.watch(oneRowProvider);

  /// For a new page, which may be too short to scroll.
  void unfold() {
    if (_folded) setState(() => _folded = false);
  }

  bool _onScroll(UserScrollNotification scroll) {
    final at = scroll.metrics;
    if (at.axis != Axis.vertical) return false;
    switch (scroll.direction) {
      // A short list may not scroll any more once it has the room.
      case ScrollDirection.reverse
          when !_folded &&
              at.maxScrollExtent > 200 &&
              !MediaQuery.accessibleNavigationOf(context):
        setState(() => _folded = true);
      case ScrollDirection.forward:
        unfold();
      default:
    }
    return false;
  }

  /// Unfolds the player when a list gets too short to scroll.
  bool _onLength(ScrollMetricsNotification list) {
    final at = list.metrics;
    // Hidden tabs get their new height too.
    final seen = TickerMode.getValuesNotifier(list.context).value.enabled;
    if (seen && at.axis == Axis.vertical && at.maxScrollExtent <= 0) unfold();
    return false;
  }

  @override
  void initState() {
    super.initState();
    _songs = ref.read(playbackProvider).mediaItem.listen((item) {
      if (item == null) return close();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) warmCover(context, item.artUri);
      });
    });
    _open.addListener(
      () => _places.flying.value = _open.value > 0 && _open.value < 1,
    );
  }

  @override
  void dispose() {
    unawaited(_songs.cancel());
    _open.dispose();
    _places.dispose();
    super.dispose();
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  double _goal = 0;

  /// [speed] is the velocity of the finger.
  void open([double speed = 0]) => _go(1, 380, speed);

  void close([double speed = 0]) {
    if (mounted && isOpen) _go(0, 480, speed);
  }

  void _go(double to, double stiffness, double speed) {
    _goal = to;
    if (_still) {
      _open.value = to;
      return;
    }
    if (_open.value == 0) {
      // The big player takes a moment to build.
      _open.value = .001;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open.value == .001 && _goal == to) {
          _go(to, stiffness, speed);
        }
      });
      return;
    }
    _open
        .animateWith(
          SpringSimulation(
            _spring(stiffness),
            _open.value,
            to,
            speed,
            snapToEnd: true,
            tolerance: const Tolerance(distance: .001, velocity: .03),
          ),
        )
        .ignore();
  }

  double get _way =>
      _places.cardRect?.top ?? MediaQuery.sizeOf(context).height * .8;

  void _drag(DragUpdateDetails d) => _open.value -= d.primaryDelta! / _way;

  void _dragEnd(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    final up = speed.abs() > 350 ? speed < 0 : _open.value > .5;
    up ? open(-speed / _way) : close(-speed / _way);
  }

  bool _down(DragEndDetails d) => (d.primaryVelocity ?? 0) > 350;

  /// Closes the player. The queue can come back.
  void _dismiss() {
    final audio = ref.read(playbackProvider);
    final messenger = ScaffoldMessenger.of(context);
    final closed = audio.closed;
    if (closed == null) return;
    unawaited(audio.stop());
    sayWith(
      messenger,
      'Player closed',
      action: (label: 'Undo', onTap: () => audio.bringBack(closed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final audio = ref.watch(playbackProvider);
    return Stack(
      key: _places.frame,
      children: [
        AnimatedBuilder(
          animation: _open,
          builder: (_, page) => TickerMode(
            enabled: _open.value != 1,
            child: ExcludeSemantics(
              excluding: _ours,
              child: ExcludeFocus(excluding: _ours, child: page!),
            ),
          ),
          child: Scaffold(
            // The page goes on behind the bars and handles the keyboard itself.
            extendBody: true,
            resizeToAvoidBottomInset: false,
            body: NotificationListener<UserScrollNotification>(
              onNotification: _onScroll,
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: _onLength,
                child: StepBack(
                  _open,
                  child: _Uncovered(
                    child: Row(
                      children: [
                        ?widget.side,
                        Expanded(
                          key: const ValueKey('page'),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 960),
                              child: widget.child,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            bottomNavigationBar: _Bars(
              children: [
                AnimatedBuilder(
                  animation: _open,
                  builder: (_, player) => TickerMode(
                    enabled: _open.value == 0,
                    child: ExcludeSemantics(
                      excluding: _open.value > .09,
                      child: player!,
                    ),
                  ),
                  child: MiniPlayer(
                    audio,
                    folded: _small,
                    places: _places,
                    onOpen: open,
                    onDrag: _drag,
                    onDragEnd: (d) =>
                        _open.value == 0 && _down(d) ? _dismiss() : _dragEnd(d),
                    onDismiss: _dismiss,
                  ),
                ),
                SlideAway(
                  _open,
                  child:
                      widget.bar ??
                      SizedBox(height: MediaQuery.paddingOf(context).bottom),
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(child: Shade(_open)),
        AnimatedBuilder(
          animation: _open,
          builder: (context, player) => _open.value == 0
              ? const SizedBox.shrink()
              : ExcludeSemantics(
                  excluding: !_ours,
                  child: ExcludeFocus(excluding: !_ours, child: player!),
                ),
          child: PlayerLift(
            audio,
            open: _open,
            places: _places,
            folded: _small,
            child: FullPlayer(
              audio,
              places: _places,
              open: _open,
              onClose: close,
              onDrag: _drag,
              onDragEnd: _dragEnd,
              onChat: widget.onChat == null
                  ? null
                  : (chat) {
                      close();
                      widget.onChat!(chat);
                    },
              onArtist: widget.onArtist == null
                  ? null
                  : (name) {
                      close();
                      widget.onArtist!(name);
                    },
            ),
          ),
        ),
      ],
    );
  }
}

/// The padding of a page behind the bars.
class _Uncovered extends StatefulWidget {
  const _Uncovered({required this.child});
  final Widget child;
  @override
  State<_Uncovered> createState() => _UncoveredState();
}

class _UncoveredState extends State<_Uncovered> {
  late final _keys = ReadingOrderTraversalPolicy(requestFocusCallback: _go);

  /// A list thinks that a row behind the bars can be seen.
  void _go(
    FocusNode to, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
      to,
      alignmentPolicy: alignmentPolicy,
      alignment: alignment,
      duration: duration,
      curve: curve,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = to.context;
      if (!mounted || row == null || !row.mounted) return;
      final list = Scrollable.maybeOf(row, axis: Axis.vertical)?.position;
      final page = MediaQuery.of(context);
      final hidden = to.rect.bottom - page.size.height + page.padding.bottom;
      if (list == null || hidden <= 0) return;
      list.jumpTo(min(list.pixels + hidden, list.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(
          bottom: max(0, media.padding.bottom - media.viewInsets.bottom),
        ),
      ),
      child: FocusTraversalGroup(policy: _keys, child: widget.child),
    );
  }
}

/// The small player and the tabs, over a list that fades out below them.
class _Bars extends StatelessWidget {
  const _Bars({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final paper = context.look.paper;
    final light = Theme.brightnessOf(context) == Brightness.light;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .6, 1],
                  colors: [
                    paper.withValues(alpha: 0),
                    paper.withValues(alpha: light ? .25 : .7),
                    paper.withValues(alpha: light ? .85 : 1),
                  ],
                ),
              ),
            ),
          ),
        ),
        BackdropGroup(
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ],
    );
  }
}
