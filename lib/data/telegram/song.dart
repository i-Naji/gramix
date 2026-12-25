import 'dart:convert';
import 'dart:typed_data';

import 'package:gramix/data/telegram/request.dart';

/// Saved by its index, so only add at the end.
enum ChatKind { unknown, saved, channel, group, person }

class Chat {
  const Chat(this.id, this.title, {this.kind = ChatKind.unknown, this.photo});
  final int id;
  final String title;
  final ChatKind kind;

  /// A tiny blurry JPEG.
  final Uint8List? photo;
}

/// Only posts in channels and supergroups have links.
bool canLink(int chatId) => chatId < -1000000000000;

/// Songs without a post have an id of 0 or below.
bool hasLink(Song song) => song.messageId > 0 && canLink(song.chatId);

/// Null for a secret chat. [me] is our own id, for Saved Messages.
Chat? chatFrom(Json chat, {required int me}) {
  final id = chat['id'] as int;
  final kind = switch (chat['type']) {
    {'@type': 'chatTypeSecret'} => null,
    {'@type': 'chatTypeSupergroup', 'is_channel': true} => ChatKind.channel,
    {'@type': 'chatTypeSupergroup' || 'chatTypeBasicGroup'} => ChatKind.group,
    _ => id == me ? ChatKind.saved : ChatKind.person,
  };
  if (kind == null) return null;
  return Chat(
    id,
    kind == ChatKind.saved ? 'Saved Messages' : chat['title'] as String,
    kind: kind,
    photo: _picture(chat['photo']?['minithumbnail']?['data']),
  );
}

Chat personFrom(Json user) => Chat(
  user['id'] as int,
  '${user['first_name'] ?? ''} ${user['last_name'] ?? ''}'.trim(),
  kind: ChatKind.person,
  photo: _picture(user['profile_photo']?['minithumbnail']?['data']),
);

class Song {
  const Song({
    this.chatId = 0,
    required this.messageId,
    this.fileId = 0,
    required this.size,
    required this.duration,
    this.date = 0,
    required this.title,
    this.artist = '',
    required this.mime,
    this.uniqueId = '',
    this.remoteId = '',
    this.tinyCover,
    this.coverFileId,
    this.coverFrom,
    this.canSave,
    this.fame = noFame,
  });

  factory Song.fromJson(Json j) => Song(
    chatId: j['chat'] as int,
    messageId: j['message'] as int,
    size: j['size'] as int,
    duration: j['duration'] as int,
    date: j['date'] as int? ?? 0,
    title: j['title'] as String,
    artist: j['artist'] as String,
    mime: j['mime'] as String,
    uniqueId: j['unique'] as String,
    remoteId: j['remote'] as String,
    tinyCover: _picture(j['cover']),
  );

  final int chatId, messageId;
  final int size, duration;

  /// In Unix seconds.
  final int date;
  final String title, artist, mime;

  /// The same for every copy of a file, on every device.
  final String uniqueId;

  /// Finds the file again after a restart.
  final String remoteId;

  /// TDLib's file ids. They change every session, so never save them.
  final int fileId;
  final int? coverFileId;

  /// The client of [coverFileId], for a song without a post.
  final Invoke? coverFrom;

  /// A tiny blurry JPEG that comes with the message.
  final Uint8List? tinyCover;

  final Fame fame;

  /// Whether the chat allows saving. Null when it isn't known.
  final bool? canSave;

  /// An id below zero is ours, and another song can get it later.
  String get key => messageId > 0 || uniqueId.isEmpty
      ? '$chatId:$messageId'
      : '$chatId:$uniqueId';

  bool sameFile(Song other) => uniqueId.isEmpty || other.uniqueId.isEmpty
      ? size == other.size && duration == other.duration
      : uniqueId == other.uniqueId;

  Json toJson() => {
    'chat': chatId,
    'message': messageId,
    'size': size,
    'duration': duration,
    'date': date,
    'title': title,
    'artist': artist,
    'mime': mime,
    'unique': uniqueId,
    'remote': remoteId,
    'cover': tinyCover == null ? null : base64Encode(tinyCover!),
  };

  Song withFile(int fileId, {bool? canSave}) => Song(
    chatId: chatId,
    messageId: messageId,
    fileId: fileId,
    coverFileId: coverFrom == null ? null : coverFileId,
    coverFrom: coverFrom,
    size: size,
    duration: duration,
    date: date,
    title: title,
    artist: artist,
    mime: mime,
    uniqueId: uniqueId,
    remoteId: remoteId,
    tinyCover: tinyCover,
    fame: fame,
    canSave: canSave ?? this.canSave,
  );
}

