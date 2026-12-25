import 'dart:async';

import 'package:gramix/ui/features/library/first_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/find/friends_page.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_row.dart';

/// Results from Telegram. Posts are only searched on a tap.
class TelegramResults extends ConsumerStatefulWidget {
  const TelegramResults(
    this.query, {
    super.key,
    required this.typed,
    this.onOpen,
    this.brief = false,
  });
  final String query;
  final VoidCallback? onOpen;

  /// Only a summary, shown at once so that nothing moves.
  final bool brief;

  final String Function() typed;
  @override
  ConsumerState<TelegramResults> createState() => _TelegramResultsState();
}

class _TelegramResultsState extends ConsumerState<TelegramResults> {
  static const _few = 4;

  /// Telegram finds no channel for less.
  static const _letters = 4;
  bool _all = false, _allSongs = false;

  bool _looking = false, _searched = false;
  String _next = '';
  Object? _problem;
  PostSearches? _searches;
  List<Song> _songs = const [];
  final _chats = <int, Chat>{};

  /// Grows with every query, so late answers can be ignored.
  int _turn = 0;

  @override
  void didUpdateWidget(TelegramResults old) {
    super.didUpdateWidget(old);
    if (old.query == widget.query) return;
    _turn++;
    _all = _allSongs = _looking = _searched = false;
    _next = '';
    _problem = _searches = null;
    _songs = const [];
  }

