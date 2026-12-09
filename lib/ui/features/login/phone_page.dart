import 'dart:math';

import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/login/country_page.dart';
import 'package:gramix/ui/features/login/login_parts.dart';
import 'package:gramix/ui/features/login/phone_number.dart';

/// What is typed on the phone page. It outlives the page.
class PhoneEntry {
  PhoneEntry(this.country) {
    code.text = country?.phoneCode ?? '';
  }

  /// Null while the code belongs to no country.
  Country? country;
  final code = TextEditingController(), number = TextEditingController();

  /// Splits a whole number that starts with + or 00.
  bool take(String whole) {
    final parts = split(whole, now: country);
    if (parts == null) return false;
    country = countryOf(parts.$1, now: country);
    code.text = parts.$1;
    number.value = NumberSpaces().formatEditUpdate(
      TextEditingValue.empty,
      TextEditingValue(
        text: parts.$2,
        selection: TextSelection.collapsed(offset: parts.$2.length),
      ),
    );
    return true;
  }

  String get whole => phoneNumber(code.text, number.text);

  void dispose() {
    code.dispose();
    number.dispose();
  }
}

class PhonePage extends StatefulWidget {
  const PhonePage({
    super.key,
    required this.entry,
    required this.busy,
    required this.trouble,
    this.blocked = false,
    required this.onSend,
    required this.onEdit,
    required this.onCancel,
  });
  final PhoneEntry entry;
  final bool busy;

  final VoidCallback onCancel;
  final Widget trouble;

  /// The [trouble] takes the place of the line above the button.
  final bool blocked;
  final ValueChanged<String> onSend;

  final VoidCallback onEdit;
  @override
  State<PhonePage> createState() => _PhonePageState();
}

class _PhonePageState extends State<PhonePage> {
  final _number = FocusNode();
  String? _wrong;
  PhoneEntry get _entry => widget.entry;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await Navigator.push<Country>(
      context,
      MaterialPageRoute(
        // The login is always dark.
        builder: (_) => InheritedTheme.captureAll(
          context,
          CountryPage(now: _entry.country),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _entry.country = picked;
      _entry.code.text = picked.phoneCode;
      _wrong = null;
    });
    widget.onEdit();
    _number.requestFocus();
  }

  void _codeTyped(String text) {
    setState(() {
      _entry.country = countryOf(text, now: _entry.country);
      _wrong = null;
    });
    widget.onEdit();
    if (isWholeCode(text)) _number.requestFocus();
  }

  void _numberTyped(String text) {
    setState(() {
      _entry.take(text);
      _wrong = null;
    });
    widget.onEdit();
  }

  void _send() {
    if (widget.busy) return;
    try {
      final whole = _entry.whole;
      FocusScope.of(context).unfocus();
      widget.onSend(whole);
    } on Problem catch (problem) {
      setState(() => _wrong = problem.message);
    }
  }

  String? get _preview {
    try {
      return 'Send to ${spaced(_entry.whole)}';
    } on Problem {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final country = _entry.country;
    final style = fieldLook(context);
    const digits = fieldText;
    final large = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LoginStep(
      icon: Icons.phone_iphone_rounded,
      title: 'Your phone number',
      detail: 'Use the number linked to Telegram.',
      plain: true,
      children: [
        Material(
          color: look.panel,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: edge,
          ),
          child: InkWell(
            onTap: _pick,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: LoginSizes.of(context).roomy ? 15 : 12,
              ),
              child: Row(
                children: [
                  if (country != null) ...[
                    ExcludeSemantics(
                      child: Text(
                        country.flagEmoji,
                        style: const TextStyle(fontSize: 22, height: 1.2),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      country == null ? 'Choose country' : nameOf(country),
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: country == null ? look.muted : look.text,
                      ),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, color: look.muted),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Numbers go from left to right in every language.
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              SizedBox(
                width: 40 + 14 * large * max(4, _entry.code.text.length + 1),
                child: Semantics(
                  label: 'Country code',
                  child: TextField(
                    key: const Key('code'),
                    controller: _entry.code,
                    style: digits,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      TextInputFormatter.withFunction((_, now) {
                        final text = latinDigits(now.text);
                        return now.copyWith(text: text);
                      }),
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    onChanged: _codeTyped,
                    decoration: style.copyWith(
                      prefixText: '+',
                      prefixStyle: digits.copyWith(color: look.text),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  label: 'Phone number',
                  child: TextField(
                    key: const Key('number'),
                    controller: _entry.number,
                    focusNode: _number,
                    autofocus: true,
                    style: digits,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [
                      AutofillHints.telephoneNumberNational,
                    ],
                    inputFormatters: [NumberSpaces()],
                    onChanged: _numberTyped,
                    onSubmitted: (_) => _send(),
                    decoration: fieldLook(context, hint: 'Phone number')
                        .copyWith(
                          suffixIcon: _entry.number.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear',
                                  onPressed: () {
                                    _entry.number.clear();
                                    _numberTyped('');
                                  },
                                  icon: Icon(
                                    Icons.cancel_rounded,
                                    size: 21,
                                    color: look.muted,
                                  ),
                                ),
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_wrong != null) LoginError(_wrong!) else widget.trouble,
        SizedBox(height: LoginSizes.of(context).roomy ? 12 : 8),
        if (!widget.blocked) ...[
          Text(
            widget.busy ? 'Connecting to Telegram…' : _preview ?? '',
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: smallText(context),
          ),
          const SizedBox(height: 8),
        ],
        LoginButton(
          widget.busy ? 'Cancel' : 'Send code',
          waits: widget.busy,
          onPressed: widget.busy ? widget.onCancel : _send,
        ),
      ],
    );
  }
}
