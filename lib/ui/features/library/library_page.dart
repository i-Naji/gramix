import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/press.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/library/artists_page.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_page.dart';
import 'package:gramix/ui/features/settings/connection_title.dart';
import 'package:gramix/ui/features/settings/settings_page.dart';
import 'package:gramix/ui/features/shell/shell.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref
        .watch(everyChatProvider)
        .value
        ?.where((c) => c.chat.kind == ChatKind.saved)
        .firstOrNull;
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final smart = [
      for (final list in Smart.values)
        if (ref.watch(smartCountProvider(list)).value case final n? when n > 0)
          (list, n),
    ];
    String? count(int? n) => n == null ? null : songCount(n);
    void open(Widget page) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    Future<void> add() async {
      final name = await askName(context, title: 'New playlist');
      if (name != null) await ref.read(libraryProvider)?.addPlaylist(name);
    }

    return Scaffold(
      body: TopScroll(
        title: TabTitle(
          'Library',
          live: ConnectionTitle.new,
          action: IconButton(
            tooltip: 'Settings',
            onPressed: () => open(const SettingsPage()),
            icon: Icon(
              Icons.settings_outlined,
              size: 28,
              color: context.look.accent,
            ),
          ),
        ),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            sliver: SliverList.list(
              children: [
                _Tiles([
                  _Tile(
                    'Liked songs',
                    Icons.favorite_rounded,
                    const Color(0xff1567c8),
                    count: count(ref.watch(songCountProvider(true)).value),
                    cover: _top(ref, likedSection),
                    onTap: () => open(
                      const SongPage(
                        title: 'Liked songs',
                        within: Within(liked: true),
                        empty: Empty(
                          Icons.favorite_border_rounded,
                          'No liked songs yet',
                          'Tap the heart on a song to keep it here.',
                          action: browseSongs,
                        ),
                      ),
                    ),
                  ),
                  if (ref.watch(downloadsProvider) != null)
                    _Tile(
                      'Downloads',
                      Icons.download_for_offline_rounded,
                      const Color(0xff0a7a80),
                      count: _saves(ref.watch(savesProvider).value?.values),
                      cover: _top(ref, savedSection),
                      onTap: () => open(downloadsPage),
                    ),
                  if (saved != null)
                    _Tile(
                      'Saved Messages',
                      Icons.bookmark_rounded,
                      const Color(0xff5a4fc4),
                      count: count(saved.songs),
                      cover: SongArt(
                        saved.latest,
                        size: _Tile.art(context),
                        radius: 10,
                      ),
                      onTap: () => Shell.of(context)?.openChat(saved.chat),
                    ),
                  _Tile(
                    'Artists',
                    Icons.person_rounded,
                    const Color(0xff9a4479),
                    count: switch (ref.watch(artistsProvider).value?.length) {
                      null => null,
                      1 => '1 artist',
                      final n => '${grouped(n)} artists',
                    },
                    onTap: () => open(const ArtistsPage()),
                  ),
                ]),
                const SizedBox(height: 26),
                const Heading('Collections'),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: _Cards([
              _Card(
                'All songs',
                count(ref.watch(songCountProvider(false)).value),
                Icons.music_note_rounded,
                everySection,
                onTap: () => open(allSongsPage),
              ),
              for (final (list, songs) in smart)
                _Card(
                  _name(list),
                  count(songs),
                  _icon(list),
                  smartSection(list),
                  onTap: () => open(
                    SongPage(
                      title: _name(list),
                      within: Within(smart: list),
                    ),
                  ),
                ),
            ]),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.list(
              children: [
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(child: Heading('Playlists')),
                    IconButton(
                      tooltip: 'New playlist',
                      onPressed: add,
                      icon: Icon(
                        Icons.add_rounded,
                        size: 30,
                        color: context.look.accent,
                      ),
                    ),
                  ],
                ),
                if (playlists.isEmpty)
                  EmptyRow(
                    Icons.playlist_add_rounded,
                    'Make your first playlist',
                    'Bring your favourite songs together.',
                    onTap: add,
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverLayoutBuilder(
              builder: (context, room) {
                final each = max(2, room.crossAxisExtent ~/ 210);
                return SliverList.builder(
                  itemCount: (playlists.length / each).ceil(),
                  itemBuilder: (context, row) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = row * each; i < (row + 1) * each; i++) ...[
                          if (i % each > 0) const SizedBox(width: 14),
                          Expanded(
                            child: i < playlists.length
                                ? _PlaylistTile(
                                    playlists[i],
                                    onTap: () => open(
                                      SongPage(
                                        title: playlists[i].name,
                                        within: Within(
                                          playlist: playlists[i].id,
                                        ),
                                        empty: const Empty(
                                          Icons.queue_music_rounded,
                                          'This playlist is empty',
                                          'Add songs from the menu beside each song.',
                                          action: browseSongs,
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

Widget? _top(WidgetRef ref, Section section) =>
    switch (ref.watch(topSongProvider(section)).value) {
      final song? => SongArt(song, size: _Tile.art(ref.context), radius: 10),
      _ => null,
    };

/// Two in a row, four on a tablet, one with large text.
class _Tiles extends StatelessWidget {
  const _Tiles(this.tiles);
  final List<Widget> tiles;
  @override
  Widget build(BuildContext context) {
    final each = hasLargeText(context)
        ? 1
        : context.wide
        ? 4
        : 2;
    return Column(
      spacing: 12,
      children: [
        for (var i = 0; i < tiles.length; i += each)
          Row(
            spacing: 12,
            children: [
              for (var n = i; n < i + each; n++)
                Expanded(
                  child: n < tiles.length ? tiles[n] : const SizedBox.shrink(),
                ),
            ],
          ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(
    this.title,
    this.icon,
    this.color, {
    required this.count,
    this.cover,
    required this.onTap,
  });
  final String title;
  final IconData icon;
  final Color color;
  final String? count;
  final Widget? cover;
  final VoidCallback onTap;

  static double art(BuildContext context) => context.fit(64, 52);

  @override
  Widget build(BuildContext context) => Press(
    radius: 18,
    onTap: onTap,
    child: Container(
      constraints: BoxConstraints(minHeight: context.fit(108, 96)),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -10,
            top: -6,
            child: ExcludeSemantics(
              child: Transform.rotate(
                angle: .32,
                child:
                    cover ??
                    Icon(
                      icon,
                      size: art(context) + 8,
                      color: Colors.white.withValues(alpha: .22),
                    ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, context.fit(14, 12), 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: Colors.white, size: 24),
                SizedBox(height: context.fit(18, 12)),
                Line.title(title, size: 16, color: Colors.white),
                Line(count ?? '', color: Colors.white.withValues(alpha: .88)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Cards extends StatelessWidget {
  const _Cards(this.cards);
  final List<Widget> cards;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      spacing: 14,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: cards,
    ),
  );
}

class _Card extends ConsumerWidget {
  const _Card(
    this.title,
    this.count,
    this.icon,
    this.section, {
    required this.onTap,
  });
  final String title;
  final String? count;
  final IconData icon;
  final Section section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(topSongProvider(section)).value;
    final size = context.fit(132, 120);
    return SizedBox(
      width: size,
      child: Press(
        radius: 14,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                if (song == null)
                  IconArt(icon, context.look.fill, size: size, radius: 14)
                else ...[
                  SongArt(song, size: size, radius: 14),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: IconArt(icon, Colors.black54, size: 32, radius: 16),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Line.title(title),
            Line(count ?? ''),
          ],
        ),
      ),
    );
  }
}

String? _saves(Iterable<SaveState>? states) {
  if (states == null) return null;
  final done = states.where((s) => s == SaveState.done).length;
  return done == states.length
      ? songCount(done)
      : '$done of ${songCount(states.length)}';
}

String _name(Smart list) => switch (list) {
  Smart.mostPlayed => 'Most played',
  Smart.forgotten => 'Forgotten songs',
  Smart.popular => 'Popular this month',
};

IconData _icon(Smart list) => switch (list) {
  Smart.mostPlayed => Icons.trending_up_rounded,
  Smart.forgotten => Icons.history_rounded,
  Smart.popular => Icons.whatshot_outlined,
};

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile(this.list, {required this.onTap});
  final Playlist list;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    radius: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, size) => list.covers.isEmpty
              ? IconArt(
                  Icons.queue_music_rounded,
                  context.look.fill,
                  size: size.maxWidth,
                  radius: 16,
                )
              : list.covers.length < 4
              ? SongArt(list.covers.first, size: size.maxWidth, radius: 16)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Wrap(
                    children: [
                      for (final song in list.covers)
                        SongArt(song, size: size.maxWidth / 2, radius: 0),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 8),
        Line.title(list.name, size: 16),
        Line(songCount(list.songs), size: 14),
      ],
    ),
  );
}