/// Views and reactions of a post, with the most used emoji.
typedef Fame = ({int views, int reactions, String emoji});

const Fame noFame = (views: 0, reactions: 0, emoji: '');

Fame fameFrom(Object? info) {
  if (info is! Json) return noFame;
  var all = 0, most = 0;
  var emoji = '';
  for (final reaction in info['reactions']?['reactions'] as List? ?? const []) {
    final count = reaction['total_count'] as int? ?? 0;
    all += count;
    // Custom emoji can't be shown.
    final plain = plainReaction(reaction['type']);
    if (plain == null || count <= most) continue;
    most = count;
    emoji = plain;
  }
  return (
    views: info['view_count'] as int? ?? 0,
    reactions: all,
    emoji: all > 0 && emoji.isEmpty ? '❤' : emoji,
  );
}

/// Null for a custom emoji.
String? plainReaction(Object? type) => switch (type) {
  {'emoji': final String emoji} => emoji,
  {'@type': 'reactionTypePaid'} => '⭐',
  _ => null,
};

/// The song's own cover, or one that Telegram found.
int? _cover(Json audio) {
  final others = audio['external_album_covers'] as List? ?? const [];
  final best = audio['album_cover_thumbnail'] ?? others.lastOrNull;
  return best?['file']?['id'] as int?;
}

Uint8List? _picture(Object? text) {
  if (text is! String || text.isEmpty) return null;
  try {
    return base64Decode(text);
  } on FormatException {
    return null;
  }
}

/// The songs in [messages], each file once unless [copies] is set.
List<Song> songsFrom(List<Json> messages, {bool copies = false}) {
  final seen = <String>{};
  final results = <Song>[];
  for (final m in messages) {
    final content = m['content'];
    if (content?['@type'] != 'messageAudio') continue;
    final song = songOf(content['audio'] as Json, post: m);
    if (song == null) continue;
    final unique = song.uniqueId;
    if (!copies && unique.isNotEmpty && !seen.add(unique)) continue;
    results.add(song);
  }
  return results;
}

/// [next] is where the next page starts, or 0 at the end.
typedef ChatAudioPage = ({List<Song> songs, int next, int? total});

/// The songs of a search page. With [newerThan] the nearest comes first.
ChatAudioPage songPage(Json page, {int? newerThan}) {
  final messages = (page['messages'] as List).cast<Json>();
  final songs = songsFrom(messages, copies: true);
  final total = switch (page['total_count']) {
    final int n when n >= 0 => n,
    _ => null,
  };
  if (newerThan == null) {
    return (
      songs: songs,
      next: page['next_from_message_id'] as int? ?? 0,
      total: total,
    );
  }
  final newest = messages.firstOrNull?['id'] as int? ?? 0;
  return (
    songs: [
      for (final song in songs.reversed)
        if (song.messageId > newerThan) song,
    ],
    next: newest > newerThan ? newest : 0,
    total: total,
  );
}

/// Null when the file is empty. Without a [post] it belongs to [chatId].
Song? songOf(Json audio, {Json post = const {}, int chatId = 0, Invoke? from}) {
  final file = audio['audio'];
  final size = file['size'] as int? ?? 0;
  if (size <= 0) return null;
  final title = (audio['title'] as String? ?? '').trim();
  final filename = (audio['file_name'] as String? ?? '').trim();
  final mime = switch (filename.split('.').last.toLowerCase()) {
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    _ => audio['mime_type'] as String? ?? '',
  };
  return Song(
    chatId: post['chat_id'] as int? ?? chatId,
    messageId: post['id'] as int? ?? 0,
    date: post['date'] as int? ?? 0,
    fileId: file['id'] as int,
    size: size,
    duration: audio['duration'] as int? ?? 0,
    title: title.isNotEmpty
        ? title
        : filename.isNotEmpty
        ? filename
        : 'Audio',
    artist: audio['performer'] as String? ?? '',
    mime: RegExp(r'^audio/[a-zA-Z0-9.+-]+$').hasMatch(mime)
        ? mime
        : 'application/octet-stream',
    uniqueId: file['remote']?['unique_id'] as String? ?? '',
    remoteId: file['remote']?['id'] as String? ?? '',
    tinyCover: _picture(audio['album_cover_minithumbnail']?['data']),
    coverFileId: _cover(audio),
    coverFrom: from,
    canSave: post['can_be_saved'] as bool?,
    fame: fameFrom(post['interaction_info']),
  );
}
