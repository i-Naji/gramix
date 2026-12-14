import 'package:flutter/material.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/words.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';

String orderName(SongOrder order, Within within) => switch (order) {
  SongOrder.mine when within.liked => 'Last liked',
  SongOrder.mine when within.saved => 'Last downloaded',
  SongOrder.mine => 'Your order',
  SongOrder.newest => 'Newest first',
  SongOrder.oldest => 'Oldest first',
  SongOrder.views => 'Most viewed',
  SongOrder.reactions => 'Most reactions',
  SongOrder.plays => 'Most played',
  SongOrder.title => 'Title',
  SongOrder.artist => 'Artist',
  SongOrder.length => 'Longest first',
};

/// The settings key for the order of a list.
String orderKey(Within within) => [
  'order',
  switch (within) {
    Within(:final chat?) => 'chat $chat',
    Within(:final folder?) => 'folder $folder',
    Within(:final playlist?) => 'playlist $playlist',
    Within(:final artist?) => 'artist ${artistKey(artist)}',
    Within(:final smart?) => smart.name,
    Within(liked: true) => 'liked',
    Within(saved: true) => 'saved',
    _ => 'all',
  },
].join(' ');

/// Null for a list that was never sorted.
SongOrder? savedOrder(Map<String, Object?> settings, Within within) =>
    SongOrder.values.asNameMap()[settings[orderKey(within)]];

/// Lets you pick one of [values]. Null when it was cancelled.
Future<T?> pickOrder<T>(
  BuildContext context, {
  required List<T> values,
  required T value,
  required String Function(T) label,
}) => showSheet<T>(
  context,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Heading('Sort by'),
        ),
        for (final each in values)
          ListTile(
            selected: each == value,
            title: Text(label(each)),
            trailing: each == value
                ? Icon(Icons.check_rounded, color: context.look.accent)
                : null,
            onTap: () => Navigator.pop(context, each),
          ),
      ],
    ),
  ),
);
