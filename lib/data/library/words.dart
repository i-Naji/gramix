const _same = {
  'ي': 'ی', 'ى': 'ی', 'ئ': 'ی', 'ك': 'ک', 'ة': 'ه', 'ۀ': 'ه', //
  'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ؤ': 'و',
};

const _latin = {
  'a': 'àáâãäåā', 'c': 'çćč', 'e': 'èéêëēę', 'g': 'ğ', 'i': 'ìíîïīı', //
  'n': 'ñń', 'o': 'òóôõöøō', 's': 'śşš', 'u': 'ùúûüū', 'y': 'ýÿ', 'z': 'źżž',
};

final _swap = {
  ..._same,
  ..._smallCaps,
  for (final MapEntry(:key, :value) in _older.entries) ...{
    key: value,
    key.toLowerCase(): value,
  },
  for (final MapEntry(:key, :value) in _latin.entries)
    for (final letter in value.split('')) letter: key,
  for (var i = 0; i < 10; i++) ...{
    String.fromCharCode(0x6f0 + i): '$i',
    String.fromCharCode(0x660 + i): '$i',
  },
};

final _swapped = {
  for (final MapEntry(:key, :value) in _swap.entries)
    key.runes.single: value.runes.single,
};

/// Vowel signs, the stretching line and joiners.
bool _isMark(int rune) =>
    rune >= 0x300 && rune <= 0x36f ||
    rune >= 0x64b && rune <= 0x65f ||
    rune == 0x670 ||
    rune == 0x640 ||
    rune >= 0x200b && rune <= 0x200f;

bool _isSpace(int rune) =>
    rune == 0x20 ||
    rune >= 0x09 && rune <= 0x0d ||
    rune == 0xa0 ||
    rune == 0x1680 ||
    rune >= 0x2000 && rune <= 0x200a ||
    rune == 0x2028 ||
    rune == 0x2029 ||
    rune == 0x202f ||
    rune == 0x205f ||
    rune == 0x3000 ||
    rune == 0xfeff;

/// Folds [text] so that different spellings match in a search.
String words(String text) {
  final out = StringBuffer();
  var spaced = false;
  for (final rune in text.toLowerCase().runes) {
    if (rune >= 0x61 && rune <= 0x7a) {
      out.writeCharCode(rune);
    } else if (_isSpace(rune)) {
      if (!spaced) out.writeCharCode(0x20);
      spaced = true;
      continue;
    } else if (_isMark(rune)) {
      continue;
    } else if (rune < 0x80) {
      out.writeCharCode(rune);
    } else if (_swapped[rune] case final letter?) {
      out.writeCharCode(letter);
    } else if (_plain(rune) case final letter?) {
      out.write(letter);
    } else {
      out.writeCharCode(rune);
    }
    spaced = false;
  }
  return out.toString().trim();
}

/// The line break makes `Blue` sort before `Blue Moon`.
String foldedName(String title, String artist) =>
    '${words(title)}\n${words(artist)}';

/// The artist's name with only its letters. Empty for unknown artists.
String artistKey(String artist) {
  final name = words(withoutChannel(artist));
  final out = StringBuffer();
  for (final rune in name.runes) {
    if (rune < 0x80
        ? rune >= 0x61 && rune <= 0x7a || rune >= 0x30 && rune <= 0x39
        : _belongs[rune] ??= _inName.hasMatch(String.fromCharCode(rune))) {
      out.writeCharCode(rune);
    }
  }
  return switch (out.toString()) {
    '' => name,
    'unknown' || 'unknownartist' => '',
    final letters => letters,
  };
}

final _inName = RegExp(
  r'(?![\u{fe00}-\u{fe0f}\u{20d0}-\u{20ff}])[\p{L}\p{N}\p{M}]',
  unicode: true,
);

final _belongs = <int, bool>{};

const _ends = ['.com', '.ir', '.net', '.org', '.me'];

/// A quick check before the slow patterns.
bool _mayHaveChannel(String name) {
  if (name.contains('@')) return true;
  if (!name.contains('.')) return false;
  final small = name.toLowerCase();
  return _ends.any(small.contains);
}

const _site =
    r'(?:https?://)?(?:[A-Za-z0-9-]+\.)+(?:com|ir|net|org|me)(?:/[^\s\])}|]*)?';
const _handle =
    r'(?<![\p{L}\p{N}])(?:@[A-Za-z0-9_]{4,}(?:\.[A-Za-z]{2,3})?|(?<=[\s\[({<|])'
    '$_site)';
final _channelAtEnd = RegExp(
  r'[\s\[({<|~•·:/_–-]*'
  '$_handle'
  r'[\s\])}>|~•·–-]*$',
  unicode: true,
  caseSensitive: false,
);
final _channelAtStart = RegExp(
  r'^[\s\[({<|~•·]*'
  '$_handle'
  r'\s*[\])}>|~•·:–-][\s\])}>|~•·:–-]*',
  unicode: true,
  caseSensitive: false,
);

final _goesOn = RegExp(
  r'(?:[&+,،]|\s(?:x|ft|feat|and|with|vs|و)\.?)\s*$',
  caseSensitive: false,
  unicode: true,
);
final _apart = RegExp(r'[\[({<|~•·:/–-]');
final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Removes a channel name: `Eminem [@some_channel]` becomes `Eminem`.
String withoutChannel(String artist) {
  final whole = artist.trim();
  var name = whole;
  while (_mayHaveChannel(name)) {
    var less = name.replaceFirst(_channelAtEnd, '');
    if (less.length == name.length) {
      less = name.replaceFirst(_channelAtStart, '');
    }
    if (!less.contains(_letter)) return whole;
    if (less.length == name.length) break;
    // `Lil Nas X [@some_channel]`: the brackets have no part of the name.
    final apart = name.contains(_apart, less.length);
    if (!apart && name.startsWith(less) && _goesOn.hasMatch(less)) break;
    name = less;
  }
  return name;
}

