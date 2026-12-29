import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/matches.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/chats/chats_page.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/artists_page.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/first_search.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_pager.dart';
import 'package:gramix/ui/features/library/song_row.dart';
import 'package:gramix/ui/features/search/song_filter.dart';
import 'package:gramix/ui/features/search/telegram_results.dart';
import 'package:gramix/ui/features/settings/connection_title.dart';

enum _Kind {
  all('All'),
  songs('Songs'),
  artists('Artists'),
  chats('Chats'),
  telegram('Telegram');

  const _Kind(this.label);
  final String label;
}

/// Finds songs, artists and chats in the library and in Telegram.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _query = TextEditingController();
  final _list = GlobalKey<TopScrollState>();
  Timer? _typing, _asking;
  _Kind _kind = _Kind.all;
  var _filter = const SongFilter();

  /// The words sent to Telegram, a little later than the field.
  String _far = '';

  SongPager? _pager;
  SongFilter? _opened;

  final _artists = Matches<ArtistSongs>((a) => a.words, folded: true);
  final _chats = Matches<ChatSongs>((c) => c.chat.title);
  final _waiting = Matches<Chat>((c) => c.title);

  static const _few = 3, _fewSongs = 8;

  String get _text => _query.text.trim();
  bool get _filtered => _filter.count > 0;

  @override
  void dispose() {
    _typing?.cancel();
    _asking?.cancel();
    _pager?.dispose();
    _query.dispose();
    super.dispose();
  }

  void _typed() {
    ref.read(sessionProvider).library?.hold();
    _typing?.cancel();
    _typing = Timer(searchPause, _search);
    _askLater();
  }

  /// Telegram isn't asked for every letter.
  void _askLater() {
    _asking?.cancel();
    if (_text.isEmpty) {
      _far = '';
    } else if (_text != _far) {
      _asking = Timer(
        const Duration(milliseconds: 600),
        () => setState(() => _far = _text),
      );
    }
  }

  void _searchNow() {
    _typing?.cancel();
    _askLater();
    _search();
  }

  void _search() {
    _list.currentState?.restart();
    final library = ref.read(libraryProvider);
    final wanted =
        _kind == _Kind.songs ||
        _kind == _Kind.all && (words(_text).isNotEmpty || _filtered);
    if (library == null || !wanted) return setState(_drop);
    if (_opened != _filter) _drop();
    final pager = _pager;
    if (pager == null) {
      _opened = _filter;
      _pager = SongPager(
        library,
        within: _filter.within,
        order: _filter.order,
        query: _text,
        canMove: () => _list.currentState?.atTop ?? true,
        countChats: true,
        countAll: false,
      );
    } else if (pager.query != _text) {
      unawaited(pager.search(_text));
    }
    setState(() {});
  }

  void _drop() {
    _pager?.dispose();
    _pager = _opened = null;
  }

  void _show(_Kind kind) {
    if (kind == _kind) return;
    _kind = kind;
    _searchNow();
  }

  void _look(String text) {
    FocusManager.instance.primaryFocus?.unfocus();
    _query.text = text;
    _far = text;
    _searchNow();
  }

  Future<void> _pickFilter() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final filter = await pickFilter(context, now: _filter);
    if (filter == null || !mounted) return;
    _setFilter(filter);
  }

  void _setFilter(SongFilter filter) {
    _filter = filter;
    if (_filtered) _kind = _Kind.songs;
    _searchNow();
  }

  void _remember([String? found]) {
    final text = found ?? _text;
    if (text.length < 2) return;
    unawaited(
      ref
          .read(settingsProvider.notifier)
          .set(
            _recentKey,
            [
              text,
              for (final old in _recent(ref.read(settingsProvider)))
                if (words(old) != words(text)) old,
            ].take(8).toList(),
          ),
    );
  }

  Future<void> _play(int index) async {
    FocusScope.of(context).unfocus();
    _remember();
    final pager = _pager!, query = pager.query;
    if (isShuffled(ref)) {
      await playWithin(
        ref,
        pager.within,
        from: pager.songs[index],
        query: query,
        order: pager.order,
      );
      return;
    }
    final (songs, start) = pager.queueFrom(index);
    await playSongs(
      ref,
      songs,
      start: start,
      list: SongList(pager.within, query: query, order: pager.order),
    );
  }

  bool _isAsking() {
    if (_kind != _Kind.telegram && (_kind != _Kind.all || _filtered)) {
      return false;
    }
    if (_text.length < 2 || ref.watch(askProvider) == null) return false;
    return _text != _far ||
        ref.watch(foundSongsProvider(_far)).isLoading ||
        ref.watch(foundChatsProvider(_far)).isLoading;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryProvider, (_, _) {
      _drop();
      _search();
    });
    ref.listen(hidesArchiveProvider.select((h) => h.value), (was, now) {
      if (was == null || now == null) return;
      _drop();
      _search();
    });
    ref.listen(chatFoldersProvider.select((f) => archiveIn(f.value)?.chats), (
      was,
      now,
    ) {
      if (now == null || ref.read(hidesArchiveProvider).value == false) return;
      final hidden = now.difference(was ?? const {});
      if (_filter.folder == archive ||
          !(_pager?.songs.any((s) => hidden.contains(s.chatId)) ?? false)) {
        return;
      }
      _drop();
      _search();
    });
    final pager = _pager;
    final mixed = _kind == _Kind.all && !_filtered;
    return Scaffold(
      // The keyboard closes when the list scrolls.
      resizeToAvoidBottomInset: false,
      body: NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          unawaited(_pager?.catchUp());
          return false;
        },
        child: ListenableBuilder(
          listenable: Listenable.merge([?pager]),
          builder: (context, _) => TopScroll(
            key: _list,
            title: const TabTitle('Search', live: ConnectionTitle.new),
            pinned: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: SearchField(
                          controller: _query,
                          hint: switch (_kind) {
                            _Kind.all => 'Songs, artists and chats',
                            _Kind.artists => 'Find an artist',
                            _Kind.chats => 'Find a chat',
                            _Kind.telegram => 'Channels, artists and songs',
                            _ => 'Song or artist',
                          },
                          busy: pager?.loaded == false || _isAsking(),
                          onChanged: (_) => _typed(),
                          onClear: _searchNow,
                          onDone: _remember,
                        ),
                      ),
                      _FilterButton(
                        _kind == _Kind.songs || _kind == _Kind.all
                            ? _filter.count
                            : 0,
                        onTap: _pickFilter,
                      ),
                    ],
                  ),
                ),
                Pills(
                  values: _Kind.values,
                  value: _kind,
                  label: (kind) => kind.label,
                  onChanged: _show,
                ),
              ],
            ),
            slivers: switch (_kind) {
              _Kind.telegram => [
                TelegramResults(
                  _far,
                  typed: () => _text,
                  onOpen: () => _remember(_far),
                ),
              ],
              _Kind.artists => _allArtists(),
              _Kind.chats => _allChats(),
              _ when pager == null => _start(),
              _ when mixed => _mixed(pager),
              _ => _onlySongs(pager),
            },
          ),
        ),
      ),
    );
  }

  /// Before typing: the last searches and the top artists.
  List<Widget> _start() {
    final recent = _recent(ref.watch(settingsProvider));
    final artists = ref.watch(artistsProvider).value;
    final top = _byCount(artists);
    return [
      if (recent.isNotEmpty) ...[
        _heading(
          'Recent searches',
          action: 'Clear',
          onTap: () => ref
              .read(settingsProvider.notifier)
              .set(_recentKey, const <String>[]),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: Wrap(
              spacing: 8,
              children: [
                for (final text in recent)
                  Pill(drawable(text), onTap: () => _look(text)),
              ],
            ),
          ),
        ),
      ],
      if (top.isNotEmpty) ...[
        _heading(
          'Your artists',
          action: top.length > 12 ? 'Show all' : null,
          onTap: () => _show(_Kind.artists),
        ),
        SliverList.builder(
          itemCount: top.length > 12 ? 12 : top.length,
          itemBuilder: (_, i) => ArtistRow(top[i]),
        ),
      ] else if (artists == null)
        const SliverToBoxAdapter(child: EmptyLines(round: true, moving: true))
      else if (recent.isEmpty)
        const FirstSearch(
          round: true,
          none: Empty(
            Icons.search_rounded,
            'Find your music',
            'Look for songs, artists and chats, or for channels on Telegram.',
          ),
        ),
    ];
  }

  List<ArtistSongs>? _counted;
  List<ArtistSongs> _most = const [];

  List<ArtistSongs> _byCount(List<ArtistSongs>? artists) {
    if (identical(artists, _counted)) return _most;
    _counted = artists;
    return _most = [...?artists]..sort((a, b) => b.songs - a.songs);
  }

  /// An exact match first, then the ones with the most songs.
  List<ArtistSongs> _named(List<ArtistSongs>? artists) {
    final found = _artists.of(_byCount(artists), _text);
    final name = words(_text);
    final at = found.indexWhere(
      (artist) => artist.words.split('\n').contains(name),
    );
    return at < 1
        ? found
        : [found[at], ...found.take(at), ...found.skip(at + 1)];
  }

  List<Widget> _allArtists() {
    final all = ref.watch(artistsProvider).value;
    final found = _text.isEmpty ? _byCount(all) : _named(all);
    return [
      if (all == null)
        const SliverToBoxAdapter(child: EmptyLines(round: true, moving: true))
      else if (found.isEmpty)
        EmptySliver(
          _text.isNotEmpty
              ? _noMatches()
              : const Empty(
                  Icons.person_outline_rounded,
                  'No artists yet',
                  'They show up here with the songs in your chats.',
                ),
        ),
      SliverList.builder(
        itemCount: found.length,
        itemBuilder: (_, i) => ArtistRow(found[i], onOpen: _remember),
      ),
    ];
  }

  List<Widget> _allChats() {
    final all = ref.watch(chatsProvider).value;
    final found = _chats.of(all, _text), waiting = _unread();
    return [
      if (all == null)
        const SliverToBoxAdapter(child: EmptyLines(round: true, moving: true))
      else if (found.isEmpty && waiting.isEmpty)
        EmptySliver(
          _text.isNotEmpty
              ? _noMatches()
              : const Empty(
                  Icons.chat_bubble_outline_rounded,
                  'No music found',
                  'Chats show up here when Gramix finds songs in them.',
                ),
        ),
      SliverList.builder(
        itemCount: found.length,
        itemBuilder: (_, i) => ChatRow(found[i], onOpen: _remember),
      ),
      SliverList.builder(
        itemCount: waiting.length,
        itemBuilder: (_, i) => WaitingRow(waiting[i], onOpen: _remember),
      ),
    ];
  }

  /// Chats without songs so far, found by name.
  List<Chat> _unread() {
    if (_text.isEmpty) return const [];
    final found = _waiting.of(
      ref.watch(waitingChatsProvider(false)).value,
      _text,
    );
    final listed = {
      for (final c in ref.watch(everyChatProvider).value ?? const <ChatSongs>[])
        c.chat.id,
    };
    return [
      for (final chat in found)
        if (!listed.contains(chat.id)) chat,
    ];
  }

  /// The first few of each kind, then what Telegram adds.
  List<Widget> _mixed(SongPager pager) {
    final artists = _named(ref.watch(artistsProvider).value);
    final chats = _chats.of(ref.watch(chatsProvider).value, _text);
    final waiting = _unread();
    final songs = pager.songs;
    final nothing =
        pager.loaded &&
        songs.isEmpty &&
        artists.isEmpty &&
        chats.isEmpty &&
        waiting.isEmpty;
    final far = _text.length > 1;
    return [
      if (artists.isNotEmpty) ...[
        _heading(
          'Artists',
          action: artists.length > _few ? 'Show all' : null,
          onTap: () => _show(_Kind.artists),
        ),
        SliverList.list(
          children: [
            for (final artist in artists.take(_few))
              ArtistRow(artist, onOpen: _remember),
          ],
        ),
      ],
      if (chats.isNotEmpty || waiting.isNotEmpty) ...[
        _heading(
          'Chats',
          action: chats.length + waiting.length > _few ? 'Show all' : null,
          onTap: () => _show(_Kind.chats),
        ),
        SliverList.list(
          children: [
            for (final chat in chats.take(_few))
              ChatRow(chat, onOpen: _remember),
            for (final chat in waiting.take(max(0, _few - chats.length)))
              WaitingRow(chat, onOpen: _remember),
          ],
        ),
      ],
      if (songs.isNotEmpty) ...[
        _heading(
          'Songs',
          action: songs.length > _fewSongs ? 'Show all' : null,
          onTap: () => _show(_Kind.songs),
        ),
        _rows(pager, most: _fewSongs),
      ] else if (!pager.loaded)
        const SliverToBoxAdapter(child: EmptyLines(moving: true)),
      if (nothing && (!far || ref.watch(askProvider) == null))
        EmptySliver(_noMatches())
      else ...[
        if (nothing)
          const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: Hint('No matches in your music.'),
            ),
          ),
        if (far)
          TelegramResults(
            _far,
            typed: () => _text,
            onOpen: _remember,
            brief: true,
          ),
      ],
    ];
  }

  List<Widget> _onlySongs(SongPager pager) => [
    if (_filtered)
      _heading(
        _filter.count == 1 ? '1 filter is on' : '${_filter.count} filters on',
        action: 'Clear filters',
        onTap: () => _setFilter(const SongFilter()),
      ),
    if (pager.songs.isNotEmpty)
      _rows(pager)
    else if (!pager.loaded)
      const SliverToBoxAdapter(child: EmptyLines(moving: true))
    else
      EmptySliver(switch (_filter) {
        SongFilter(liked: true) when _text.isEmpty => const Empty(
          Icons.favorite_border_rounded,
          'No liked songs yet',
          'Tap the heart on a song to keep it here.',
        ),
        SongFilter(saved: true) when _text.isEmpty => const Empty(
          Icons.download_for_offline_outlined,
          'No downloads yet',
          'Songs you download play without internet.',
        ),
        _ when _filtered => Empty(
          Icons.filter_alt_off_outlined,
          'No songs fit',
          'Try other words or fewer filters.',
          action: (
            label: 'Clear filters',
            onTap: (_) => _setFilter(const SongFilter()),
          ),
        ),
        _ when _text.isNotEmpty => _noMatches(),
        _ => const Empty(
          Icons.music_note_outlined,
          'No songs yet',
          'Songs show up here once Gramix finds them in your chats.',
        ),
      }),
  ];

  Widget _rows(SongPager pager, {int? most}) {
    final songs = pager.songs;
    return SliverPrototypeExtentList.builder(
      prototypeItem: songRowSize,
      itemCount: most == null || songs.length < most ? songs.length : most,
      itemBuilder: (context, i) {
        if (most == null && i >= songs.length - 40) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_pager?.more());
          });
        }
        return SongRow(
          songs[i],
          chats: pager.chatsWith(songs[i]),
          onTap: () => _play(i),
        );
      },
    );
  }

  Empty _noMatches() => noMatches(() {
    _query.clear();
    _searchNow();
  });

  Widget _heading(String text, {String? action, VoidCallback? onTap}) =>
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
        sliver: SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(child: Heading(text)),
              if (action != null)
                TextButton(onPressed: onTap, child: Text(action)),
            ],
          ),
        ),
      );
}

const _recentKey = 'searches';
List<String> _recent(Map<String, Object?> settings) =>
    switch (settings[_recentKey]) {
      final List<Object?> texts => [...texts.whereType<String>()],
      _ => const [],
    };

class _FilterButton extends StatelessWidget {
  const _FilterButton(this.count, {required this.onTap});
  final int count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: count == 0 ? 'Filter songs' : 'Filter songs, $count on',
    onPressed: onTap,
    icon: Badge(
      isLabelVisible: count > 0,
      backgroundColor: context.look.fill,
      textColor: Colors.white,
      label: Text('$count'),
      child: Icon(
        Icons.tune_rounded,
        size: 26,
        color: count > 0 ? context.look.accent : null,
      ),
    ),
  );
}
