import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/login/login_parts.dart';
import 'package:gramix/ui/features/login/phone_number.dart';

/// A box for every digit, with one field behind them for autofill.
class CodeBoxes extends StatefulWidget {
  const CodeBoxes({
    super.key,
    required this.controller,
    required this.length,
    required this.wrong,
    required this.busy,
    required this.onChanged,
  });
  final TextEditingController controller;
  final int length;

  final bool wrong;

  final bool busy;
  final ValueChanged<String> onChanged;
  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  TextEditingValue _digits(TextEditingValue old, TextEditingValue now) {
    if (widget.busy) return old;
    var all = latinDigits(now.text).replaceAll(RegExp(r'\D'), '');
    // A whole code pasted after the first digits replaces them.
    final before = old.text.length;
    if (all.startsWith(old.text) && all.length - before >= widget.length) {
      all = all.substring(before);
    }
    final text = all.substring(0, min(all.length, widget.length));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Keeps the cursor at the end, or selects all of a wrong code.
  void _place() {
    final length = widget.controller.text.length;
    widget.controller.selection = TextSelection(
      baseOffset: widget.wrong ? 0 : length,
      extentOffset: length,
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(
      height: LoginSizes.of(context).roomy ? 68 : 60,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: ListenableBuilder(
              listenable: Listenable.merge([widget.controller, _focus]),
              builder: (context, _) {
                final text = widget.controller.text;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 10,
                  children: [
                    for (var i = 0; i < widget.length; i++)
                      Flexible(
                        child: _Box(
                          i < text.length ? text[i] : '',
                          wrong: widget.wrong,
                          active: _focus.hasFocus && i == text.length,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Semantics(
            label: 'Login code, ${widget.length} digits',
            child: TextSelectionTheme(
              data: const TextSelectionThemeData(
                selectionColor: Colors.transparent,
                selectionHandleColor: Colors.transparent,
              ),
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                autofocus: true,
                expands: true,
                maxLines: null,
                showCursor: false,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                style: const TextStyle(color: Colors.transparent, fontSize: 1),
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [TextInputFormatter.withFunction(_digits)],
                onTap: _place,
                onChanged: widget.onChanged,
                decoration: const InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Box extends StatelessWidget {
  const _Box(this.digit, {required this.wrong, required this.active});
  final String digit;
  final bool wrong, active;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      constraints: const BoxConstraints(maxWidth: 60),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: look.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          width: 1.6,
          color: wrong
              ? look.danger
              : active
              ? look.accent
              : Colors.white.withValues(alpha: .12),
        ),
      ),
      child: active
          ? Container(width: 2, height: 30, color: look.accent)
          : FittedBox(
              child: Text(
                digit,
                style: const TextStyle(
                  fontSize: 30,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
    );
  }
}
