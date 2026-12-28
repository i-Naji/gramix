import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/features/find/far_songs.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/chat_header.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_row.dart';

final savedTagsProvider = FutureProvider.autoDispose<List<SavedTag>>((
  ref,
) async {
  final ask = ref.watch(askProvider);
  return ask == null ? const [] : savedTags(ask);
}, retry: (_, _) => null);

String _name(SavedTag tag) =>
    tag.name.isEmpty ? tag.emoji : '${tag.emoji} ${tag.name}';

/// The tags of your saved messages, in a row.
class Tags extends ConsumerWidget {
  const Tags({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = ref.watch(savedTagsProvider).value ?? const [];
    if (tags.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final tag in tags)
            Pill(
              '${_name(tag)}  ${tag.count}',
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => TagPage(tag))),
            ),
        ],
      ),
    );
  }
}

class TagPage extends ConsumerStatefulWidget {
  const TagPage(this.tag, {super.key});
  final SavedTag tag;
  @override
  ConsumerState<TagPage> createState() => _TagPageState();
}

class _TagPageState extends ConsumerState<TagPage> {
  late final _songs = FarSongs((from) {
    final ask = ref.read(askProvider);
    if (ask == null) throw const NoConnection('You are not connected.');
    return taggedSongs(ask, widget.tag.emoji, from: from);
  });

  @override
  void dispose() {
    _songs.dispose();
    super.dispose();
  }

  Future<void> _play(int index, {bool? shuffled}) => playLoaded(
    ref,
    _songs.songs,
    index,
    shuffled: shuffled ?? isShuffled(ref),
    list: SongList.tag(widget.tag.emoji),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_name(widget.tag))),
    body: ListenableBuilder(
      listenable: _songs,
      builder: (context, _) {
        final songs = _songs.songs;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              sliver: SliverToBoxAdapter(
                child: switch (_songs.problem) {
                  final problem? => Hint(why(problem)),
                  _ when !_songs.loaded => const Center(
                    child: CircularProgressIndicator(),
                  ),
                  _ when songs.isEmpty && _songs.ended => const Hint(
                    'No songs have this tag.',
                  ),
                  _ when songs.isEmpty => LookFurther(_songs),
                  _ => PlayButtons(
                    onPlay: () => _play(0, shuffled: false),
                    onShuffle: () =>
                        _play(Random().nextInt(songs.length), shuffled: true),
                  ),
                },
              ),
            ),
            SliverPrototypeExtentList.builder(
              prototypeItem: songRowSize,
              itemCount: songs.length,
              itemBuilder: (_, i) {
                if (i >= songs.length - 40 && _songs.problem == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) unawaited(_songs.more());
                  });
                }
                return SongRow(songs[i], onTap: () => _play(i));
              },
            ),
            const SliverToBoxAdapter(child: EndRoom()),
          ],
        );
      },
    ),
  );
}
