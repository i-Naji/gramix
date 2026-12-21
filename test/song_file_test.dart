import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/song_file.dart';

import 'songs.dart';

void main() {
  String name(String title, {String artist = ''}) =>
      songFile(song(1, title: title, artist: artist), '.mp3');

  test('has the artist and the title', () {
    expect(name('Afterglow', artist: 'Raha'), 'Raha - Afterglow.mp3');
    expect(name('Afterglow'), 'Afterglow.mp3');
    expect(name('track 01.MP3'), 'track 01.mp3');
  });

  test('keeps other alphabets, with the joiner of Persian', () {
    expect(name('می‌خواهم', artist: 'آوا'), 'آوا - می‌خواهم.mp3');
  });

  test('leaves out what a phone can\'t store', () {
    expect(name('../../a\\b:c*?"<>|\n\u202ed'), 'a b c d.mp3');
    expect(name('...'), 'Song.mp3');
    expect(name(' . '), 'Song.mp3');
  });

  test('is never too long, and never cut through a letter', () {
    final long = name('آ' * 400);
    expect(utf8.encode(long).length, lessThanOrEqualTo(200));
    expect(long, endsWith('آ.mp3'));
    final emoji = name('😀' * 400);
    expect(utf8.encode(emoji).length, lessThanOrEqualTo(200));
    expect(emoji, endsWith('😀.mp3'));
  });

  test('the ending says what the file is', () {
    expect(songEnding('/x/a.FLAC', 'audio/mpeg'), '.flac');
    expect(songEnding('/x/a', 'audio/mpeg'), '.mp3');
    expect(songEnding('/x/a.tmp', 'audio/x-m4a'), '.m4a');
    expect(songEnding('/x/a.exe', 'application/octet-stream'), isNull);
  });
}
