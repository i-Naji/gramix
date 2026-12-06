import 'package:country_picker/country_picker.dart';
import 'package:flutter/services.dart';
import 'package:gramix/data/telegram/request.dart';

final List<Country> countries = CountryService().getAll();

String latinDigits(String text) => String.fromCharCodes(
  text.runes.map((n) {
    if (n >= 0x6f0 && n <= 0x6f9) return n - 0x6f0 + 48;
    if (n >= 0x660 && n <= 0x669) return n - 0x660 + 48;
    return n;
  }),
);

/// Without spaces, brackets and direction marks.
String _bare(String number) => latinDigits(number).replaceAll(
  RegExp(r'[\s().\-\u061c\u200c-\u200f\u202a-\u202e\u2066-\u2069]'),
  '',
);

/// Codes of countries where a 0 at the start belongs to the number.
const _keepsZero = {'39', '378', '225', '229', '242'};

/// [input] as Telegram wants it. A code typed in it wins over [prefix].
String phoneNumber(String prefix, String input) {
  var value = _bare(input);
  if (value.startsWith('00')) value = '+${value.substring(2)}';
  if (prefix.isNotEmpty && value.startsWith('+$prefix')) {
    value = value.substring(prefix.length + 1);
  }
  if (!value.startsWith('+')) {
    if (!_keepsZero.contains(prefix)) {
      value = value.replaceFirst(RegExp('^0+'), '');
    }
    // Some islands have their area code in the country code, like +1809.
    final whole = prefix.length == 4 && prefix[0] == '1' && value.length == 10;
    value = prefix.isEmpty ? '' : '+${whole ? '1' : prefix}$value';
  }
  if (!RegExp(r'^\+[1-9]\d{6,14}$').hasMatch(value)) {
    throw const Problem('Enter a valid phone number with country code.');
  }
  return value;
}

/// The country with this calling code, or with these two letters.
Country? countryOf(String code, {Country? now}) {
  if (now?.phoneCode == code) return now;
  Country? found;
  for (final c in countries) {
    if (c.countryCode == code) return c;
    if (c.phoneCode == code && c.level < (found?.level ?? 9)) found = c;
  }
  return found;
}

/// No other code starts like this one.
bool isWholeCode(String code) =>
    countryOf(code) != null &&
    !countries.any((c) => c.phoneCode != code && c.phoneCode.startsWith(code));

/// The country code and the rest of a [number] that starts with + or 00.
(String, String)? split(String number, {Country? now}) {
  var value = _bare(number);
  if (value.startsWith('00')) value = '+${value.substring(2)}';
  if (!value.startsWith('+') || value.length < 8) return null;
  value = value.substring(1);
  final code = _codeOf(value, now);
  return code == null ? null : (code, value.substring(code.length));
}

String? _codeOf(String digits, Country? now) {
  if (now != null && digits.startsWith(now.phoneCode)) return now.phoneCode;
  String? code;
  for (final c in countries) {
    if (digits.startsWith(c.phoneCode) &&
        c.phoneCode.length > (code?.length ?? 0)) {
      code = c.phoneCode;
    }
  }
  return code;
}

/// "+98 912 345 6789", for a number as Telegram has it.
String spaced(String number) {
  final digits = number.replaceAll('+', '');
  if (digits.isEmpty) return '';
  final code = digits[0] == '1' ? '1' : _codeOf(digits, null) ?? '';
  final rest = digits.substring(code.length);
  final sizes = switch (rest.length) {
    7 => const [3, 4],
    8 => const [4, 4],
    11 => const [3, 4, 4],
    _ => const [3, 3, 4],
  };
  return ['+$code', ..._groups(rest, sizes)].join(' ');
}

Iterable<String> _groups(String digits, List<int> sizes) sync* {
  var at = 0;
  for (final size in sizes) {
    if (at + size >= digits.length) break;
    yield digits.substring(at, at + size);
    at += size;
  }
  if (at < digits.length) yield digits.substring(at);
}

/// Puts spaces into a number while you type it.
class NumberSpaces extends TextInputFormatter {
  static final _other = RegExp(r'[^\d\u06f0-\u06f9\u0660-\u0669]');
  static String _digits(String text) => text.replaceAll(_other, '');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue old,
    TextEditingValue now,
  ) {
    var text = now.text;
    var at = now.selection.isValid ? now.selection.end : text.length;
    if (old.text.length == text.length + 1 &&
        at > 0 &&
        _digits(old.text) == _digits(text)) {
      // Only a space was deleted, so delete the digit before it.
      text = text.replaceRange(at - 1, at, '');
      at--;
    }
    final before = _digits(text.substring(0, at)).length;
    final digits = _digits(text);
    final latin = latinDigits(digits);
    final plus = _bare(text).startsWith('+');
    if (plus || latin.startsWith('00')) {
      return TextEditingValue(
        text: '${plus ? '+' : ''}$digits',
        selection: TextSelection.collapsed(offset: before + (plus ? 1 : 0)),
      );
    }
    final result = _groups(
      digits,
      latin.startsWith('0') ? const [4, 3, 4] : const [3, 3, 4],
    ).join(' ');
    var place = 0;
    for (var seen = 0; seen < before; place++) {
      if (result[place] != ' ') seen++;
    }
    return TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: place),
    );
  }
}
