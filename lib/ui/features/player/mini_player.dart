import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/player/controls.dart';
import 'package:gramix/ui/features/player/player_lift.dart';
import 'package:gramix/ui/features/player/seek_bar.dart';
import 'package:gramix/ui/features/player/speed_sheet.dart';

/// The small player above the tab bar.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer(
    this.audio, {
    super.key,
    this.folded = false,
    required this.onOpen,
    required this.onDrag,
    required this.onDragEnd,
    required this.onDismiss,
    this.places,
  });
  final Playback audio;
  final PlayerPlaces? places;

  final bool folded;
  final VoidCallback onOpen;
  final GestureDragUpdateCallback onDrag;
  final GestureDragEndCallback onDragEnd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => _Playing(
    audio,
    builder: (_, _) {
      final card = GestureDetector(
        onVerticalDragUpdate: onDrag,
        onVerticalDragEnd: onDragEnd,
        onHorizontalDragEnd: (d) {
          final speed = d.primaryVelocity ?? 0;
          if (speed < -250) audio.skipToNext();
          if (speed > 250) audio.skipToPrevious();
        },
        child: Glass(
          key: places?.card,
          radius: BorderRadius.circular(24),
          child: InkWell(
            onTap: onOpen,
            highlightColor: Colors.transparent,
            child: MiniFace(
              audio,
              folded: folded,
              places: places,
              onDismiss: onDismiss,
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.fromLTRB(miniSide, 4, miniSide, 8),
        child: places == null
            ? card
            // Hidden by the copy that opens.
            : ValueListenableBuilder(
                valueListenable: places!.flying,
                builder: (_, flying, card) => Visibility(
                  visible: !flying,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  maintainInteractivity: true,
                  maintainSemantics: true,
                  child: card!,
                ),
                child: card,
              ),
      );
    },
  );
}

const miniSide = 10.0;

class _Playing extends StatelessWidget {
  const _Playing(this.audio, {required this.builder});
  final Playback audio;
  final Widget Function(MediaItem item, Song song) builder;
  @override
  Widget build(BuildContext context) => StreamBuilder<MediaItem?>(
    stream: audio.mediaItem,
    initialData: audio.mediaItem.value,
    builder: (context, snapshot) {
      final item = snapshot.data;
      final song = audio.playQueue.value.current?.item.song;
      return item == null || song == null
          ? const SizedBox.shrink()
          : builder(item, song);
    },
  );
}

/// The content of the small player. [leaving] is the copy that opens.
class MiniFace extends StatelessWidget {
  const MiniFace(
    this.audio, {
    super.key,
    required this.folded,
    this.places,
    this.onDismiss,
    this.leaving,
  });
  final Playback audio;
  final bool folded;
  final PlayerPlaces? places;
  final VoidCallback? onDismiss;
  final Animation<double>? leaving;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final small = MediaQuery.sizeOf(context).width < 350;
    final cover = context.fit(48, 42), pad = context.fit(9, 6);
    return _Playing(
      audio,
      builder: (item, song) => Padding(
        padding: EdgeInsets.fromLTRB(10, pad, 8, pad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leaving != null)
                  SizedBox.square(dimension: cover)
                else
                  CoverSpot(
                    places,
                    places?.small,
                    child: SongArt(
                      song,
                      file: item.artUri,
                      size: cover,
                      radius: 10,
                    ),
                  ),
                SizedBox(width: small ? 8 : context.fit(12, 10)),
                Expanded(
                  child: Part(
                    leaving,
                    0,
                    .13,
                    leaves: true,
                    by: 8,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          hint: 'Open the player',
                          customSemanticsActions: {
                            const CustomSemanticsAction(
                              label: 'Close the player',
                            ): ?onDismiss,
                          },
                          child: Line.title(
                            item.title,
                            size: 16,
                            moves: leaving == null,
                            moved: places?.title ?? 0,
                            onMoved: (to) => places?.title = to,
                          ),
                        ),
                        _Status(
                          audio,
                          song,
                          item.artist ?? '',
                          key: ValueKey(song.key),
                          places: places,
                          copy: leaving != null,
                        ),
                      ],
                    ),
                  ),
                ),
                Part(
                  leaving,
                  .02,
                  .18,
                  leaves: true,
                  child: Row(
                    children: [
                      PreviousButton(audio),
                      PlayButton(audio),
                      NextButton(audio),
                    ],
                  ),
                ),
              ],
            ),
            Part(leaving, 0, .09, leaves: true, child: PlayerError(audio)),
            Part(
              leaving,
              0,
              .09,
              leaves: true,
              child: AnimatedSize(
                key: ValueKey(context.low),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                curve: Curves.easeOutCubic,
                // The time over the finger stands above this row.
                clipBehavior: Clip.none,
                child: folded
                    ? const SizedBox(width: double.infinity)
                    : _place(look, song, item.duration, small: small),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _place(
    Look look,
    Song song,
    Duration? length, {
    required bool small,
  }) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.4,
    child: Row(
      children: [
        Expanded(
          child: SeekBar(
            audio,
            key: ValueKey(song.key),
            length: length ?? Duration.zero,
            height: 44,
            paint: (at, loaded, shared) =>
                LinePainter(look, at: at, loaded: loaded, shared: shared),
            builder: (track, at, all) => Row(
              children: [
                at,
                const SizedBox(width: 10),
                Expanded(child: track),
                if (!small) ...[const SizedBox(width: 10), all],
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        SaveButton(song),
        SpeedButton(audio),
      ],
    ),
  );
}

/// The artist, or what we wait for.
class _Status extends StatefulWidget {
  const _Status(
    this.audio,
    this.song,
    this.artist, {
    super.key,
    this.places,
    this.copy = false,
  });
  final PlayerPlaces? places;

  final bool copy;
  final Playback audio;
  final Song song;
  final String artist;
  @override
  State<_Status> createState() => _StatusState();
}

class _StatusState extends State<_Status> {
  Timer? _timer;
  late final _slow = widget.places?.slow ?? ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    if (widget.copy) return;
    widget.audio.loading.addListener(_watch);
    _count();
    if (_slow.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _slow.value = false;
      });
    }
  }

  @override
  void dispose() {
    widget.audio.loading.removeListener(_watch);
    _timer?.cancel();
    super.dispose();
  }

  void _watch() {
    _slow.value = false;
    _count();
  }

  void _count() {
    _timer?.cancel();
    if (!widget.audio.loading.value) return;
    _timer = Timer(const Duration(seconds: 8), () => _slow.value = true);
  }

  static String _mb(double bytes) => (bytes / 1048576).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) => SaveBuilder(
    widget.song,
    builder: (context, state, part) => ListenableBuilder(
      listenable: Listenable.merge([
        widget.audio.loading,
        widget.audio.loaded,
        widget.audio.cancelled,
        _slow,
      ]),
      builder: (context, _) {
        final audio = widget.audio, size = widget.song.size;
        if (audio.loading.value) {
          final loaded = audio.loaded.value;
          return _wait(
            [
              _slow.value ? 'Slow connection' : 'Loading',
              if (loaded > 0 && loaded < 1) '${(loaded * 100).floor()}%',
            ].join(' '),
          );
        }
        if (audio.cancelled.value) return const Line('Stopped, press play');
        if (state == SaveState.waiting && part != null) {
          return _wait('Saving ${_mb(part * size)} of ${_mb(size + .0)} MB');
        }
        return Line(
          widget.artist,
          moves: !widget.copy,
          moved: widget.places?.artist ?? 0,
          onMoved: (to) => widget.places?.artist = to,
        );
      },
    ),
  );

  Widget _wait(String text) => Line(text, color: context.look.accent);
}
