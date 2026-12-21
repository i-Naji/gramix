import 'dart:convert';

import 'package:gramix/data/telegram/song.dart';

const _endings = {
  '.mp3', '.m4a', '.m4b', '.aac', '.flac', '.ogg', '.oga', //
  '.opus', '.wav', '.amr', '.wma', '.mka',
};

/// The file extension of a song, or null if it isn't known as music.
String? songEnding(String path, String mime) {
  final own = RegExp(r'\.[A-Za-z0-9]{1,5}$').stringMatch(path)?.toLowerCase();
  if (_endings.contains(own)) return own;
  return switch (mime.toLowerCase()) {
    'audio/mpeg' || 'audio/mp3' => '.mp3',
    'audio/mp4' || 'audio/x-m4a' || 'audio/m4a' => '.m4a',
    'audio/aac' => '.aac',
    'audio/flac' || 'audio/x-flac' => '.flac',
    'audio/ogg' => '.ogg',
    'audio/opus' => '.opus',
    'audio/wav' || 'audio/x-wav' => '.wav',
    _ => null,
  };
}

/// Characters that some phones can't store, and text direction marks.
final _bad = RegExp(
  r'[\x00-\x1f\x7f/\\:*?"<>|\u200e\u200f\u202a-\u202e\u2066-\u2069]+',
);

/// A file name for a song, short enough for every phone.
String songFile(Song song, String ending) {
  var title = song.title;
  if (title.toLowerCase().endsWith(ending)) {
    title = title.substring(0, title.length - ending.length);
  }
  final whole = song.artist.trim().isEmpty ? title : '${song.artist} - $title';
  final clean = whole
      .replaceAll(_bad, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final short = StringBuffer();
  var room = 200 - ending.length;
  for (final letter in clean.runes.map(String.fromCharCode)) {
    room -= utf8.encode(letter).length;
    if (room < 0) break;
    short.write(letter);
  }
  final name = short.toString().trimRight();
  return '${name.isEmpty ? 'Song' : name}$ending';
}
