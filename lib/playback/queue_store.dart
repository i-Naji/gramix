import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/song_list.dart';
import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/playback/play_queue.dart';
import 'package:gramix/playback/playback.dart';

typedef SavedQueue = ({
  List<Song> songs,
  int index,
  Duration position,
  Repeat repeat,
  Uri? cover,

  /// The places of songs that wait.
  Set<int> added,

  /// Null when the queue has no list we can find again.
  Origin? from,

  /// The places of all songs that were added by hand.
  Set<int> byHand,

  /// The order before a shuffle.
  List<int>? order,

  /// What a shuffled list has given us already.
  Set<String> heard,
  double speed,
});

/// Keeps the queue in one small file.
class QueueStore {
  QueueStore(this.file);
  final File file;

  // Most saves only change the position, so the songs are encoded once.
  List<QueueEntry<Playable>> _entries = const [];
  String _songs = '"songs":[]';

  Future<void> save(
    PlayQueue<Playable> queue,
    Duration position, {
    Uri? cover,
    Origin? from,
    Set<String> heard = const {},
    double speed = 1,
  }) async {
    if (!listEquals(queue.entries, _entries)) {
      _entries = queue.entries;
      final songs = jsonEncode([
        for (final e in _entries) e.item.song.toJson(),
      ]);
      final added = [
        for (final (i, e) in _entries.indexed)
          if (e.added) i,
      ];
      final byHand = [
        for (final (i, e) in _entries.indexed)
          if (e.byHand) i,
      ];
      _songs =
          '"added":${jsonEncode(added)},"byHand":${jsonEncode(byHand)},'
          '"heard":${jsonEncode([...heard])},'
          '"songs":$songs';
    }
    final head = jsonEncode({
      'version': 1,
      'index': queue.index,
      'position': position.inMilliseconds,
      'repeat': queue.repeat.name,
      'cover': cover?.toString(),
      'speed': speed,
      'order': ?queue.order,
      if (from != null) ...{
        'list': from.list.toJson(),
        'end': ?_placed(from.end),
        'here': ?_placed(from.here),
        'backwards': from.backwards,
      },
    });
    // Written aside first, so a crash leaves the old file whole.
    final next = File('${file.path}.new');
    await next.parent.create(recursive: true);
    await next.writeAsString(
      '${head.substring(0, head.length - 1)},$_songs}',
      flush: true,
    );
    await next.rename(file.path);
  }

  /// Null when there is nothing usable.
  Future<SavedQueue?> load() async {
    try {
      final data = jsonDecode(await file.readAsString()) as Map;
      if (data['version'] != 1) return null;
      final songs = [
        for (final song in data['songs'] as List)
          Song.fromJson(song as Map<String, dynamic>),
      ];
      final index = data['index'] as int;
      if (index < 0 || index >= songs.length) return null;
      return (
        songs: songs,
        index: index,
        position: Duration(milliseconds: data['position'] as int),
        repeat: Repeat.values.byName(data['repeat'] as String),
        cover: _onPhone(data['cover']),
        added: {...(data['added'] as List).cast<int>()},
        from: _origin(data),
        byHand: {...(data['byHand'] as List).cast<int>()},
        order: (data['order'] as List?)?.cast<int>().toList(),
        heard: {...(data['heard'] as List).cast<String>()},
        speed: (data['speed'] as num).toDouble(),
      );
    } catch (_) {
      return null;
    }
  }

  Json? _placed(Song? song) =>
      song == null ? null : {...song.toJson(), 'place': ?Library.placeOf(song)};

  Song _putBack(Json saved) {
    final song = Song.fromJson(saved);
    Library.putBack(song, saved['place']);
    return song;
  }

  Origin? _origin(Map<Object?, Object?> data) {
    Song? song(String name) => switch (data[name]) {
      final Json saved => _putBack(saved),
      _ => null,
    };
    try {
      return switch (data['list']) {
        final Json list => (
          list: SongList.fromJson(list),
          end: song('end'),
          here: song('here'),
          backwards: data['backwards'] == true,
        ),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  Uri? _onPhone(Object? text) {
    final uri = text is String ? Uri.tryParse(text) : null;
    if (uri == null || !uri.isScheme('file')) return null;
    return File.fromUri(uri).existsSync() ? uri : null;
  }

  Future<void> clear() async {
    for (final old in [file, File('${file.path}.new')]) {
      if (old.existsSync()) old.deleteSync();
    }
  }
}
