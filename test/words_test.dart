import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/words.dart';

void main() {
  test('spellings of the same word become equal', () {
    for (final (a, b) in [
      ('كتاب', 'کتاب'),
      ('علي', 'علی'),
      ('موسى', 'موسی'),
      ('مِهر', 'مهر'),
      ('مهـــر', 'مهر'),
      ('می‌روم', 'میروم'),
      ('آهنگ', 'اهنگ'),
      ('۱۴۰۳', '1403'),
      ('٢٠٢٦', '2026'),
      ('Beyoncé', 'beyonce'),
      ('SURF', 'surf'),
      ('  two   words ', 'two words'),
    ]) {
      expect(words(a), words(b));
    }
    expect(words('AC/DC 100%'), 'ac/dc 100%');
  });

  test('fancy letters are found by plain ones', () {
    for (final fancy in [
      '𝐌𝐮𝐬𝐢𝐜',
      '𝑴𝒖𝒔𝒊𝒄',
      '𝓜𝓾𝓼𝓲𝓬',
      '𝔐𝔲𝔰𝔦𝔠',
      '𝕄𝕦𝕤𝕚𝕔',
      '𝗠𝘂𝘀𝗶𝗰',
      '𝙼𝚞𝚜𝚒𝚌', //
      'Ｍｕｓｉｃ', 'Ⓜⓤⓢⓘⓒ', '🅜🅤🅢🅘🅒', '🅼🆄🆂🅸🅲', 'ᴍᴜꜱɪᴄ',
      '\u{1CCE2}\u{1CCEA}\u{1CCE8}\u{1CCDE}\u{1CCD8}',
    ]) {
      expect(words(fancy), 'music', reason: fancy);
    }
    expect(words('ℍ𝕆𝕄𝔼 𝟚𝟘𝟚𝟞'), 'home 2026');
  });

  test('letters no phone can draw are shown as plain ones', () {
    expect(drawable('\u{1CCE2}\u{1CCEA} \u{1CCF2}'), 'MU 2');
    expect(drawable('𝓜usic آهنگ 🎧'), '𝓜usic آهنگ 🎧');
  });

  test('the phone tells which letters it can not draw', () {
    addTearDown(() => cantDraw(const []));
    cantDraw([0x1d400, 0x1d433, 0x1f5a6, 0x1f5a7]);
    expect(drawable('\u{1D400}\u{1D401}\u{1D41C} 2'), 'ABC 2');
    expect(drawable('\u{1F5A6} Radio \u{1F5A7}'), 'Radio');
    expect(drawable('\u{1F5A6}'), '');
    expect(drawable('  آهنگ 🎧 '), '  آهنگ 🎧 ');
    expect(drawable('\u{1CCE2}'), 'M');
  });

  test('signs piled up as decoration are left out', () {
    expect(
      drawable('\u2654\u20EE\uABED\u20DD\u20EE\u{1F340}\u{1D469} \u{1D46C}'),
      '\u2654\u{1F340}\u{1D469} \u{1D46C}',
    );
    expect(drawable('B\u20DD\u05B8\u07EC'), 'B');
    expect(drawable('\uABED Radio'), 'Radio');
    for (final name in [
      '\u31F7\u309A', // Ainu
      '\u1230\u135F', // Amharic
      '\uFB2A\u05B8', // Hebrew
      '\uAA61\u102D', // Khamti
      '\u8FBB\u{E0100}', // a Japanese name
    ]) {
      expect(drawable(name), name);
    }
    expect(drawable('\u{1D102}\u{1D166}\u{1D16F}'), '\u{1D102}');
  });

  test('signs that belong to their letter stay', () {
    for (final name in [
      'مُحَمَّد',
      'رحمٰن',
      'e\u0301te\u0323',
      'हिन्दी',
      'ไม่',
      'བོད',
      'שָׁלוֹם', //
      '\uABC0\uABED', '1\uFE0F\u20E3', '❤\uFE0F', '👨\u200D👩\u200D👧',
      'می\u200Cخواهم', 'が', 'か\u3099',
    ]) {
      expect(drawable(name), name);
    }
  });

  test('an artist has one key, also with an invisible letter in the name', () {
    expect(artistKey('علی\u200c@some_channel'), artistKey('علي'));
    expect(artistKey('EMINEM'), 'eminem');
  });

  test('signs and spaces make no other artist', () {
    for (final same in const [
      ['Hayedeh', '(Hayedeh)', 'hayedeh.', 'Hayedeh\u00ad', 'Hayedeh ⭐️'],
      ['Ali Sorena', 'AliSorena', 'Ali-sorena', '@ali_sorena', '[Ali Sorena]'],
      ['هایده', 'هایده.', 'هايده'],
      ['Mohsen Chavoshi', 'Mohsen Chavoshi @RozMusic.com'],
      [
        'Hadi Pakzad',
        'Hadi Pakzad  www.IRNM.org',
        'Hadi Pakzad | t.me/some',
        'Hadi Pakzad | WWW.MUSIC.COM',
      ],
      ['AC/DC', 'ACDC'],
      ['', '<unknown>', 'Unknown Artist', '\u200f'],
    ]) {
      for (final name in same) {
        expect(artistKey(name), artistKey(same.first), reason: name);
      }
    }
    final others = ['!!!', '???', 'Eminem', 'Eminem & Dido', 'राम', 'रम', '🥀'];
    expect({for (final name in others) artistKey(name)}, hasLength(7));
    expect(withoutChannel('navaar.ir'), 'navaar.ir');
    expect(withoutChannel('will.i.am'), 'will.i.am');
  });

  test('the channel in the name of an artist is left out', () {
    for (final (text, name) in const [
      ('Eminem', 'Eminem'),
      (' Eminem ', 'Eminem'),
      ('Eminem[@MILchnl]', 'Eminem'),
      ('Eminem | @AHANG_SiSTEM', 'Eminem'),
      ('Eminem |@musicstar2|', 'Eminem'),
      ('Eminem (@some_channel) @other_one', 'Eminem'),
      ('@some_channel - Eminem', 'Eminem'),
      ('Eminem & Rihanna [@MILchnl]', 'Eminem & Rihanna'),
      ('@some_channel', '@some_channel'),
      ('@some_channel | @other_one', '@some_channel | @other_one'),
      ('@artist_one & @artist_two', '@artist_one & @artist_two'),
      ('Eminem, @some_artist', 'Eminem, @some_artist'),
      ('Eminem ft. @some_artist', 'Eminem ft. @some_artist'),
      ('X @some_channel', 'X'),
      ('Lil Nas X [@some_channel]', 'Lil Nas X'),
      ('Lil Nas X | @some_channel', 'Lil Nas X'),
      ('Eminem x @some_artist', 'Eminem x @some_artist'),
      ('@some_artist & Eminem', '@some_artist & Eminem'),
      ('M@dness', 'M@dness'),
      ('Live @ Home', 'Live @ Home'),
      ('Eminem -', 'Eminem -'),
    ]) {
      expect(withoutChannel(text), name, reason: text);
      expect(artistKey(name), artistKey(text), reason: text);
    }
  });
}
