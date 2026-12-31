/// The part of a song that is heard when songs are mixed, in its own time.
class Mix {
  const Mix({
    this.from = Duration.zero,
    required this.to,
    this.into = Duration.zero,
    this.out,
  });

  /// Heard from here to there. The rest of the song is left out.
  final Duration from, to;

  /// Up to here the song before it still sounds.
  final Duration into;

  /// From here on the next song sounds too.
  final Duration? out;

  Duration get length => to - from;

  /// Where two songs sound at once, as parts of [length].
  List<({double start, double end})> get shared {
    double part(Duration at) =>
        ((at - from).inMicroseconds / length.inMicroseconds).clamp(0.0, 1.0);
    return [
      if (length > Duration.zero) ...[
        if (into > from) (start: 0, end: part(into)),
        if (out case final out? when out < to) (start: part(out), end: 1),
      ],
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is Mix &&
      other.from == from &&
      other.to == to &&
      other.into == into &&
      other.out == out;

  @override
  int get hashCode => Object.hash(from, to, into, out);
}
