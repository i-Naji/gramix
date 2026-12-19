import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/playback.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/player/controls.dart';
import 'package:gramix/ui/features/player/wave_bar.dart';

class QueuePage extends StatefulWidget {
  const QueuePage(this.audio, {super.key});
  final Playback audio;
  @override
  State<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends State<QueuePage> {
  final _query = TextEditingController();
  bool _searching = false;
  Playback get audio => widget.audio;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Does [change], and offers to take it back.
  void _undoable(String text, VoidCallback change) {
    final before = audio.closed;
    change();
    if (before == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final after = audio.playQueue.value;
    // Undo would lose any later move, so its offer ends then.
    void look() {
      final now = audio.playQueue.value;
      final same =
          now.shuffled == after.shuffled &&
          now.entries.length >= after.entries.length &&
          after.entries.indexed.every((e) => now.entries[e.$1].id == e.$2.id);
      if (!same) messenger.hideCurrentSnackBar();
    }

    audio.playQueue.addListener(look);
    sayWith(
      messenger,
      text,
      action: (label: 'Undo', onTap: () => audio.putBack(before)),
    ).whenComplete(() => audio.playQueue.removeListener(look)).ignore();
  }

  void _search() => setState(() {
    _searching = !_searching;
    _query.clear();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Close',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 34),
      ),
      title: _searching
          ? TextField(
              controller: _query,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Song or artist',
                isDense: true,
              ),
            )
          : Text('Queue', style: TextStyle(fontWeight: heavy)),
      centerTitle: false,
      actions: [
        IconButton(
          tooltip: _searching ? 'Close search' : 'Search the queue',
          onPressed: _search,
          icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
        ),
      ],
    ),
    body: ValueListenableBuilder(
      valueListenable: audio.playQueue,
      builder: (context, queue, _) {
        final now = queue.current;
        if (now == null) {
          return const EmptyPage(
            Empty(
              Icons.queue_music_rounded,
              'Nothing is playing',
              'Play a song, and what comes next shows up here.',
            ),
          );
        }
        final want = words(_query.text);
        if (want.isNotEmpty) return _found(queue, want);
        final first = queue.index + 1;
        final next = queue.entries.sublist(first);
        // The heading is one of the rows, so a song can be dragged over it.
        final mine = queue.waiting.length;
        final between = mine > 0 && next.length > mine;
        int place(int row) => between && row > mine ? row - 1 : row;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.list(
                children: [
                  const SizedBox(height: 4),
                  Text(
                    'Now playing',
                    style: TextStyle(
                      color: context.look.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _Now(now),
                  const SizedBox(height: 18),
                  if (mine > 0)
                    _Title(
                      'Added by you',
                      onClear: () =>
                          _undoable('Queue cleared', audio.clearWaiting),
                    )
                  else
                    _listTitle('Up next', queue, next),
                  if (next.isEmpty)
                    const Empty(
                      Icons.queue_music_rounded,
                      'Nothing up next',
                      'Add songs from the menu beside each song.',
                    ),
                ],
              ),
            ),
            SliverReorderableList(
              itemCount: next.length + (between ? 1 : 0),
              onReorderStart: (_) => unawaited(HapticFeedback.mediumImpact()),
              onReorderEnd: (_) => unawaited(HapticFeedback.lightImpact()),
              onReorderItem: (from, to) {
                if (between && from == mine) return;
                // Where the heading is once the song is lifted out.
                final heading = from < mine ? mine - 1 : mine;
                final added = !between ? mine > 0 : to <= heading;
                audio.moveEntry(
                  first + place(from),
                  first + (between && !added ? to - 1 : to),
                  added: added,
                );
              },
              itemBuilder: (context, i) {
                if (between && i == mine) {
                  return Padding(
                    key: const ValueKey('list'),
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                    child: _listTitle('Rest of the list', queue, next),
                  );
                }
                final entry = next[place(i)];
                return _Row(
                  entry,
                  index: i,
                  key: ValueKey(entry.id),
                  onTap: () => audio.jumpTo(entry.id),
                  onRemove: () => _undoable(
                    'Removed from the queue',
                    () => audio.removeEntry(entry.id),
                  ),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
      },
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: StreamBuilder(
          stream: audio.mediaItem,
          initialData: audio.mediaItem.value,
          builder: (_, item) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProgressLine(
                audio,
                item.data?.duration ?? Duration.zero,
                height: 4,
              ),
              const SizedBox(height: 14),
              Controls(audio),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _listTitle(
    String text,
    PlayQueue<Playable> queue,
    List<QueueEntry<Playable>> next,
  ) => _Title(
    text,
    onTurn: !queue.shuffled && queue.entries.length > 1 ? audio.reverse : null,
    onClear: next.isEmpty
        ? null
        : () => _undoable('Queue cleared', audio.clearNext),
  );

  Widget _found(PlayQueue<Playable> queue, String want) {
    final songs = [
      for (final entry in queue.entries)
        if (words(
          '${entry.item.song.title} ${entry.item.song.artist}',
        ).contains(want))
          entry,
    ];
    if (songs.isEmpty) {
      return EmptyPage(noMatches(() => setState(_query.clear)));
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: songs.length,
      itemBuilder: (_, i) => InkWell(
        onTap: () {
          audio.jumpTo(songs[i].id);
          _search();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          child: Row(
            children: [
              SongArt(songs[i].item.song, size: 54, radius: 10),
              const SizedBox(width: 14),
              Expanded(child: _Words(songs[i])),
            ],
          ),
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.onTurn, this.onClear});
  final String text;
  final VoidCallback? onTurn, onClear;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Heading(text)),
      if (onTurn != null)
        IconButton(
          tooltip: 'Turn the order around',
          onPressed: onTurn,
          icon: const Icon(Icons.swap_vert_rounded),
        ),
      if (onClear != null)
        TextButton(
          onPressed: onClear,
          child: Text('Clear', semanticsLabel: 'Clear: $text'),
        ),
    ],
  );
}

class _Now extends StatelessWidget {
  const _Now(this.entry);
  final QueueEntry<Playable> entry;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.look.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.look.line),
    ),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          SongArt(entry.item.song, size: 60, radius: 10),
          const SizedBox(width: 14),
          Expanded(child: _Words(entry)),
          Icon(Icons.equalizer_rounded, color: context.look.accent),
          const SizedBox(width: 8),
        ],
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(
    this.entry, {
    super.key,
    required this.index,
    required this.onTap,
    required this.onRemove,
  });
  final QueueEntry<Playable> entry;
  final int index;
  final VoidCallback onTap, onRemove;

  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey(entry.id),
    direction: DismissDirection.endToStart,
    onDismissed: (_) => onRemove(),
    background: Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 20),
      color: context.look.danger.withValues(alpha: .3),
      child: Icon(Icons.delete_outline_rounded, color: context.look.text),
    ),
    child: Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Remove from queue'): onRemove,
      },
      child: Material(
        color: context.look.paper,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 7, 4, 7),
            child: Row(
              children: [
                SongArt(entry.item.song, size: 54, radius: 10),
                const SizedBox(width: 14),
                Expanded(child: _Words(entry)),
                ReorderableDragStartListener(
                  index: index,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Icon(
                      Icons.drag_handle_rounded,
                      color: context.look.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Words extends StatelessWidget {
  const _Words(this.entry);
  final QueueEntry<Playable> entry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Line.title(entry.item.song.title, size: 16),
      Line(entry.item.song.artist),
    ],
  );
}
