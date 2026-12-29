import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/telegram.dart';

/// Asks Telegram for songs of a chat with these words, before a message.
typedef AskChat = Future<ChatAudioPage> Function(int from, String query);

/// The part of a list that is loaded. A chat goes on with Telegram's songs.
class SongPager extends ChangeNotifier {
  SongPager(
    this.library, {
    this.within = const Within(),
    required this.canMove,
    this.countChats = false,
    this.countAll = true,
    this.ask,
    String query = '',
    SongOrder? order,
    this.calm = const Duration(milliseconds: 400),
    this.pause = const Duration(milliseconds: 500),
  }) : _order = order ?? within.order {
    _changes = library.changes.listen((_) {
      _late = true;
      _soon ??= Timer(calm, () {
        _soon = null;
        unawaited(catchUp());
      });
    }, onError: (Object _) {});
    unawaited(search(query));
  }
  final Library library;
  final Within within;

  /// False while new songs on top would move the list under the finger.
  final bool Function() canMove;

  /// Looks up [chatsWith] once for each page.
  final bool countChats;

  /// Null while nobody can be asked.
  final AskChat? Function()? ask;

  /// Keeps [totals], which reads every song for each search.
  final bool countAll;
  final _chats = <String, int>{};

  int chatsWith(Song song) => _chats[song.uniqueId] ?? 1;

  /// Changes come in bursts while songs are being found.
  final Duration calm;

  /// Telegram is not asked for every letter.
  final Duration pause;

  static const _size = 100;
  static const _queue = 500, _before = 100;

  List<Song> songs = [];

  /// The keys of [songs], and those of them that Telegram sent.
  final _had = <String>{};
  var _farSongs = <Song>[];
  Totals totals = (songs: 0, length: Duration.zero);
  int get count => totals.songs;

  bool counted = false;
  bool get hasSongs => songs.isNotEmpty || count > 0;

  bool loaded = false;

  /// How much of the chat is stored. Null for other lists.
  ChatDepth? depth;

  /// Telegram has older songs than the phone.
  bool get isPart => depth?.from != null;

  /// The phone has nothing more, and Telegram may.
  bool get goesFar => _end && _far != null;

  bool asking = false;

  /// Why Telegram did not answer.
  Object? problem;

  String get query => _query;
  String _query = '';
  SongOrder get order => _order;
  SongOrder _order;

  Song? _last;
  bool _end = false, _late = false, _gone = false;

  /// Where Telegram's songs go on. Null when there are none.
  int? _far, _start;

  (String, SongOrder)? _shown;

  Future<void> get ready => _loading ?? Future.value();

  /// Pages in a row that can be without a new song.
  static const _empty = 10;
  int _turn = 0, _searches = 0;
  Future<void>? _more, _loading;
  late final StreamSubscription<void> _changes;
  StreamSubscription<Totals>? _counts;
  Timer? _soon;

  Future<void> search(String query) async {
    _query = query;
    loaded = false;
    if (countAll) {
      unawaited(_counts?.cancel());
      _counts = null;
      totals = (songs: 0, length: Duration.zero);
      counted = false;
    }
    final search = ++_searches;
    await _reload();
    if (!countAll || _gone || search != _searches) return;
    _counts = library.totals(query: query, within: within).listen((now) {
      totals = now;
      counted = true;
      if (!_gone) notifyListeners();
    }, onError: (Object _) {});
  }

  Future<void> sort(SongOrder order) {
    _order = order;
    return _reload();
  }

  /// Shows what changed since the list was loaded.
  Future<void> catchUp() async {
    if (!_late || _gone || asking) return;
    if (!canMove()) {
      final had = {..._chats};
      await _dropRemoved();
      return _countAgain(had);
    }
    await _reload(keep: true);
  }

  /// Removes songs that were just taken out of a list.
  Future<void> _dropRemoved() async {
    if (!within.isMine || songs.isEmpty) return;
    final turn = _turn;
    final now = await _page(limit: songs.length + _size);
    if (turn != _turn || _gone) return;
    String name(Song s) => s.uniqueId.isEmpty ? s.key : s.uniqueId;
    final left = {for (final song in now) name(song)};
    final kept = [
      for (final song in songs)
        if (left.contains(name(song))) song,
    ];
    if (kept.length == songs.length) return;
    _show(kept);
    notifyListeners();
  }

  void _show(List<Song> all) {
    songs = all;
    _had
      ..clear()
      ..addAll([for (final song in all) song.key]);
  }

  Future<void> _countAgain(Map<String, int> had) async {
    if (!countChats || songs.isEmpty) return;
    try {
      await _count(songs);
    } catch (_) {
      return;
    }
    if (!_gone && !mapEquals(had, _chats)) notifyListeners();
  }

