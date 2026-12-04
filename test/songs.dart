import 'package:gramix/data/telegram/song.dart';

Song song(
  int message, {
  int chat = 1,
  int? date,
  String? unique,
  String? title,
  String artist = '',
  int duration = 1,
  Fame fame = noFame,
}) => Song(
  chatId: chat,
  messageId: message,
  date: date ?? message,
  size: 1,
  duration: duration,
  title: title ?? 'Song $message',
  artist: artist,
  mime: 'audio/mpeg',
  uniqueId: unique ?? 'u$chat-$message',
  fame: fame,
);
