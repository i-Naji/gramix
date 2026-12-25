import 'package:gramix/data/telegram/request.dart';
import 'package:gramix/data/telegram/song.dart';

/// A [plain] one is an emoji that everybody can add.
typedef Reaction = ({String emoji, int count, bool mine, bool plain});

/// A piece of a caption. It opens [link], or goes to [at] in the song.
typedef PostPart = ({String text, Uri? link, Duration? at});

/// The post of a song.
typedef Post = ({
  List<PostPart> parts,
  int views,
  int comments,
  bool open,
  List<Reaction> reactions,
});

extension PostText on Post {
  String get text => [for (final part in parts) part.text].join();
}

/// [emoji] has the plain emoji of custom ones, by their id.
Post postFrom(Json message, {Map<String, String> emoji = const {}}) {
  final info = message['interaction_info'];
  final caption = message['content']?['caption'];
  final reactions = info?['reactions']?['reactions'] as List? ?? const [];
  return (
    parts: _parts(
      caption?['text'] as String? ?? '',
      caption?['entities'] as List? ?? const [],
    ),
    views: info?['view_count'] as int? ?? 0,
    comments: info?['reply_info']?['reply_count'] as int? ?? 0,
    open: info?['reply_info'] != null,
    reactions: [
      for (final reaction in reactions)
        if ((_emoji(reaction['type'], emoji), reaction['total_count']) case (
          final String emoji,
          final int count,
        ))
          (
            emoji: emoji,
            count: count,
            mine: reaction['is_chosen'] == true,
            plain: reaction['type']['@type'] == 'reactionTypeEmoji',
          ),
    ],
  );
}

String? _emoji(Object? type, Map<String, String> custom) => switch (type) {
  {'custom_emoji_id': final id} => custom['$id'],
  _ => plainReaction(type),
};

/// The ids of custom emoji reactions.
List<String> customEmoji(Json message) => [
  for (final reaction
      in message['interaction_info']?['reactions']?['reactions'] as List? ??
          const [])
    if (reaction['type']?['custom_emoji_id'] case final id?) '$id',
];

List<PostPart> _parts(String text, List<Object?> marks) {
  final end = text.trimRight().length;
  var at = text.length - text.trimLeft().length;
  final parts = <PostPart>[];
  void plain(int to) {
    if (to > at) {
      parts.add((text: text.substring(at, to), link: null, at: null));
    }
  }

  final sorted = [...marks.cast<Json>()]
    ..sort((a, b) => (a['offset'] as int).compareTo(b['offset'] as int));
  for (final mark in sorted) {
    final from = mark['offset'] as int;
    final to = from + (mark['length'] as int);
    // Skips entities inside another one.
    if (from < at || to > end) continue;
    final words = text.substring(from, to);
    final (link, time) = _target(mark['type'] as Json, words);
    if (link == null && time == null) continue;
    plain(from);
    parts.add((text: words, link: link, at: time));
    at = to;
  }
  plain(end);
  return parts;
}

(Uri?, Duration?) _target(Json type, String words) => switch (type) {
  {'@type': 'textEntityTypeMediaTimestamp', 'media_timestamp': final int s} => (
    null,
    Duration(seconds: s),
  ),
  {'@type': 'textEntityTypeUrl'} => (_link(words), null),
  {'@type': 'textEntityTypeTextUrl', 'url': final String url} => (
    _link(url),
    null,
  ),
  {'@type': 'textEntityTypeMention'} => (
    Uri.https('t.me', words.substring(1)),
    null,
  ),
  _ => (null, null),
};

/// Whether the text of a link names another address than it opens.
bool hides(PostPart part) {
  final link = part.link;
  if (link == null || link == _link(part.text)) return false;
  return !part.text.startsWith('@') ||
      link != Uri.https('t.me', part.text.substring(1));
}

/// Only web links, since others could start things in other apps.
Uri? _link(String text) {
  final link = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  return link != null && const {'http', 'https', 'tg'}.contains(link.scheme)
      ? link
      : null;
}
