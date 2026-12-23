import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/telegram/request.dart';

/// A list that songs are played from. It can be saved with the queue.
class SongList {
  const SongList(this.within, {this.query = '', this.order = SongOrder.newest})
    : channel = null,
      tag = null,
      profile = null;

  const SongList._far({this.channel, this.tag, this.profile})
    : within = const Within(),
      query = '',
      order = SongOrder.newest;

  /// A channel you are not in.
  const SongList.channel(int id) : this._far(channel: id);

  const SongList.tag(String emoji) : this._far(tag: emoji);

  const SongList.profile(int user) : this._far(profile: user);

  factory SongList.fromJson(Json j) => switch (j) {
    {'channel': final int id} => SongList.channel(id),
    {'tag': final String emoji} => SongList.tag(emoji),
    {'profile': final int user} => SongList.profile(user),
    _ => SongList(
      Within(
        chat: j['chat'] as int?,
        folder: j['folder'] as int?,
        playlist: j['playlist'] as int?,
        artist: j['artist'] as String?,
        liked: j['liked'] == true,
        saved: j['saved'] == true,
        atLeast: j['at least'] as int?,
        atMost: j['at most'] as int?,
        since: j['since'] as int?,
        smart: switch (j['smart']) {
          final String name => Smart.values.byName(name),
          _ => null,
        },
      ),
      query: j['query'] as String? ?? '',
      order: SongOrder.values.byName(j['order'] as String),
    ),
  };

  final int? channel, profile;
  final String? tag;

  /// The songs come straight from Telegram, not from the library.
  bool get far => channel != null || tag != null || profile != null;
  final Within within;
  final String query;
  final SongOrder order;

  Json toJson() => far
      ? {'channel': ?channel, 'tag': ?tag, 'profile': ?profile}
      : {
          'chat': ?within.chat,
          'folder': ?within.folder,
          'playlist': ?within.playlist,
          'artist': ?within.artist,
          if (within.liked) 'liked': true,
          if (within.saved) 'saved': true,
          'at least': ?within.atLeast,
          'at most': ?within.atMost,
          'since': ?within.since,
          'smart': ?within.smart?.name,
          if (query.isNotEmpty) 'query': query,
          'order': order.name,
        };
}
