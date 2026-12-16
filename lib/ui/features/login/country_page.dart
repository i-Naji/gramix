import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/top.dart';
import 'package:gramix/ui/features/login/phone_number.dart';

/// Without the second name some have in brackets.
String nameOf(Country country) =>
    country.name.replaceFirst(RegExp(r' \[.*'), '');

String _plain(String text) => text
    .toLowerCase()
    .replaceAll('å', 'a')
    .replaceAll('ã', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ô', 'o')
    .replaceAll('ç', 'c');

final _sorted = [...countries]
  ..sort((a, b) => _plain(nameOf(a)).compareTo(_plain(nameOf(b))));

/// Gives the [Country] that was picked.
class CountryPage extends StatefulWidget {
  const CountryPage({super.key, this.now});
  final Country? now;
  @override
  State<CountryPage> createState() => _CountryPageState();
}

class _CountryPageState extends State<CountryPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  static final _persian = CountryLocalizations(const Locale('fa'));
  late final _local = CountryLocalizations(
    WidgetsBinding.instance.platformDispatcher.locale,
  );

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _fits(Country country, String words) {
    final digits = latinDigits(words).replaceAll(RegExp(r'[+\s]'), '');
    if (int.tryParse(digits) != null) {
      return country.phoneCode.startsWith(digits);
    }
    final code = country.countryCode;
    if (code.toLowerCase() == words) return true;
    return [
      nameOf(country),
      ?_persian.countryName(countryCode: code),
      ?_local.countryName(countryCode: code),
    ].any((name) {
      final plain = _plain(name);
      return plain.startsWith(words) || plain.contains(' $words');
    });
  }

  @override
  Widget build(BuildContext context) {
    final words = _plain(_search.text.trim());
    final found = [
      for (final country in _sorted)
        if (words.isEmpty || _fits(country, words)) country,
    ];
    final large = MediaQuery.textScalerOf(context).scale(16) / 16;
    final rowHeight = 30 + 26 * large, headHeight = 20 + 20 * large;

    // Letters and countries in one list with fixed heights.
    final items = <Object>[];
    final places = <String, double>{};
    var height = 0.0;
    void add(Object item) {
      items.add(item);
      height += item is String ? headHeight : rowHeight;
    }

    if (words.isEmpty) {
      if (widget.now case final now?) {
        add('Selected');
        add(now);
      }
      for (final country in found) {
        final letter = _plain(nameOf(country))[0].toUpperCase();
        if (!places.containsKey(letter)) {
          places[letter] = height;
          add(letter);
        }
        add(country);
      }
    } else {
      found.forEach(add);
    }
    final search = SearchField(
      controller: _search,
      hint: 'Country or calling code',
      onChanged: (_) {
        setState(() {});
        if (_scroll.hasClients) _scroll.jumpTo(0);
      },
    );
    final flat = MediaQuery.sizeOf(context).height < 600;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: flat ? 32 + 24 * large : null,
        title: flat
            ? search
            : const Text(
                'Choose country',
                style: TextStyle(
                  fontSize: 20,
                  letterSpacing: -.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (!flat)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: search,
              ),
            Expanded(
              child: found.isEmpty
                  ? const Center(child: Hint('No country found'))
                  : Stack(
                      children: [
                        ListView.builder(
                          controller: _scroll,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsetsDirectional.only(
                            end: places.isEmpty ? 0 : 26,
                            bottom:
                                16 + MediaQuery.viewPaddingOf(context).bottom,
                          ),
                          itemCount: items.length,
                          itemExtentBuilder: (i, _) => i >= items.length
                              ? null
                              : items[i] is String
                              ? headHeight
                              : rowHeight,
                          itemBuilder: (_, i) => switch (items[i]) {
                            final Country country => _Row(
                              country,
                              selected:
                                  country.countryCode ==
                                  widget.now?.countryCode,
                            ),
                            final heading => _Heading('$heading'),
                          },
                        ),
                        if (places.isNotEmpty)
                          PositionedDirectional(
                            end: 0,
                            top: 8,
                            bottom:
                                8 + MediaQuery.viewPaddingOf(context).bottom,
                            child: _Letters(
                              places.keys.toList(),
                              onLetter: (letter) => _scroll.jumpTo(
                                places[letter]!.clamp(
                                  0,
                                  _scroll.position.maxScrollExtent,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      alignment: AlignmentDirectional.bottomStart,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: text.length == 1 ? context.look.accent : context.look.muted,
        ),
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.country, {required this.selected});
  final Country country;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: () => Navigator.pop(context, country),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: selected
              ? BoxDecoration(
                  color: look.fill.withValues(alpha: .28),
                  borderRadius: BorderRadius.circular(14),
                )
              : BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: look.line.withValues(alpha: .6)),
                  ),
                ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Text(
                  country.flagEmoji,
                  style: const TextStyle(fontSize: 24),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: Line.title(nameOf(country), size: 17)),
              if (selected) ...[
                Icon(Icons.check_rounded, size: 20, color: look.accent),
                const SizedBox(width: 10),
              ],
              Text(
                '+${country.phoneCode}',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 17,
                  color: selected ? look.accent : look.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The letters at the side, to scroll quickly.
class _Letters extends StatefulWidget {
  const _Letters(this.letters, {required this.onLetter});
  final List<String> letters;
  final ValueChanged<String> onLetter;
  @override
  State<_Letters> createState() => _LettersState();
}

class _LettersState extends State<_Letters> {
  String? _last;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, size) {
        void at(Offset place) {
          final row = place.dy / size.maxHeight * widget.letters.length;
          final letter =
              widget.letters[row.floor().clamp(0, widget.letters.length - 1)];
          if (letter == _last) return;
          _last = letter;
          widget.onLetter(letter);
        }

        return GestureDetector(
          key: const Key('letters'),
          behavior: HitTestBehavior.opaque,
          onVerticalDragDown: (drag) {
            _last = null;
            at(drag.localPosition);
          },
          onVerticalDragUpdate: (drag) => at(drag.localPosition),
          child: SizedBox(
            width: 30,
            child: Column(
              children: [
                for (final letter in widget.letters)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        letter,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.look.accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
