import 'package:flutter/material.dart';

/// A dark colour that is always the same for the same name.
Color plainTint(String name) {
  var hash = 7;
  for (final unit in name.codeUnits) {
    hash = (hash * 31 + unit) & 0xffffff;
  }
  return HSLColor.fromAHSL(1, hash % 360, .42, .24).toColor();
}