  Future<void> _findPosts() async {
    final ask = ref.read(askProvider);
    if (ask == null || _looking) return;
    // A search for the wrong words would be wasted.
    if (widget.typed() != widget.query) return;
    final turn = _turn, query = widget.query;
    final library = ref.read(libraryProvider);
    setState(() {
      _looking = true;
      _problem = null;
    });
    try {
      final found = await findPosts(ask, query, offset: _next);
      final searches = found == null ? await postSearches(ask, query) : null;
      if (!mounted || turn != _turn) return;
      _searches = found?.searches ?? searches ?? _searches;
      if (found != null) {
        for (final chat in found.chats) {
          library?.meet(chat);
          _chats[chat.id] = chat;
        }
        final had = {for (final song in _songs) song.key};
        _songs = [
          ..._songs,
          for (final song in found.songs)
            if (had.add(song.key)) song,
        ];
        _next = found.next;
        _searched = true;
      }
    } catch (error) {
      if (!mounted || turn != _turn) return;
      _problem = error;
    }
    setState(() => _looking = false);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(askProvider) == null) {
      return _text(
        widget.brief
            ? 'These are from your phone. Connect to Telegram to find more.'
            : 'Connect to Telegram to search in it.',
      );
    }
    final query = widget.query;
    if (widget.brief) return _brief(query);
    if (query.isEmpty) {
      return SliverMainAxisGroup(
        slivers: [
          _text('Finds public channels, and songs in their posts.'),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: RowGroup(
                children: [
                  GroupRow(
                    icon: Icons.person_outline_rounded,
                    title: 'Friends\' music',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FriendsPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    if (query.length < 2) return _text('Type a little more.');
    return SliverMainAxisGroup(
      slivers: [..._mine(query), ..._channels(query), ..._posts()],
    );
  }

  Widget _brief(String query) {
    const looking = SliverToBoxAdapter(child: _Looking());
    if (query != widget.typed()) return looking;
    final songs = ref.watch(foundSongsProvider(query));
    final chats = ref.watch(foundChatsProvider(query));
    if (songs.isLoading || chats.isLoading) return looking;
    return SliverMainAxisGroup(
      slivers: [
        ..._mine(query),
        if (chats.hasError || chats.value!.isNotEmpty || _short(query))
          ..._channels(query),
        ..._posts(),
      ],
    );
  }

  /// Songs in your own chats that only Telegram can find.
  List<Widget> _mine(String query) {
    final found = ref.watch(foundSongsProvider(query)).unwrapPrevious();
    final songs = found.value ?? const <Song>[];
    if (songs.isEmpty) return const [];
    final shown = _allSongs ? songs : songs.take(_few).toList();
    return [
      _heading('More from your chats'),
      _rows(shown, all: songs),
      if (songs.length > shown.length)
        _button(
          'Show all ${songs.length}',
          () => setState(() => _allSongs = true),
        ),
    ];
  }

  Widget _rows(List<Song> songs, {List<Song>? all}) =>
      SliverPrototypeExtentList.builder(
        prototypeItem: songRowSize,
        itemCount: songs.length,
        itemBuilder: (_, i) => Consumer(
          builder: (context, ref, _) {
            final song = songs[i];
            final chat =
                _chats[song.chatId] ?? ref.watch(chatProvider(song.chatId));
            return SongRow(
              song,
              chat: chat,
              artistToo: chat != null,
              onTap: () => _play(all ?? songs, i),
            );
          },
        ),
      );

  void _play(List<Song> songs, int start) {
    FocusScope.of(context).unfocus();
    widget.onOpen?.call();
    unawaited(playSongs(ref, songs, start: start, shuffled: isShuffled(ref)));
  }

  bool _short(String query) => query.runes.length < _letters;

  List<Widget> _channels(String query) {
    final found = ref.watch(foundChatsProvider(query));
    final chats = found.value ?? const <FoundChat>[];
    final shown = _all
        ? chats
        : chats.where((c) => c.songs != 0).take(_few).toList();
    return [
      _heading('Channels and groups'),
      if (found.isLoading)
        const SliverToBoxAdapter(
          child: EmptyLines(round: true, moving: true, rows: 3),
        )
      else if (found.error case final error?)
        _text(why(error))
      else if (chats.isEmpty)
        _text(
          _short(query)
              ? 'Type at least $_letters letters to find channels.'
              : 'No public channel has this name.',
        )
      else if (shown.isEmpty)
        _text('The channels with this name have no songs.'),
      SliverList.builder(
        itemCount: shown.length,
        itemBuilder: (_, i) => FoundRow(shown[i], onOpen: widget.onOpen),
      ),
      if (chats.length > shown.length)
        _button('Show all ${chats.length}', () => setState(() => _all = true)),
    ];
  }

  List<Widget> _posts() => [
    _heading('Songs in posts'),
    _rows(_songs),
    if (_looking)
      const SliverToBoxAdapter(child: _Busy())
    else ...[
      if (_problem case final problem?)
        _text(why(problem))
      else if (_usedUp)
        _text(_wait(_searches!.wait))
      else if (_searched && _songs.isEmpty)
        _text('No songs in these posts.'),
      if (!_searched && !_usedUp)
        _button('Search all public posts', _findPosts)
      else if (_next.isNotEmpty)
        _button('Look for more', _findPosts),
      if (!_usedUp) _left(),
    ],
  ];

  /// Telegram sells more searches for Stars, which we don't use.
  bool get _usedUp => switch (_searches) {
    (left: 0, wait: _, free: false) when !_searched => true,
    _ => false,
  };

  String _wait(Duration wait) {
    final at = TimeOfDay.fromDateTime(DateTime.now().add(wait));
    return wait == Duration.zero
        ? 'Telegram has no free searches left for you today.'
        : 'Telegram has no free searches left for you. '
              'The next one is at ${at.format(context)}.';
  }

  Widget _left() => switch (_searches) {
    (:final left, wait: _, free: _) when _searched => _text(
      left == 1
          ? 'You have 1 free search left today.'
          : 'You have $left free searches left today.',
    ),
    _ when _searched => const SliverToBoxAdapter(child: SizedBox.shrink()),
    _ => _text('Telegram gives you a few of these searches each day.'),
  };

  Widget _heading(String text) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    sliver: SliverToBoxAdapter(child: Heading(text)),
  );

  Widget _text(String text) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    sliver: SliverToBoxAdapter(child: Hint(text)),
  );

  Widget _button(String text, VoidCallback onPressed) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    sliver: SliverToBoxAdapter(
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: onPressed,
        child: Text(text),
      ),
    ),
  );
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(16),
    child: Center(child: CircularProgressIndicator()),
  );
}

class _Looking extends StatelessWidget {
  const _Looking();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
    child: Row(
      children: [
        SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            strokeCap: StrokeCap.round,
            color: context.look.accent,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(child: Line('Looking on Telegram…', size: 15)),
      ],
    ),
  );
}
