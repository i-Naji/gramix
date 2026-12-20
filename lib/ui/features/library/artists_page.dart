import 'package:gramix/ui/features/library/first_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/ui/core/fit.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/matches.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/song_page.dart';

class ArtistsPage extends ConsumerStatefulWidget {
  const ArtistsPage({super.key});
  @override
  ConsumerState<ArtistsPage> createState() => _ArtistsPageState();
}

class _ArtistsPageState extends ConsumerState<ArtistsPage> {
  final _query = TextEditingController();
  final _matches = Matches<ArtistSongs>((a) => a.words, folded: true);

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = ref.watch(artistsProvider);
    final all = found.value;
    final artists = _matches.of(all, _query.text);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: BackdropGroup(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: Colors.transparent,
              flexibleSpace: Frost(child: SizedBox.expand()),
              title: Text(
                'Artists',
                style: TextStyle(fontWeight: heavy, fontSize: 24),
              ),
            ),
            PinnedHeaderSliver(
              child: Frost(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SearchField(
                    controller: _query,
                    hint: 'Find an artist',
                    onChanged: (_) {
                      setState(() {});
                      final list = PrimaryScrollController.of(context);
                      if (list.hasClients) list.jumpTo(0);
                    },
                  ),
                ),
              ),
            ),
            if (all == null && found.hasError)
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList.list(
                  children: [
                    const Hint('The artists can\'t be shown right now.'),
                    TextButton(
                      onPressed: () => ref.invalidate(artistsProvider),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              )
            else if (all == null)
              const SliverToBoxAdapter(
                child: EmptyLines(round: true, moving: true),
              )
            else if (artists.isEmpty)
              EmptySliver(
                _query.text.trim().isEmpty
                    ? const Empty(
                        Icons.person_outline_rounded,
                        'No artists yet',
                        'They show up here with the songs in your chats.',
                      )
                    : noMatches(() => setState(_query.clear)),
              ),
            SliverList.builder(
              itemCount: artists.length,
              itemBuilder: (_, i) => ArtistRow(artists[i]),
            ),
            const SliverToBoxAdapter(child: EndRoom()),
          ],
        ),
      ),
    );
  }
}

class ArtistRow extends ConsumerWidget {
  const ArtistRow(this.artist, {super.key, this.onOpen});
  final ArtistSongs artist;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context, WidgetRef ref) => InkWell(
    onTap: () {
      onOpen?.call();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SongPage(
            title: artist.name,
            within: Within(artist: artist.name),
          ),
        ),
      );
    },
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: context.fit(8, 7),
      ),
      child: Row(
        children: [
          if (ref.watch(artistSongProvider(artist.name)).value case final song?)
            SongArt(song, size: context.fit(58, 50), radius: 29)
          else
            CircleAvatar(
              radius: context.fit(29, 25),
              backgroundColor: context.look.panel,
            ),
          SizedBox(width: context.fit(16, 12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Line.title(artist.name, size: 17),
                Line(songCount(artist.songs), size: 14),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.look.muted),
        ],
      ),
    ),
  );
}
