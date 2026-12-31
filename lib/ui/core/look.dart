import 'package:flutter/material.dart';

/// Our colours for dark and light.
class Look extends ThemeExtension<Look> {
  const Look({
    required this.accent,
    required this.fill,
    required this.paper,
    required this.panel,
    required this.line,
    required this.text,
    required this.muted,
    required this.danger,
    required this.field,
    required this.edge,
    required this.disc,
    required this.onDisc,
    required this.discRing,
    required this.sky,
    required this.loaded,
    required this.unplayed,
    required this.card,
    required this.tint,
    required this.onTint,
    required this.mix,
  });

  static const dark = Look(
    accent: Color(0xff1aa7ff),
    fill: Color(0xff0077d6),
    paper: Color(0xff05070f),
    panel: Color(0xff121826),
    line: Color(0xff232b3b),
    text: Colors.white,
    muted: Color(0xffa3abbd),
    danger: Color(0xffff6b66),
    field: Color(0x14ffffff),
    edge: Color(0x1affffff),
    disc: Colors.white,
    onDisc: Color(0xff05070f),
    discRing: Color(0xff0077d6),
    sky: [Color(0xff0a3577), Color(0xff061a3f), Color(0xff040b1c)],
    loaded: Color(0x75ffffff),
    unplayed: Color(0x33ffffff),
    card: Color(0xff0b2144),
    tint: Color(0xff0a4a8c),
    onTint: Colors.white,
    mix: (Color(0xffa98bff), Color(0xffff7fd1)),
  );
  static const light = Look(
    accent: Color(0xff0057b8),
    fill: Color(0xff0967cb),
    paper: Color(0xfff0f5fc),
    panel: Colors.white,
    line: Color(0xffd3dfef),
    text: Color(0xff10223d),
    muted: Color(0xff3c4e66),
    danger: Color(0xffb42332),
    field: Colors.white,
    edge: Color(0xffd3dfef),
    disc: Color(0xff0967cb),
    onDisc: Colors.white,
    discRing: Colors.white,
    sky: [Color(0xffd2e6ff), Color(0xffe5f0ff), Color(0xfff0f5fc)],
    loaded: Color(0xff829ab7),
    unplayed: Color(0xffc2d2e6),
    card: Colors.white,
    tint: Color(0xffdcebff),
    onTint: Color(0xff0057b8),
    mix: (Color(0xff6b3fe0), Color(0xffc22b8c)),
  );

  /// For icons and text.
  final Color accent;

  /// Behind white text.
  final Color fill;
  final Color paper, panel, line, text, muted, danger;

  /// Input fields and their border.
  final Color field, edge;

  final Color disc, onDisc, discRing;

  /// Behind the big player, from the top down.
  final List<Color> sky;

  /// The parts of the wave that were not played yet.
  final Color loaded, unplayed;

  /// The current song in the queue.
  final Color card;

  final Color tint, onTint;

  /// Where two songs are mixed, from left to right.
  final (Color, Color) mix;

  /// For text on [light] glass, which can lie over a dark cover.
  static final lightGlass = light.copyWith(
    accent: const Color(0xff003778),
    muted: const Color(0xff28394f),
  );

  @override
  Look copyWith({Color? accent, Color? muted}) => Look(
    accent: accent ?? this.accent,
    muted: muted ?? this.muted,
    fill: fill,
    paper: paper,
    panel: panel,
    line: line,
    text: text,
    danger: danger,
    field: field,
    edge: edge,
    disc: disc,
    onDisc: onDisc,
    discRing: discRing,
    sky: sky,
    loaded: loaded,
    unplayed: unplayed,
    card: card,
    tint: tint,
    onTint: onTint,
    mix: mix,
  );

  @override
  Look lerp(Look? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    final (left, right) = this.mix;
    return Look(
      accent: mix(accent, other.accent),
      fill: mix(fill, other.fill),
      paper: mix(paper, other.paper),
      panel: mix(panel, other.panel),
      line: mix(line, other.line),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      danger: mix(danger, other.danger),
      field: mix(field, other.field),
      edge: mix(edge, other.edge),
      disc: mix(disc, other.disc),
      onDisc: mix(onDisc, other.onDisc),
      discRing: mix(discRing, other.discRing),
      sky: [for (final (i, c) in sky.indexed) mix(c, other.sky[i])],
      loaded: mix(loaded, other.loaded),
      unplayed: mix(unplayed, other.unplayed),
      card: mix(card, other.card),
      tint: mix(tint, other.tint),
      onTint: mix(onTint, other.onTint),
      mix: (mix(left, other.mix.$1), mix(right, other.mix.$2)),
    );
  }
}

extension LookOf on BuildContext {
  Look get look => Theme.of(this).extension<Look>() ?? Look.dark;
}
