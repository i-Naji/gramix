import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/song.dart';
import 'package:gramix/platform/phone.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/empty.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/song_page.dart';

const allSongsPage = SongPage(title: 'All songs', within: Within());

const EmptyAction browseSongs = (label: 'Browse songs', onTap: _browse);
void _browse(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => allSongsPage)).ignore();

const downloadsPage = SongPage(
  title: 'Downloads',
  within: Within(saved: true),
  empty: Empty(
    Icons.download_for_offline_outlined,
    'No downloads yet',
    'Songs you download play without internet.',
    action: browseSongs,
  ),
);

/// Longer lists ask before the download.
const _many = 20;

bool canSave(WidgetRef ref, Song song) =>
    song.uniqueId.isNotEmpty && ref.watch(downloadsProvider) != null;

String saveLabel(SaveState? state, double? part) => switch (state) {
  null => 'Download',
  SaveState.done => 'Downloaded',
  SaveState.failed => 'Not saved',
  SaveState.waiting => part == null ? 'Waiting' : '${(part * 100).round()}%',
};

IconData saveIcon(SaveState? state) => switch (state) {
  null => Icons.download_for_offline_outlined,
  SaveState.done => Icons.download_done_rounded,
  SaveState.failed => Icons.error_outline_rounded,
  SaveState.waiting => Icons.downloading_rounded,
};

class SaveBuilder extends ConsumerWidget {
  const SaveBuilder(this.song, {super.key, required this.builder});
  final Song song;
  final Widget Function(BuildContext, SaveState?, double? part) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      savesProvider.select((s) => s.value?[song.uniqueId]),
    );
    final now = ref.watch(downloadsProvider)?.now;
    if (now == null || state != SaveState.waiting) {
      return builder(context, state, null);
    }
    return ValueListenableBuilder(
      valueListenable: now,
      builder: (context, on, _) =>
          builder(context, state, on?.file == song.uniqueId ? on!.part : null),
    );
  }
}

/// The progress of a download. A tap stops it.
class SaveRing extends StatelessWidget {
  const SaveRing(this.part, {super.key, this.size = 30});

  /// Null while it waits for its turn.
  final double? part;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      fit: StackFit.expand,
      children: [
        CircularProgressIndicator(
          value: part ?? 0,
          strokeWidth: 2.5,
          color: context.look.accent,
          backgroundColor: context.look.muted.withValues(alpha: .3),
        ),
        Icon(Icons.close_rounded, size: size * .55, color: context.look.text),
      ],
    ),
  );
}

class SaveButton extends ConsumerWidget {
  const SaveButton(this.song, {super.key});
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canSave(ref, song)) return const SizedBox.shrink();
    final look = context.look;
    return SaveBuilder(
      song,
      builder: (context, state, part) => IconButton(
        tooltip: switch (state) {
          null => 'Download',
          SaveState.done => 'Remove download',
          SaveState.failed => 'Not downloaded',
          SaveState.waiting => 'Cancel download',
        },
        onPressed: () => toggleSave(context, ref, song),
        padding: EdgeInsets.zero,
        icon: switch (state) {
          null => Icon(Icons.download_rounded, size: 25, color: look.muted),
          SaveState.done => Icon(
            Icons.download_done_rounded,
            size: 25,
            color: look.accent,
          ),
          SaveState.failed => Icon(
            Icons.error_outline_rounded,
            size: 25,
            color: look.danger,
          ),
          SaveState.waiting => SaveRing(part),
        },
      ),
    );
  }
}

Future<void> toggleSave(BuildContext context, WidgetRef ref, Song song) async {
  final downloads = ref.read(downloadsProvider);
  if (downloads == null) return;
  switch (ref.read(savesProvider).value?[song.uniqueId]) {
    case null:
      await downloads.add([song]);
      if (!await downloads.waits(song) || !context.mounted) return;
      if (ref.read(sessionProvider).online) return;
      say(
        context,
        'It downloads once you\'re connected.',
        icon: Icons.schedule_rounded,
      );
    case SaveState.failed:
      final why = await ref.read(libraryProvider)?.saveProblem(song.uniqueId);
      if (context.mounted) {
        say(
          context,
          why ?? 'This song can\'t be saved.',
          wrong: true,
          action: (label: 'Try again', onTap: () => downloads.add([song])),
        );
      }
      await downloads.remove([song.uniqueId]);
    case SaveState.waiting:
      await downloads.remove([song.uniqueId]);
    case SaveState.done:
      final yes = await askYes(
        context,
        title: 'Remove this download?',
        text: 'The file goes away. The song stays in your chats.',
        yes: 'Remove',
      );
      if (yes) await downloads.remove([song.uniqueId]);
  }
}

