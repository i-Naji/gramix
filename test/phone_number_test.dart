import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/features/login/phone_number.dart';

void main() {
  test('numbers can be typed in persian and arabic digits', () {
    expect(phoneNumber('98', '۰۹۱۲ ۳۴۵ ۶۷۸۹'), '+989123456789');
    expect(phoneNumber('44', '٠٠١ ٢٠٢-٥٥٥-٠١٢٣'), '+12025550123');
    expect(phoneNumber('98', '+1 (202) 555-0123'), '+12025550123');
    expect(phoneNumber('98', '+98 0912 345 6789'), '+989123456789');
    expect(phoneNumber('44', '07700 900123'), '+447700900123');
    // Pasted with direction marks.
    expect(phoneNumber('98', '\u200e+98 912 345 6789\u202c'), '+989123456789');
    expect(phoneNumber('98', '\u061c+989123456789'), '+989123456789');
    expect(phoneNumber('1809', '809 234 5678'), '+18092345678');
    expect(phoneNumber('1809', '829 234 5678'), '+18292345678');
    expect(phoneNumber('1809', '234 5678'), '+18092345678');
    // Here the 0 is part of the number.
    expect(phoneNumber('39', '06 1234 5678'), '+390612345678');
    expect(phoneNumber('225', '07 00 00 00 00'), '+2250700000000');
    expect(() => phoneNumber('98', ''), throwsA(isA<Problem>()));
    expect(() => phoneNumber('', '9123456789'), throwsA(isA<Problem>()));
    expect(
      () => phoneNumber('98', '123456789123456789'),
      throwsA(isA<Problem>()),
    );
  });

  test('a number is shown in groups', () {
    expect(spaced('+989123456789'), '+98 912 345 6789');
    expect(spaced('+12025550123'), '+1 202 555 0123');
    expect(spaced('+18092345678'), '+1 809 234 5678');
    expect(spaced('+33612345678'), '+33 612 345 678');
    expect(spaced('+8613800138000'), '+86 138 0013 8000');
    expect(spaced('989123456789'), '+98 912 345 6789');
    expect(spaced(''), '');
  });

  test('a typed code finds its country', () {
    expect(countryOf('98')!.name, 'Iran');
    expect(countryOf('1')!.name, 'United States');
    expect(countryOf('44')!.name, 'United Kingdom');
    expect(countryOf('1', now: countryOf('CA'))!.name, 'Canada');
    expect(countryOf('CA')!.name, 'Canada');
    expect(countryOf('999'), isNull);
    expect(isWholeCode('98'), isTrue);
    expect(isWholeCode('1'), isFalse);
    expect(isWholeCode('9'), isFalse);
  });

  test('a whole number is split into its code and the rest', () {
    expect(split('+989123456789'), ('98', '9123456789'));
    expect(split('00447700900123'), ('44', '7700900123'));
    expect(split('+12025550123'), ('1', '2025550123'));
    expect(split('+18092345678'), ('1809', '2345678'));
    expect(split('09123456789'), isNull);
    expect(split('+98'), isNull);
  });

  group('spaces while typing', () {
    TextEditingValue type(TextEditingValue old, String text, [int? at]) =>
        NumberSpaces().formatEditUpdate(
          old,
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: at ?? text.length),
          ),
        );
    TextEditingValue at(String text, int place) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: place),
    );

    test('come by themselves', () {
      expect(type(.empty, '9123456789').text, '912 345 6789');
      expect(type(.empty, '09123456789').text, '0912 345 6789');
      expect(type(.empty, '۰۹۱۲۳۴۵۶۷۸۹').text, '۰۹۱۲ ۳۴۵ ۶۷۸۹');
      expect(type(.empty, '912-345 (67)').text, '912 345 67');
      expect(type(.empty, '+98912').text, '+98912');
      expect(type(.empty, '\u200e+98 912').text, '+98912');
    });

    test('keep the cursor at its digit', () {
      final now = type(at('912 345', 1), '9012 345', 2);
      expect(now.text, '901 234 5');
      expect(now.selection.baseOffset, 2);
    });

    test('do not stop you from deleting', () {
      final now = type(at('912 345', 4), '912345', 3);
      expect(now.text, '913 45');
      expect(now.selection.baseOffset, 2);
    });
  });
}
