import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/first_search.dart';
import 'package:gramix/ui/features/library/song_actions.dart';
import 'package:gramix/ui/features/library/song_pager.dart';
import 'package:gramix/ui/features/library/song_row.dart';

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

  /// The words sent to Telegram, a little later than the field.
  String _far = '';

  SongPager? _pager;

  String get _text => _query.text.trim();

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
    if (library == null || words(_text).isEmpty) return setState(_drop);
    final pager = _pager;
    if (pager == null) {
      _pager = SongPager(
        library,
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
  }

  Future<void> _play(int index) async {
    FocusScope.of(context).unfocus();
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
    if (_kind != _Kind.telegram && (_kind != _Kind.all)) {
      return false;
    }
    if (_text.length < 2) return false;
    return _text != _far;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryProvider, (_, _) {
      _drop();
      _search();
    });
    final pager = _pager;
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
            title: const TabTitle('Search'),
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
                          hint: 'Song or artist',
                          busy: pager?.loaded == false || _isAsking(),
                          onChanged: (_) => _typed(),
                          onClear: _searchNow,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            slivers: pager == null
                ? const [
                    EmptySliver(
                      Empty(
                        Icons.search_rounded,
                        'Find your music',
                        'Look for songs and artists.',
                      ),
                    ),
                  ]
                : _onlySongs(pager),
          ),
        ),
      ),
    );
  }

  List<Widget> _onlySongs(SongPager pager) => [
    if (pager.songs.isNotEmpty)
      _rows(pager)
    else if (!pager.loaded)
      const SliverToBoxAdapter(child: EmptyLines(moving: true))
    else
      EmptySliver(_noMatches()),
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
}
