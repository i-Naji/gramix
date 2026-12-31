import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/theme.dart';

double contrast(Color a, Color b) {
  final one = a.computeLuminance(), two = b.computeLuminance();
  return (max(one, two) + .05) / (min(one, two) + .05);
}

void main() {
  for (final (name, look) in [('dark', Look.dark), ('light', Look.light)]) {
    test('all text can be read in the $name look', () {
      for (final behind in [look.paper, look.panel, look.card, ...look.sky]) {
        for (final ink in [look.text, look.muted]) {
          expect(contrast(ink, behind), greaterThan(4.5), reason: '$ink');
        }
        final least = look.sky.contains(behind) ? 3.0 : 4.5;
        expect(contrast(look.accent, behind), greaterThan(least));
        final (left, right) = look.mix;
        for (final magic in [left, right]) {
          expect(contrast(magic, behind), greaterThan(3), reason: '$magic');
        }
      }
      expect(contrast(look.danger, look.paper), greaterThan(4.5));
      expect(contrast(Colors.white, look.fill), greaterThan(4.5));
      expect(contrast(look.onTint, look.tint), greaterThan(4.5));
      expect(contrast(look.onDisc, look.disc), greaterThan(4.5));
    });
  }

  test('on android large text is smaller and small text stays', () {
    const usual = RobotoScaler(TextScaler.noScaling);
    expect(usual.scale(12), 12);
    expect(usual.scale(14), 14);
    expect(usual.scale(14.5), 14);
    expect(usual.scale(26), closeTo(24.4, .1));
    const large = RobotoScaler(TextScaler.linear(2));
    expect(large.scale(12), 24);
    expect(large.scale(26), closeTo(48.9, .1));
    expect(large, const RobotoScaler(TextScaler.linear(2)));
  });
}
