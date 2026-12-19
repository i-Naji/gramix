import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/library/feed.dart';

/// Move or remove the songs of a playlist.
class PlaylistOrderPage extends ConsumerStatefulWidget {
  const PlaylistOrderPage(
    this.playlist, {
    super.key,
    required this.title,
    this.onMove,
  });
  final int playlist;
  final String title;

  final VoidCallback? onMove;
  @override
  ConsumerState<PlaylistOrderPage> createState() => _PlaylistOrderPageState();
}

class _PlaylistOrderPageState extends ConsumerState<PlaylistOrderPage> {
  List<Song>? _songs;
  Future<void> _saving = Future.value();
  late final Library? _library = ref.read(libraryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final songs = await _library?.page(
      within: Within(playlist: widget.playlist),
      order: SongOrder.mine,
      limit: 100000,
    );
    if (mounted) setState(() => _songs = songs ?? const []);
  }

  void _move(int from, int to) {
    final songs = [..._songs!];
    songs.insert(to, songs.removeAt(from));
    widget.onMove?.call();
    _show(songs);
    _write((library) => library.arrange(widget.playlist, _files(songs)));
  }

  List<String> _files(List<Song> songs) => [
    for (final song in songs) song.uniqueId,
  ];

  void _show(List<Song> songs) {
    _songs = songs;
    if (mounted) setState(() {});
  }

  /// One after another, so an older order is never written last.
  void _write(Future<void> Function(Library) change) {
    final library = _library;
    if (library == null) return;
    _saving = _saving
        .then((_) => change(library))
        .then(
          (_) {},
          onError: (Object _) {
            if (!mounted) return;
            say(context, 'The playlist wasn\'t saved.', wrong: true);
            unawaited(_load());
          },
        );
  }

  void _remove(Song song) {
    final playlist = widget.playlist, place = _songs!.indexOf(song);
    _show([..._songs!]..remove(song));
    _write((library) => library.removeFrom(playlist, song));
    say(
      context,
      'Removed from this playlist',
      action: (
        label: 'Undo',
        onTap: () {
          final songs = [..._songs!];
          songs.insert(min(place, songs.length), song);
          _show(songs);
          _write((library) async {
            await library.addTo(playlist, song);
            await library.arrange(playlist, _files(songs));
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final songs = _songs;
    return Scaffold(
      appBar: AppBar(title: Text(drawable(widget.title))),
      body: songs == null
          ? const SizedBox.shrink()
          : songs.isEmpty
          ? const EmptyPage(
              Empty(
                Icons.queue_music_rounded,
                'This playlist is empty',
                'Add songs from the menu beside each song.',
              ),
            )
          : SafeArea(
              top: false,
              child: ReorderableListView.builder(
                itemCount: songs.length,
                buildDefaultDragHandles: false,
                onReorderStart: (_) => unawaited(HapticFeedback.mediumImpact()),
                onReorderEnd: (_) => unawaited(HapticFeedback.lightImpact()),
                onReorderItem: _move,
                itemBuilder: (context, i) {
                  final song = songs[i];
                  return Padding(
                    key: ValueKey(song.uniqueId),
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Remove from this playlist',
                          onPressed: () => _remove(song),
                          icon: Icon(
                            Icons.remove_circle_outline_rounded,
                            color: context.look.muted,
                          ),
                        ),
                        SongArt(song, size: 48, radius: 9),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Line.title(song.title),
                              Line(song.artist),
                            ],
                          ),
                        ),
                        ReorderableDragStartListener(
                          index: i,
                          child: Semantics(
                            label: 'Drag to move',
                            child: SizedBox.square(
                              dimension: 48,
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: context.look.muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
