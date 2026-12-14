import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';

typedef Section = ({bool liked, bool saved, Smart? smart});

Section smartSection(Smart list) => (liked: false, saved: false, smart: list);

final smartCountProvider = StreamProvider.family<int, Smart>(
  (ref, smart) => Stream.value(0),
);