const _smallCaps = {
  'ᴀ': 'a', 'ʙ': 'b', 'ᴄ': 'c', 'ᴅ': 'd', 'ᴇ': 'e', 'ꜰ': 'f', 'ɢ': 'g', //
  'ʜ': 'h', 'ɪ': 'i', 'ᴊ': 'j', 'ᴋ': 'k', 'ʟ': 'l', 'ᴍ': 'm', 'ɴ': 'n',
  'ᴏ': 'o', 'ᴘ': 'p', 'ʀ': 'r', 'ꜱ': 's', 'ᴛ': 't', 'ᴜ': 'u', 'ᴠ': 'v',
  'ᴡ': 'w', 'ʏ': 'y', 'ᴢ': 'z',
};

// Letters that Unicode had before the styled alphabets.
const _older = {
  'ℂ': 'c', 'ℭ': 'c', 'ℯ': 'e', 'ℰ': 'e', 'ℱ': 'f', 'ℊ': 'g', 'ℋ': 'h', //
  'ℌ': 'h', 'ℍ': 'h', 'ℎ': 'h', 'ℐ': 'i', 'ℑ': 'i', 'ℒ': 'l', 'ℳ': 'm',
  'ℕ': 'n', 'ℴ': 'o', 'ℙ': 'p', 'ℚ': 'q', 'ℛ': 'r', 'ℜ': 'r', 'ℝ': 'r',
  'ℤ': 'z', 'ℨ': 'z', 'ℬ': 'b',
};

/// The plain letter behind a bold, circled or other fancy one.
String? _plain(int rune) {
  String letter(int from) => String.fromCharCode(0x61 + (rune - from) % 26);
  String digit(int from) => '${(rune - from) % 10}';
  return switch (rune) {
    >= 0x1d400 && <= 0x1d6a3 => letter(0x1d400),
    >= 0x1d7ce && <= 0x1d7ff => digit(0x1d7ce),
    >= 0x1ccd6 && <= 0x1ccef => letter(0x1ccd6),
    >= 0x1ccf0 && <= 0x1ccf9 => digit(0x1ccf0),
    >= 0x24b6 && <= 0x24e9 => letter(0x24b6),
    >= 0x1f130 && <= 0x1f149 => letter(0x1f130),
    >= 0x1f150 && <= 0x1f169 => letter(0x1f150),
    >= 0x1f170 && <= 0x1f189 => letter(0x1f170),
    >= 0xff21 && <= 0xff3a => letter(0xff21),
    >= 0xff41 && <= 0xff5a => letter(0xff41),
    >= 0xff10 && <= 0xff19 => digit(0xff10),
    _ => null,
  };
}

const _outlined = [0x1ccd6, 0x1ccf9];
List<int> _missing = _outlined;

/// Sets the characters this phone has no font for, as sorted ranges.
void cantDraw(List<int> ranges) =>
    _missing = ranges.isEmpty ? _outlined : ranges;

bool _isMissing(int rune) {
  if (rune < 0x860) return false;
  if (rune >= _outlined.first && rune <= _outlined.last) return true;
  var low = 0, high = _missing.length ~/ 2;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (rune > _missing[middle * 2 + 1]) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low * 2 < _missing.length && rune >= _missing[low * 2];
}

final _mark = RegExp(r'\p{M}', unicode: true);

/// Whether a sign is piled up on a letter of another script.
bool _isPiled(int rune, int before) {
  // Accents and Persian signs are fine.
  if (rune < 0x590 || rune >= 0x610 && rune < 0x700) return false;
  // Circles and arrows, but not the key of an emoji like 1️⃣.
  if (rune >= 0x20d0 && rune < 0x2100) return rune != 0x20e3;
  // Variation selectors.
  if (rune >= 0xfe00 && rune < 0xfe10) return false;
  if (rune >= 0xe0100 && rune < 0xe01f0) return false;
  if (!_mark.hasMatch(String.fromCharCode(rune))) return false;
  // Parts of musical notes.
  if (rune >= 0x1d100 && rune < 0x1d200) return true;
  return _script(before) != _script(rune);
}

/// Letters of the same script have the same number.
int _script(int rune) => switch (rune) {
  >= 0x8a0 && < 0x900 => 0x06, // Arabic
  >= 0xfb1d && < 0xfb50 => 0x05, // Hebrew
  >= 0x1200 && < 0x13a0 || >= 0x2d80 && < 0x2de0 => 0x12, // Ethiopic
  >= 0xab00 && < 0xab30 => 0x12,
  >= 0xa9e0 && < 0xaa00 || >= 0xaa60 && < 0xaa80 => 0x10, // Burmese
  >= 0x31f0 && < 0x3200 => 0x30, // Japanese
  >= 0xa8e0 && < 0xa900 => 0x09, // Devanagari
  _ => rune >> 8,
};

/// [text] with plain letters for those that would be shown as boxes.
String drawable(String text) {
  if (!text.runes.any((r) => r >= 0x590 && (r < 0x610 || r >= 0x700))) {
    return text;
  }
  final out = StringBuffer();
  var before = 0, changed = false;
  for (final rune in text.runes) {
    if (_isPiled(rune, before)) {
      changed = true;
    } else if (!_isMissing(rune)) {
      out.writeCharCode(before = rune);
    } else {
      changed = true;
      if (_plain(rune) case final letter?) {
        out.write(letter.toUpperCase());
        before = letter.codeUnitAt(0);
      }
    }
  }
  return changed ? out.toString().trim() : text;
}
