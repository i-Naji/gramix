import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/indexer.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_sync.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/find/found.dart';
import 'package:gramix/ui/features/library/chat_header.dart';
import 'package:gramix/ui/features/library/list_menu.dart';
import 'package:gramix/ui/features/library/playlist_order_page.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_pager.dart';
import 'package:gramix/ui/features/library/song_row.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/first_search.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/library/sorting.dart';
import 'package:gramix/ui/features/post/tags.dart';

/// A long list of songs, such as a chat, an artist or a playlist.
class SongPage extends ConsumerStatefulWidget {
  const SongPage({
    super.key,
    required this.title,
    required this.within,
    this.chat,
    this.empty = const Empty(
      Icons.music_note_outlined,
      'No songs yet',
      'Songs show up here once Gramix finds them in your chats.',
    ),
  });
  final String title;
  final Within within;

  final Chat? chat;
  final Empty empty;
  @override
  ConsumerState<SongPage> createState() => _SongPageState();
}

class _SongPageState extends ConsumerState<SongPage> {
  final _scroll = ScrollController();
  final _query = TextEditingController();
  Timer? _typing;
  bool _searching = false, _sorted = false;
  late String _title = widget.title;
  late var _pager = _open(
    ref.read(libraryProvider)!,
    savedOrder(ref.read(settingsProvider), widget.within),
  );

  SongPager _open(Library library, SongOrder? order) => SongPager(
    library,
    within: widget.within,
    order: order,
    canMove: () => _atTop,
    ask: () {
      final chat = widget.within.chat;
      if (chat == null || ref.read(askProvider) == null) return null;
      final client = ref.read(sessionProvider.notifier).client;
      return client == null
          ? null
          : (from, query) {
              Future<ChatAudioPage> next() =>
                  client.chatAudio(chat, from: from, query: query);
              return ref.read(sessionProvider).library?.first(next) ?? next();
            };
    },
  );

