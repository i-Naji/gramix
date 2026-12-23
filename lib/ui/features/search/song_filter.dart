import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/sorting.dart';

enum SongLength {
  any('Any length'),
  short('Under 5 min', atMost: 299),
  long('5 to 20 min', atLeast: 300, atMost: 1200),
  mix('Over 20 min', atLeast: 1201);

  const SongLength(this.label, {this.atLeast, this.atMost});
  final String label;
  final int? atLeast, atMost;
}

enum SongAge {
  any('Any time'),
  week('Past week', days: 7),
  month('Past month', days: 30),
  year('Past year', days: 365);

  const SongAge(this.label, {this.days});
  final String label;
  final int? days;
}

/// What the songs in a search have to be, apart from the words.
class SongFilter {
  const SongFilter({
    this.liked = false,
    this.saved = false,
    this.folder,
    this.length = SongLength.any,
    this.age = SongAge.any,
    this.order,
  });

  final bool liked, saved;
  final int? folder;
  final SongLength length;
  final SongAge age;

  final SongOrder? order;

  int get count => [
    liked || saved || folder != null,
    length != SongLength.any,
    age != SongAge.any,
    order != null,
  ].where((on) => on).length;

  Within get within => Within(
    liked: liked,
    saved: saved,
    folder: folder,
    atLeast: length.atLeast,
    atMost: length.atMost,
    since: switch (age.days) {
      final days? =>
        DateTime.now().millisecondsSinceEpoch ~/ 1000 - days * 86400,
      null => null,
    },
  );
}

/// Null when it was cancelled.
Future<SongFilter?> pickFilter(
  BuildContext context, {
  required SongFilter now,
}) => showSheet<SongFilter>(context, builder: (_) => _Sheet(now));

typedef _From = ({bool liked, bool saved, int? folder});

const _From _anywhere = (liked: false, saved: false, folder: null);
const _From _likes = (liked: true, saved: false, folder: null);
const _From _downloads = (liked: false, saved: true, folder: null);

class _Sheet extends ConsumerStatefulWidget {
  const _Sheet(this.now);
  final SongFilter now;
  @override
  ConsumerState<_Sheet> createState() => _SheetState();
}

class _SheetState extends ConsumerState<_Sheet> {
  late _From _from = (
    liked: widget.now.liked,
    saved: widget.now.saved,
    folder: widget.now.folder,
  );
  late var _length = widget.now.length;
  late var _age = widget.now.age;
  late var _order = widget.now.order;

  SongFilter get _filter => SongFilter(
    liked: _from.liked,
    saved: _from.saved,
    folder: _from.folder,
    length: _length,
    age: _age,
    order: _order,
  );

  Widget _part<T>(
    String title,
    List<T> values,
    T value,
    String Function(T) label,
    ValueChanged<T> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Line.title(title, size: 16)),
        Wrap(
          spacing: 8,
          children: [
            for (final each in values)
              Pill(
                label(each),
                on: each == value,
                onTap: () => setState(() => onChanged(each)),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final folders = ref.watch(chatFoldersProvider).value ?? const [];
    final within = _filter.within;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Heading('Filter songs'),
                  _part<_From>(
                    'From',
                    [
                      _anywhere,
                      _likes,
                      if (ref.watch(downloadsProvider) != null) _downloads,
                      for (final folder in folders)
                        (liked: false, saved: false, folder: folder.id),
                    ],
                    _from,
                    (from) => switch (from) {
                      _likes => 'Liked songs',
                      _downloads => 'Downloads',
                      (liked: _, saved: _, :final folder?) => drawable(
                        folders.firstWhere((f) => f.id == folder).name,
                      ),
                      _ => 'All chats',
                    },
                    (from) => _from = from,
                  ),
                  _part(
                    'Length',
                    SongLength.values,
                    _length,
                    (length) => length.label,
                    (length) => _length = length,
                  ),
                  _part(
                    'Posted',
                    SongAge.values,
                    _age,
                    (age) => age.label,
                    (age) => _age = age,
                  ),
                  _part<SongOrder?>(
                    'Sort by',
                    [
                      null,
                      if (within.isMine) SongOrder.newest,
                      SongOrder.oldest,
                      SongOrder.views,
                      SongOrder.plays,
                      SongOrder.title,
                      SongOrder.length,
                    ],
                    _order,
                    (order) => orderName(order ?? within.order, within),
                    (order) => _order = order,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                TextButton(
                  onPressed: _filter.count == 0
                      ? null
                      : () => Navigator.pop(context, const SongFilter()),
                  child: const Text('Clear'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _filter),
                    child: const Text('Show songs'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
