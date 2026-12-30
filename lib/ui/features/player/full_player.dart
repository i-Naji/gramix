import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/playback/sleep_timer.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/features/library/fame_mark.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/player/controls.dart';
import 'package:gramix/ui/features/player/player_lift.dart';
import 'package:gramix/ui/features/player/queue_page.dart';
import 'package:gramix/ui/features/player/sleep_sheet.dart';
import 'package:gramix/ui/features/player/speed_sheet.dart';
import 'package:gramix/ui/features/player/wave_bar.dart';

/// The cover shrinks when the rest needs the room.
double coverSize(BuildContext context) {
  final screen = MediaQuery.sizeOf(context);
  final room = MediaQuery.paddingOf(context).deflateSize(screen);
  final width = min(room.width, 520.0);
  return min(width - 48, max(130.0, room.height - context.fit(486, 470)));
}

class FullPlayer extends StatelessWidget {
  const FullPlayer(
    this.audio, {
    super.key,
    required this.onClose,
    required this.onDrag,
    required this.onDragEnd,
    this.onChat,
    this.onArtist,
    this.places,
    this.open,
  });
  final Playback audio;
  final PlayerPlaces? places;

  final Animation<double>? open;
  final VoidCallback onClose;
  final GestureDragUpdateCallback onDrag;
  final GestureDragEndCallback onDragEnd;
  final ValueChanged<Chat>? onChat;
  final ValueChanged<String>? onArtist;

  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    value: statusBar(Theme.brightnessOf(context)),
    child: Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: context.look.sky,
            stops: const [0, .5, 1],
          ),
        ),
        child: StreamBuilder<MediaItem?>(
          stream: audio.mediaItem,
          initialData: audio.mediaItem.value,
          builder: (context, snapshot) {
            final item = snapshot.data;
            final song = audio.playQueue.value.current?.item.song;
            if (item == null || song == null) {
              return const SizedBox.expand();
            }
            return SafeArea(child: _page(context, item, song));
          },
        ),
      ),
    ),
  );

  Widget _page(BuildContext context, MediaItem item, Song song) {
    final art = coverSize(context);
    return LayoutBuilder(
      builder: (context, size) {
        final width = min(size.maxWidth, 520.0);
        return SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: size.maxHeight,
                maxWidth: width,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _Handle(
                      open: open,
                      onDrag: onDrag,
                      onDragEnd: onDragEnd,
                      onNext: audio.skipToNext,
                      onPrevious: audio.skipToPrevious,
                      child: Column(
                        children: [
                          Part(
                            open,
                            .38,
                            .68,
                            child: _Header(
                              song,
                              onClose: onClose,
                              onChat: onChat,
                            ),
                          ),
                          const SizedBox(height: 8),
                          CoverSpot(
                            places,
                            places?.big,
                            child: SongArt(
                              song,
                              file: item.artUri,
                              size: art,
                              radius: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Part(
                      open,
                      .38,
                      .68,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 14, bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Line(
                                    item.title,
                                    size: context.fit(26, 24),
                                    weight: heavy,
                                    color: context.look.text,
                                    moves: true,
                                  ),
                                  if (hasLargeText(context)) ...[
                                    _Artist(song.artist, onArtist),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: _Fame(song),
                                    ),
                                  ] else
                                    Row(
                                      children: [
                                        Flexible(
                                          child: _Artist(song.artist, onArtist),
                                        ),
                                        const SizedBox(width: 14),
                                        _Fame(song),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                            LikeButton(song, size: 30),
                          ],
                        ),
                      ),
                    ),
                    Part(
                      open,
                      .52,
                      .88,
                      by: 12,
                      child: WaveBar(
                        audio,
                        song: song.uniqueId.isEmpty ? song.key : song.uniqueId,
                        length: item.duration ?? Duration.zero,
                        middle: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Back 10 seconds',
                              onPressed: audio.rewind,
                              icon: const Icon(Icons.replay_10_rounded),
                            ),
                            SpeedButton(audio),
                            IconButton(
                              tooltip: 'Forward 10 seconds',
                              onPressed: audio.fastForward,
                              icon: const Icon(Icons.forward_10_rounded),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Part(open, .52, .88, child: PlayerError(audio)),
                    Part(open, .52, .88, by: 12, child: Controls(audio)),
                    const SizedBox(height: 12),
                    Part(open, .68, 1, child: _Tools(audio, song)),
                    Part(open, .68, 1, child: _Below(audio)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The top of the player: drag down to close, sideways to change songs.
class _Handle extends StatefulWidget {
  const _Handle({
    required this.open,
    required this.onDrag,
    required this.onDragEnd,
    required this.onNext,
    required this.onPrevious,
    required this.child,
  });
  final Animation<double>? open;
  final GestureDragUpdateCallback onDrag;
  final GestureDragEndCallback onDragEnd;
  final VoidCallback onNext, onPrevious;
  final Widget child;
  @override
  State<_Handle> createState() => _HandleState();
}

class _HandleState extends State<_Handle> {
  ScrollPosition? _moving;

  /// The player closes only from the top of the page.
  ScrollPosition? _page(BuildContext context, double by) {
    final page = Scrollable.of(context).position;
    final whole = (widget.open?.value ?? 1) == 1;
    final can = by < 0 ? page.maxScrollExtent > 0 : page.pixels > 0;
    return whole && can ? page : null;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onVerticalDragUpdate: (d) {
      final by = d.primaryDelta!;
      final page = _moving = _page(context, by);
      if (page == null) return widget.onDrag(d);
      page.jumpTo((page.pixels - by).clamp(0, page.maxScrollExtent));
    },
    onVerticalDragEnd: (d) {
      final page = _moving;
      _moving = null;
      if (page == null) return widget.onDragEnd(d);
      if (page case final ScrollActivityDelegate page) {
        page.goBallistic(-(d.primaryVelocity ?? 0));
      }
    },
    onHorizontalDragEnd: (d) {
      final speed = d.primaryVelocity ?? 0;
      if (speed < -250) widget.onNext();
      if (speed > 250) widget.onPrevious();
    },
    child: widget.child,
  );
}

class _Artist extends StatelessWidget {
  const _Artist(this.name, this.onTap);
  final String name;
  final ValueChanged<String>? onTap;
  @override
  Widget build(BuildContext context) {
    final line = Line(name, size: 16, moves: true);
    if (name.isEmpty || onTap == null) return line;
    return Semantics(
      button: true,
      hint: 'Show all songs of this artist',
      child: Press(
        radius: 8,
        onTap: () => onTap!(name),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: line,
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header(this.song, {required this.onClose, required this.onChat});
  final Song song;
  final VoidCallback onClose;
  final ValueChanged<Chat>? onChat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider(song.chatId));
    return Row(
      children: [
        IconButton(
          tooltip: 'Close the player',
          onPressed: onClose,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 34),
        ),
        Expanded(
          child: chat == null
              ? const SizedBox(height: 56)
              : Press(
                  radius: 12,
                  onTap: onChat == null ? null : () => onChat!(chat),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        const Text(
                          'Playing from',
                          style: TextStyle(fontSize: 12, height: 1.4),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(kindIcon(chat.kind), size: 17),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Line.title(chat.title, moves: true),
                            ),
                            const Icon(Icons.chevron_right_rounded, size: 19),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        IconButton(
          tooltip: 'More',
          onPressed: () =>
              showSong(context, ref, song, onChat: onChat, playing: true),
          icon: const Icon(Icons.more_horiz_rounded),
        ),
      ],
    );
  }
}

class _Tools extends ConsumerWidget {
  const _Tools(this.audio, this.song);
  final Playback audio;
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    return ValueListenableBuilder(
      valueListenable: timer,
      builder: (context, until, _) => _row(context, ref, timer, until),
    );
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    SleepTimer timer,
    DateTime? until,
  ) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.look.field,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.look.edge),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            if (until != null) ...[
              _tool(
                'Until ${TimeOfDay.fromDateTime(until).format(context)}',
                Icons.bedtime_rounded,
                () => askSleep(context, timer),
                on: true,
              ),
              const VerticalDivider(indent: 14, endIndent: 14),
            ],
            if (canSave(ref, song)) ...[
              SaveBuilder(
                song,
                builder: (context, state, part) => _tool(
                  state == SaveState.waiting
                      ? (part == null
                            ? 'Cancel'
                            : 'Cancel ${saveLabel(state, part)}')
                      : saveLabel(state, part),
                  saveIcon(state),
                  () => toggleSave(context, ref, song),
                  on: state == SaveState.done,
                  mark: state == SaveState.waiting
                      ? SaveRing(part, size: 24)
                      : null,
                ),
              ),
              const VerticalDivider(indent: 14, endIndent: 14),
            ],
            _tool(
              'Queue',
              Icons.queue_music_rounded,
              () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) => QueuePage(audio),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tool(
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool on = false,
    Widget? mark,
  }) => Expanded(
    child: Builder(
      builder: (context) {
        final color = on ? context.look.accent : context.look.text;
        return Press(
          radius: 18,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              children: [
                mark ?? Icon(icon, color: color),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(fontSize: 13, color: color),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _Fame extends ConsumerWidget {
  const _Fame(this.song);
  final Song song;
  // The queue can have older numbers than the library.
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      FameMark(ref.watch(fameProvider(song)).value ?? song.fame, size: 14);
}

class _Below extends StatelessWidget {
  const _Below(this.audio);
  final Playback audio;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: audio.playQueue,
    builder: (context, queue, _) {
      final next = queue.repeat == Repeat.one
          ? null
          : queue.skipNext()?.current;
      if (next == null || next.id == queue.current?.id) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Press(
                radius: 14,
                onTap: () => audio.jumpTo(next.id),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    children: [
                      SongArt(next.item.song, size: 42, radius: 9),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Line('Up next'),
                            Line.title(next.item.song.title),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