/// Downloads what is missing of a list. [shown] can have songs from Telegram.
Future<void> saveAll(
  BuildContext context,
  WidgetRef ref,
  Within within, {
  String query = '',
  List<Song> shown = const [],
}) async {
  final downloads = ref.read(downloadsProvider);
  final library = ref.read(libraryProvider);
  if (downloads == null || library == null) return;
  final (:files, :size) = await library.notSaved(within: within, query: query);
  if (!context.mounted) return;
  final has = ref.read(savesProvider).value ?? const {};
  final here = {...files};
  final far = [
    for (final song in shown)
      if (song.uniqueId.isNotEmpty &&
          !has.containsKey(song.uniqueId) &&
          here.add(song.uniqueId))
        song,
  ];
  final count = files.length + far.length;
  if (count == 0) return say(context, 'These songs are already here.');
  if (count > _many) {
    final all = far.fold(size, (sum, song) => sum + song.size);
    final yes = await askYes(
      context,
      title: 'Download ${songCount(count)}?',
      text:
          'They need about ${room(all)}. On mobile data that can be '
          'expensive. Keep Gramix open, or play music, while they load.',
      yes: 'Download',
    );
    if (!yes) return;
  }
  if (files.isNotEmpty) await downloads.addFiles(files);
  if (far.isNotEmpty) await downloads.want(far);
  if (context.mounted) {
    say(
      context,
      'Downloading ${songCount(count)}',
      icon: Icons.download_rounded,
    );
  }
}

Future<bool> askYes(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

class SaveMark extends ConsumerWidget {
  const SaveMark(this.song, {super.key});
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      savesProvider.select((s) => s.value?[song.uniqueId]),
    );
    if (state == null) return const SizedBox.shrink();
    final look = context.look;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: Icon(
        saveIcon(state),
        size: 16,
        semanticLabel: saveLabel(state, null),
        color: switch (state) {
          SaveState.done => look.accent,
          SaveState.failed => look.danger,
          SaveState.waiting => look.muted,
        },
      ),
    );
  }
}

class SaveTile extends ConsumerWidget {
  const SaveTile(this.song, {super.key});
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canSave(ref, song)) return const SizedBox.shrink();
    final problem = ref.watch(saveProblemProvider(song.uniqueId)).value;
    return SaveBuilder(
      song,
      builder: (context, state, part) => ListTile(
        leading: Icon(saveIcon(state)),
        title: Text(switch (state) {
          null => 'Download',
          SaveState.done => 'Remove download',
          SaveState.failed => 'Not downloaded',
          SaveState.waiting =>
            part == null
                ? 'Waiting to download'
                : 'Downloading, ${saveLabel(state, part)}',
        }),
        subtitle: switch (state) {
          SaveState.failed when problem != null => Text(problem),
          SaveState.waiting => const Text('Tap to cancel'),
          _ => null,
        },
        onTap: state == SaveState.failed
            ? null
            : () => toggleSave(context, ref, song),
      ),
    );
  }
}

/// The name of the downloads folder on this system.
String get musicPlace => defaultTargetPlatform == TargetPlatform.iOS
    ? 'Gramix in the Files app'
    : 'Music/Gramix';

/// The state of the downloads, on top of their list.
class SaveStatus extends ConsumerWidget {
  const SaveStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    final states = ref.watch(savesProvider).value?.values ?? const [];
    if (downloads == null || states.isEmpty) return const SizedBox.shrink();
    int count(SaveState state) => states.where((s) => s == state).length;
    final waiting = count(SaveState.waiting), failed = count(SaveState.failed);
    return ListenableBuilder(
      listenable: Listenable.merge([downloads.now, downloads.problem]),
      builder: (context, _) {
        final hint = Hint(
          [
            '${room(ref.watch(savedSizeProvider).value ?? 0)} on this phone.',
            if (downloads.problem.value case final problem?)
              problem
            else if (waiting > 0)
              downloads.now.value == null
                  ? '${songCount(waiting)} waiting for a connection.'
                  : '${songCount(waiting)} to go.',
            if (failed > 0) '${songCount(failed)} could not be saved.',
          ].join(' '),
        );
        final place = downloads.place;
        if (place == null) return hint;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            hint,
            RowGroup(
              children: [
                GroupRow(
                  icon: Icons.folder_outlined,
                  title: musicPlace,
                  onTap: () async {
                    if (await openMusicFolder(place)) return;
                    if (!context.mounted) return;
                    say(context, 'Look for $musicPlace on your phone.');
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

Future<void> removeSaves(BuildContext context, WidgetRef ref) async {
  final downloads = ref.read(downloadsProvider);
  final files = ref.read(savesProvider).value?.keys ?? const <String>[];
  final yes = await askYes(
    context,
    title: 'Remove all downloads?',
    text: 'The files go away. The songs stay in your chats.',
    yes: 'Remove all',
  );
  if (yes) await downloads?.remove([...files]);
}
