import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/look.dart';

class Controls extends StatelessWidget {
  const Controls(this.audio, {super.key});
  final Playback audio;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: audio.playQueue,
    builder: (context, queue, _) {
      final look = context.look;
      Color tint(bool on) => on ? look.accent : look.text;
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: queue.shuffled ? 'Turn shuffle off' : 'Turn shuffle on',
            onPressed: () =>
                audio.setShuffleMode(queue.shuffled ? .none : .all),
            icon: Icon(Icons.shuffle_rounded, color: tint(queue.shuffled)),
          ),
          PreviousButton(audio, size: context.fit(38, 34)),
          PlayButton(audio, size: context.fit(72, 64)),
          NextButton(audio, size: context.fit(38, 34)),
          IconButton(
            tooltip: switch (queue.repeat) {
              Repeat.off => 'Repeat all',
              Repeat.all => 'Repeat one',
              Repeat.one => 'Turn repeat off',
            },
            onPressed: () => audio.setRepeatMode(switch (queue.repeat) {
              Repeat.off => AudioServiceRepeatMode.all,
              Repeat.all => AudioServiceRepeatMode.one,
              Repeat.one => AudioServiceRepeatMode.none,
            }),
            icon: Icon(
              queue.repeat == Repeat.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              color: tint(queue.repeat != Repeat.off),
            ),
          ),
        ],
      );
    },
  );
}

/// Runs through the song while its button is held.
class HoldToSeek extends StatefulWidget {
  const HoldToSeek(
    this.audio, {
    super.key,
    this.back = false,
    required this.child,
  });
  final Playback audio;
  final bool back;
  final Widget child;
  @override
  State<HoldToSeek> createState() => _HoldToSeekState();
}

class _HoldToSeekState extends State<HoldToSeek> {
  Timer? _timer;
  Duration? _at;

  Object? _entry;
  Object? get _playing => widget.audio.playQueue.value.current;

  void _start() {
    final audio = widget.audio;
    // It can change while the song plays.
    Duration length() => audio.mediaItem.value?.duration ?? Duration.zero;
    if (length() == Duration.zero) return;
    unawaited(HapticFeedback.mediumImpact());
    var steps = 0;
    _at = audio.position;
    _entry = _playing;
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!identical(_playing, _entry)) return _stop();
      // It gets faster the longer you hold.
      final step = Duration(seconds: 2 + steps++ ~/ 5);
      final to = widget.back ? _at! - step : _at! + step;
      final end = length() - const Duration(seconds: 1);
      _at = to < Duration.zero ? Duration.zero : (to > end ? end : to);
      if (!widget.back && _at! < audio.place) _at = audio.place;
      audio.scrub(_at);
    });
  }

  void _stop({bool seek = false}) {
    final to = _at;
    _timer?.cancel();
    _timer = _at = null;
    if (to == null) return;
    widget.audio.scrub(null);
    if (seek && identical(_playing, _entry)) {
      unawaited(widget.audio.seek(to));
    }
  }

  @override
  void dispose() {
    final audio = widget.audio;
    if (_timer != null) scheduleMicrotask(() => audio.scrub(null));
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onLongPressStart: (_) => _start(),
    onLongPressEnd: (_) => _stop(seek: true),
    onLongPressCancel: _stop,
    // The tooltip would take the long press.
    child: TooltipTheme(
      data: const TooltipThemeData(triggerMode: TooltipTriggerMode.manual),
      child: widget.child,
    ),
  );
}

class PreviousButton extends StatelessWidget {
  const PreviousButton(this.audio, {super.key, this.size = 30});
  final Playback audio;
  final double size;
  @override
  Widget build(BuildContext context) => HoldToSeek(
    audio,
    back: true,
    child: IconButton(
      tooltip: 'Previous',
      onPressed: audio.skipToPrevious,
      padding: const EdgeInsets.all(4),
      icon: Icon(Icons.skip_previous_rounded, size: size),
    ),
  );
}

class NextButton extends StatelessWidget {
  const NextButton(this.audio, {super.key, this.size = 30});
  final Playback audio;
  final double size;
  @override
  Widget build(BuildContext context) => HoldToSeek(
    audio,
    child: ValueListenableBuilder(
      valueListenable: audio.playQueue,
      builder: (_, queue, _) => IconButton(
        tooltip: 'Next',
        onPressed: queue.skipNext() == null ? null : audio.skipToNext,
        padding: const EdgeInsets.all(4),
        icon: Icon(Icons.skip_next_rounded, size: size),
      ),
    ),
  );
}

/// Play and pause. While a song loads, a tap stops the load.
class PlayButton extends StatefulWidget {
  const PlayButton(this.audio, {super.key, this.size = 48});
  final Playback audio;
  final double size;
  @override
  State<PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<PlayButton> {
  // Kept, so a rebuild doesn't subscribe again.
  late final _playing = widget.audio.playbackState
      .map((state) => state.playing)
      .distinct();

  @override
  Widget build(BuildContext context) {
    final big = widget.size > 48;
    final ink = big ? context.look.onDisc : context.look.text;
    return SizedBox.square(
      dimension: widget.size,
      child: Material(
        type: big ? MaterialType.circle : MaterialType.transparency,
        color: big ? context.look.disc : null,
        child: ValueListenableBuilder(
          valueListenable: widget.audio.loading,
          builder: (_, loading, _) => loading
              ? _LoadRing(widget.audio, big: big, ink: ink)
              : StreamBuilder<bool>(
                  stream: _playing,
                  initialData: widget.audio.playbackState.value.playing,
                  builder: (_, snapshot) {
                    final playing = snapshot.data!;
                    return IconButton(
                      tooltip: playing ? 'Pause' : 'Play',
                      onPressed: playing
                          ? widget.audio.pause
                          : widget.audio.play,
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: big ? widget.size * .6 : 32,
                        color: ink,
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _LoadRing extends StatelessWidget {
  const _LoadRing(this.audio, {required this.big, required this.ink});
  final Playback audio;
  final bool big;
  final Color ink;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Padding(
        padding: EdgeInsets.all(big ? 3 : 4),
        child: ValueListenableBuilder(
          valueListenable: audio.loaded,
          builder: (_, part, _) => CircularProgressIndicator(
            value: part > 0 && part < 1 ? part : null,
            strokeWidth: 3,
            strokeCap: StrokeCap.round,
            color: big ? context.look.discRing : context.look.accent,
            backgroundColor: big
                ? context.look.discRing.withValues(alpha: .25)
                : context.look.muted.withValues(alpha: .3),
          ),
        ),
      ),
      IconButton(
        tooltip: 'Cancel loading',
        onPressed: audio.cancelLoading,
        padding: EdgeInsets.zero,
        icon: Icon(Icons.close_rounded, size: big ? 30 : 22, color: ink),
      ),
    ],
  );
}

class PlayerError extends StatelessWidget {
  const PlayerError(this.audio, {super.key});
  final Playback audio;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: audio.error,
    builder: (_, text, _) => text == null
        ? const SizedBox.shrink()
        : Semantics(
            liveRegion: true,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
              decoration: BoxDecoration(
                color: context.look.danger.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: context.look.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: context.look.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}