  /// Opens the list again after a damaged library was replaced.
  void _reopen(Library library) {
    // Playlist ids start again in a new library.
    final route = ModalRoute.of(context);
    if (widget.within.playlist != null && route != null && !route.isFirst) {
      final pages = Navigator.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) pages.removeRoute(route);
      });
      return;
    }
    final old = _pager;
    setState(() => _pager = _open(library, old.order));
    if (old.query.isNotEmpty) unawaited(_pager.search(old.query));
    old.dispose();
  }

  LibrarySync? _sync;

  bool get _atTop => !_scroll.hasClients || _scroll.offset < 40;

  @override
  void initState() {
    super.initState();
    _sync = ref.read(sessionProvider).library;
    _scroll.addListener(() {
      if (_atTop) unawaited(_pager.catchUp());
    });
    unawaited(
      ref.read(settingsProvider.notifier).loaded.then((_) {
        if (!mounted || _sorted) return;
        final order = savedOrder(ref.read(settingsProvider), widget.within);
        if (order != null && order != _pager.order) _pager.sort(order);
      }),
    );
    if (widget.within.chat case final chat?) {
      unawaited(ref.read(sessionProvider).library?.freshen(chat));
    }
  }

  @override
  void dispose() {
    if (widget.within.chat case final chat?) _sync?.leave(chat);
    _typing?.cancel();
    _pager.dispose();
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  void _search(String text) {
    ref.read(sessionProvider).library?.hold();
    _typing?.cancel();
    _typing = Timer(searchPause, _searchNow);
  }

  /// Runs a waiting search now, before the list is played or downloaded.
  Future<void> _searchNow() async {
    _typing?.cancel();
    if (_query.text == _pager.query) return _pager.ready;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _pager.search(_query.text);
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching && _query.text.isNotEmpty) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else if (widget.chat != null && _scroll.hasClients) {
      // The header shrinks for the field, so keep the rows in place.
      final at = _scroll.offset, by = ChatHeader.folds(context);
      if (_searching) {
        _scroll.jumpTo(max(0, at - by));
      } else if (at > 0) {
        _scroll.jumpTo(at + by);
      }
    }
    if (_searching || _query.text.isEmpty) return;
    _query.clear();
    _typing?.cancel();
    unawaited(_pager.search(''));
  }

  Future<void> _sort() async {
    final within = widget.within;
    final order = await pickOrder(
      context,
      values: [
        for (final order in SongOrder.values)
          if (order != SongOrder.mine || within.isMine) order,
      ],
      value: _pager.order,
      label: (order) => orderName(order, within),
    );
    if (order != null && mounted) await _sortBy(order);
  }

  Future<void> _sortBy(SongOrder order) async {
    _sorted = true;
    final within = widget.within;
    unawaited(
      ref.read(settingsProvider.notifier).set(orderKey(within), order.name),
    );
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _pager.sort(order);
  }

  Future<void> _play(int index) async {
    FocusScope.of(context).unfocus();
    final query = _pager.query, order = _pager.order;
    if (isShuffled(ref)) {
      await playWithin(
        ref,
        widget.within,
        from: _pager.songs[index],
        query: query,
        order: order,
      );
      return;
    }
    final (songs, start) = _pager.queueFrom(index);
    await playSongs(
      ref,
      songs,
      start: start,
      list: SongList(widget.within, query: query, order: order),
    );
  }

  Future<void> _menu() {
    final within = widget.within, chat = widget.chat;
    final playlist = within.playlist;
    final some = _pager.hasSongs;
    return showListMenu(
      context,
      title: _title,
      chat: within.chat,
      rows: [
        if (some)
          MenuRow(
            Icons.swap_vert_rounded,
            'Sort by',
            detail: orderName(_pager.order, within),
            onTap: _sort,
          ),
        if (some && !within.saved && ref.read(downloadsProvider) != null)
          MenuRow(
            Icons.download_for_offline_outlined,
            _pager.isPart && _pager.query.isEmpty
                ? 'Download the newest'
                : 'Download all',
            detail: _pager.counted && _pager.count > 0
                ? songCount(_pager.count)
                : null,
            onTap: () async {
              await _searchNow();
              if (!mounted) return;
              await saveAll(
                context,
                ref,
                within,
                query: _pager.query,
                shown: _pager.query.isEmpty ? const [] : _pager.songs,
              );
            },
          ),
        if (chat?.kind == ChatKind.channel && ref.read(askProvider) != null)
          MenuRow(
            Icons.hub_outlined,
            'Similar channels',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => SimilarPage(chat!))),
          ),
        if (playlist != null) ...[
          MenuRow(
            Icons.reorder_rounded,
            'Change order',
            onTap: () => _arrange(playlist),
          ),
          MenuRow(
            Icons.edit_outlined,
            'Rename',
            onTap: () => _rename(playlist),
          ),
          MenuRow(
            Icons.delete_outline_rounded,
            'Delete playlist',
            danger: true,
            onTap: () => _delete(playlist),
          ),
        ],
        if (within.saved && some)
          MenuRow(
            Icons.delete_outline_rounded,
            'Remove all downloads',
            danger: true,
            onTap: () => removeSaves(context, ref),
          ),
      ],
    );
  }

  Future<void> _arrange(int id) async {
    var moved = false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PlaylistOrderPage(id, title: _title, onMove: () => moved = true),
      ),
    );
    if (moved && mounted) await _sortBy(SongOrder.mine);
  }

  Future<void> _rename(int id) async {
    final name = await askName(
      context,
      title: 'Rename playlist',
      initial: _title,
    );
    if (name == null || !mounted) return;
    setState(() => _title = name);
    await ref.read(libraryProvider)?.renamePlaylist(id, name);
  }

  Future<void> _delete(int id) async {
    final library = ref.read(libraryProvider);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text('Delete ${drawable(_title)}?'),
        content: const Text('The songs stay in your chats.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    Navigator.pop(context);
    await library?.deletePlaylist(id);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryProvider, (_, now) {
      if (now != null) _reopen(now);
    });
    ref.listen(askProvider, (_, now) {
      if (now != null) unawaited(_pager.retry());
    });
    final sync = ref.watch(sessionProvider.select((s) => s.library));
    // Needed for a tap on the status bar or on the tab.
    return PrimaryScrollController(
      controller: _scroll,
      child: Scaffold(
        body: BackdropGroup(
          child: ListenableBuilder(
            listenable: Listenable.merge([_pager, ?sync?.status]),
            builder: (context, _) {
              final songs = _pager.songs;
              final index =
                  sync?.status.value ?? (stage: IndexStage.idle, until: null);
              final note = _note(index), empty = _empty(index);
              return CustomScrollView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  _bar(),
                  if (_searching)
                    PinnedHeaderSliver(
                      child: Frost(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: SearchField(
                            controller: _query,
                            autofocus: true,
                            hint: 'Song or artist',
                            busy: !_pager.loaded,
                            onChanged: _search,
                            onClear: _searchNow,
                          ),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    sliver: SliverList.list(
                      children: [
                        if (_pager.hasSongs || _query.text.isNotEmpty) ...[
                          _buttons(),
                          const SizedBox(height: 6),
                          if (widget.chat?.kind == ChatKind.saved) const Tags(),
                        ],
                        if (widget.within.saved) const SaveStatus(),
                        if (note != null) Hint(note),
                        if (_onlyHere case final hint?) Hint(hint),
                      ],
                    ),
                  ),
                  if (empty != null)
                    EmptySliver(empty)
                  else if (!_pager.loaded && songs.isEmpty)
                    const SliverToBoxAdapter(child: EmptyLines()),
                  SliverPrototypeExtentList.builder(
                    prototypeItem: songRowSize,
                    itemCount: songs.length,
                    itemBuilder: (context, i) {
                      if (i >= songs.length - 40) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) unawaited(_pager.more());
                        });
                      }
                      return SongRow(
                        songs[i],
                        playlist: widget.within.playlist,
                        onTap: () => _play(i),
                      );
                    },
                  ),
                  if (_pager.loaded && _pager.goesFar)
                    SliverToBoxAdapter(child: _further()),
                  if (empty == null) const SliverToBoxAdapter(child: EndRoom()),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Why an order of a big chat doesn't have all of its songs.
  String? get _onlyHere {
    final depth = _pager.depth;
    if (depth?.from == null || !_pager.hasSongs) return null;
    if (_pager.order == SongOrder.newest) return null;
    return 'Only the ${songCount(depth!.kept)} on this phone are sorted. '
        'Telegram has the older ones, newest first.';
  }

  /// Below the last stored song, while Telegram looks for older ones.
  Widget _further() {
    final problem = _pager.problem;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: problem == null
          ? SizedBox(
              height: 26,
              child: !_pager.asking
                  ? null
                  : const Center(
                      child: SizedBox.square(
                        dimension: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          semanticsLabel: 'Loading older songs',
                        ),
                      ),
                    ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Hint(why(problem)),
                if (problem is! NoConnection)
                  TextButton(
                    onPressed: _pager.retry,
                    child: const Text('Try again'),
                  ),
              ],
            ),
    );
  }

  Widget _bar() {
    final chat = widget.chat;
    final canSearch = _searching || _pager.hasSongs;
    final hint = _searching ? 'Close search' : 'Search in this list';
    final icon = _searching ? Icons.close_rounded : Icons.search_rounded;
    final menu = [
      if (canSearch)
        IconButton(tooltip: hint, onPressed: _toggleSearch, icon: Icon(icon)),
      if (_pager.hasSongs || widget.within.playlist != null)
        IconButton(
          tooltip: 'More',
          onPressed: _menu,
          icon: const Icon(Icons.more_horiz_rounded),
        ),
    ];
    if (chat == null) {
      return SliverAppBar(
        pinned: true,
        backgroundColor: Colors.transparent,
        flexibleSpace: const Frost(child: SizedBox.expand()),
        actions: menu,
        title: Text(
          drawable(_title),
          style: TextStyle(fontWeight: heavy, fontSize: 24),
        ),
      );
    }
    final count = _pager.totals, depth = _pager.depth;
    return ChatHeader(
      chat,
      title: _title,
      detail: [
        kindName(chat.kind),
        if (depth != null && depth.from != null) ...[
          if (depth.total case final all?)
            songCount(all)
          else if (depth.kept > 0)
            'more than ${songCount(depth.kept)}',
        ] else if (_pager.counted) ...[
          songCount(count.songs),
          listeningTime(count.length),
        ],
      ].join(', '),
      small: _searching,
      actions: [
        if (canSearch)
          OnPicture(tooltip: hint, onPressed: _toggleSearch, icon: icon),
        OnPicture(
          tooltip: 'More',
          onPressed: _menu,
          icon: Icons.more_horiz_rounded,
        ),
      ],
    );
  }

  Widget _buttons() {
    Future<void> play({required bool shuffled}) async {
      await _searchNow();
      if (!mounted) return;
      Future<void> shown() {
        final (some, _) = _pager.queueFrom(0);
        final list = SongList(
          widget.within,
          query: _pager.query,
          order: _pager.order,
        );
        return playSongs(ref, some, shuffled: shuffled, list: list);
      }

      if (_pager.isPart && _pager.songs.isNotEmpty && !shuffled) return shown();
      final found = await playWithin(
        ref,
        widget.within,
        query: _pager.query,
        shuffled: shuffled,
        order: _pager.order,
      );
      if (!found && mounted && _pager.songs.isNotEmpty) await shown();
    }

    return PlayButtons(
      onPlay: () => play(shuffled: false),
      onShuffle: () => play(shuffled: true),
    );
  }

  /// Says why there are no songs, unless the search still runs.
  Empty? _empty(IndexStatus index) {
    if (!_pager.loaded || _pager.hasSongs || _pager.goesFar) return null;
    if (_query.text.trim().isNotEmpty) {
      return noMatches(() {
        _query.clear();
        _searchNow();
      });
    }
    final mine = widget.within.isMine;
    return mine || searchNote(context, index) == null ? widget.empty : null;
  }

  String? _note(IndexStatus index) {
    if (!_pager.loaded || _pager.hasSongs) return null;
    return _query.text.trim().isEmpty ? searchNote(context, index) : null;
  }
}
