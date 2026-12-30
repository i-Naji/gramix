import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/features/library/fame_mark.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/shell/shell.dart';

class SongRow extends ConsumerWidget {
  const SongRow(
    this.song, {
    super.key,
    required this.onTap,
    this.chat,
    this.playlist,
    this.chats = 1,
    this.artistToo = false,
  });
  final Song song;
  final VoidCallback onTap;

  /// Shown in place of the artist, or after them with [artistToo].
  final Chat? chat;
  final bool artistToo;
  final int? playlist;

  final int chats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(
      currentSongProvider.select(
        (s) =>
            s.value != null &&
            (s.value!.key == song.key ||
                song.uniqueId.isNotEmpty && s.value!.uniqueId == song.uniqueId),
      ),
    );
    final look = context.look;
    void more() => showSong(
      context,
      ref,
      song,
      playlist: playlist,
      onChat: Shell.of(context)?.openChat,
    );
    final pad = context.fit(7, 6);
    return InkWell(
      onTap: onTap,
      onLongPress: more,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, pad, 4, pad),
        child: Row(
          children: [
            SongArt(song, size: context.fit(54, 48), radius: 10),
            SizedBox(width: context.fit(14, 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Line.title(
                    song.title,
                    size: 16,
                    color: on ? look.accent : null,
                    moves: on,
                  ),
                  Row(
                    children: [
                      SaveMark(song),
                      if (artistToo && song.artist.isNotEmpty) ...[
                        Flexible(child: Line(song.artist, size: 14)),
                        const SizedBox(width: 10),
                      ],
                      if (chat != null) ...[
                        Icon(kindIcon(chat!.kind), size: 16, color: look.muted),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Line(
                          chat?.title ??
                              (song.artist.isEmpty
                                  ? 'Unknown artist'
                                  : song.artist),
                          size: 14,
                        ),
                      ),
                      if (song.fame != noFame && chats < 2) ...[
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 116),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: FameMark(song.fame),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (chats > 1)
              Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  border: Border.all(color: look.accent),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '$chats chats',
                  style: TextStyle(fontSize: 12, color: look.accent),
                ),
              ),
            // An IconButton with a tooltip is slow to build in a long list.
            Semantics(
              button: true,
              label: 'More',
              child: Press(
                onTap: more,
                radius: 24,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(Icons.more_horiz_rounded, color: look.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sets the height of the rows in a long list.
const songRowSize = SongRow(
  Song(messageId: 0, size: 0, duration: 0, title: 'Song', mime: ''),
  onTap: _nothing,
);
void _nothing() {}