  Future<void> _count(List<Song> of) async {
    final files = {for (final song in of) song.uniqueId};
    final found = await library.chatCounts(files);
    _chats
      ..removeWhere((file, _) => files.contains(file))
      ..addAll(found);
  }

  Future<void> _reload({bool keep = false}) => _loading = _first(keep);

  /// With [keep], what Telegram sent for the same words stays.
  Future<void> _first(bool keep) async {
    final turn = ++_turn, before = depth?.from;
    _more = null;
    _late = asking = false;
    ChatDepth? now;
    if (within.chat case final chat? when ask != null) {
      try {
        now = await library.depthNow(chat);
      } catch (error) {
        library.failed(error);
      }
      if (turn != _turn || _gone) return;
    }
    depth = now;
    final page = await _page();
    if (turn != _turn || _gone) return;
    final what = (_query, _order);
    final wasFar =
        keep &&
        _shown == what &&
        _end &&
        (_farSongs.isNotEmpty || _far != _start);
    _shown = what;
    _last = page.lastOrNull;
    _end = page.length < _size;
    loaded = true;
    if (wasFar && _end && isPart && (_hasWords || now?.from == before)) {
      _show([...page]);
      _add(_farSongs);
      return notifyListeners();
    }
    _show([...page]);
    _farSongs = [];
    problem = null;
    _far = _start = !_inOrder || !isPart
        ? null
        : _hasWords
        ? 0
        : _border(page);
    notifyListeners();
    if (goesFar && page.length < 40) unawaited(more());
  }

  bool get _hasWords => _query.trim().isNotEmpty;

  void _add(List<Song> more) {
    songs.addAll([
      for (final song in more)
        if (_had.add(song.key)) song,
    ]);
    // Not indexed yet, so there can be gaps.
    if (depth?.from == 0 && !_hasWords) {
      songs.sort((a, b) => b.messageId.compareTo(a.messageId));
    }
  }

  /// Telegram only knows the order by date.
  bool get _inOrder => _order == SongOrder.newest || _order == SongOrder.mine;

  /// Where the stored songs end. It can have moved since we looked.
  int _border(List<Song> page) =>
      depth!.from == 0 ? 0 : page.lastOrNull?.messageId ?? depth!.from!;

  /// Loads the next page. Calls during a load share it.
  Future<void> more() => _end && (_far == null || problem != null)
      ? Future.value()
      : _more ??= _end ? _fromFar() : _next();

  Future<void> retry() {
    if (problem == null) return Future.value();
    problem = null;
    return more();
  }

  Future<void> _fromFar() async {
    final turn = _turn, before = _had.length;
    asking = true;
    notifyListeners();
    await _loading;
    if (turn != _turn || _gone) return;
    if (_hasWords && _far == 0) {
      await Future<void>.delayed(pause);
      if (turn != _turn || _gone) return;
    }
    try {
      for (var i = 0; i < _empty && _far != null; i++) {
        final ask = this.ask?.call();
        if (ask == null) {
          throw const NoConnection('Older songs need a connection.');
        }
        final from = _far!;
        final page = await ask(from, _query.trim());
        if (turn != _turn || _gone) return;
        _farSongs.addAll(page.songs);
        _add(page.songs);
        _far = page.next == 0 || page.next == from ? null : page.next;
        if (_had.length > before) break;
      }
      _more = null;
    } catch (error) {
      if (turn != _turn || _gone) return;
      _more = null;
      problem = error;
    }
    asking = false;
    notifyListeners();
    if (_late) unawaited(catchUp());
  }

  Future<void> _next() async {
    final turn = _turn;
    await _loading;
    if (turn != _turn || _gone) return;
    if (_end) {
      _more = null;
      return;
    }
    final page = await _page(after: _last);
    if (turn != _turn || _gone) return;
    _more = null;
    _last = page.lastOrNull ?? _last;
    _add(page);
    _end = page.length < _size;
    if (page.isNotEmpty && _far != null && !_hasWords) {
      _far = _start = _border(page);
    }
    notifyListeners();
  }

  /// The songs to play when the one at [index] is tapped.
  (List<Song>, int) queueFrom(int index) {
    final from = max(0, index - _before);
    return (
      songs.sublist(from, min(songs.length, from + _queue)),
      index - from,
    );
  }

  /// Empty when the library was closed.
  Future<List<Song>> _page({Song? after, int limit = _size}) async {
    try {
      final page = await library.page(
        query: _query,
        within: within,
        order: _order,
        after: after,
        limit: limit,
        from: _inOrder && _query.trim().isEmpty ? depth?.from : null,
      );
      if (countChats) await _count(page);
      return page;
    } catch (error) {
      library.failed(error);
      return [];
    }
  }

  @override
  void dispose() {
    _gone = true;
    _soon?.cancel();
    unawaited(_counts?.cancel());
    unawaited(_changes.cancel());
    super.dispose();
  }
}
