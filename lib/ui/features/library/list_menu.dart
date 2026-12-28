import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';

/// What you can do with a list besides playing it.
Future<void> showListMenu(
  BuildContext context, {
  required String title,
  int? chat,
  required List<MenuRow> rows,
}) async {
  final act = await showSheet<VoidCallback>(
    context,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Line.title(title, size: 20),
            ),
            for (final row in rows)
              if (!row.danger) row,
            if (chat != null) KeepAllRow(chat),
            for (final row in rows)
              if (row.danger) row,
          ],
        ),
      ),
    ),
  );
  if (context.mounted) act?.call();
}

class MenuRow extends StatelessWidget {
  const MenuRow(
    this.icon,
    this.text, {
    super.key,
    this.detail,
    this.danger = false,
    required this.onTap,
  });
  final IconData icon;
  final String text;

  final String? detail;

  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(icon, color: danger ? look.danger : look.accent),
      title: Line.title(text, size: 16, color: danger ? look.danger : null),
      trailing: detail == null ? null : Line(detail!, size: 14),
      onTap: () => Navigator.pop(context, onTap),
    );
  }
}

/// A switch to keep all songs of a big chat on the phone.
class KeepAllRow extends ConsumerWidget {
  const KeepAllRow(this.chat, {super.key});
  final int chat;

  /// The rough size of a song in the database, in bytes.
  static const _each = 1100;

  Future<void> _set(BuildContext context, WidgetRef ref, bool on) async {
    final sync = ref.read(sessionProvider).library;
    final depth = ref.read(chatDepthProvider(chat)).value;
    if (sync == null || depth == null) return;
    final all = depth.total;
    if (on && (all == null || all > 20000)) {
      final yes = await askYes(
        context,
        title: all == null ? 'Keep all songs?' : 'Keep ${songCount(all)}?',
        text: all == null
            ? 'This chat may have a lot of songs. Getting their names and '
                  'small covers can take hours and needs room on this phone. '
                  'The music itself is not downloaded.'
            : 'Their names and small covers need about ${room(all * _each)} '
                  'on this phone, and it can take hours to get them. The music '
                  'itself is not downloaded.',
        yes: 'Keep all',
      );
      if (!yes) return;
    }
    await sync.keepAll(chat, on);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final depth = ref.watch(chatDepthProvider(chat)).value;
    if (depth == null || depth.from == null && !depth.keepAll) {
      return const SizedBox.shrink();
    }
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      value: depth.keepAll,
      onChanged: (on) => _set(context, ref, on),
      secondary: Icon(Icons.offline_pin_outlined, color: context.look.accent),
      title: const Line.title('Keep all songs in the list', size: 16),
      subtitle: Text(
        depth.from == null
            ? 'All ${songCount(depth.kept)} are here'
            : switch (depth.total) {
                final all? =>
                  '${grouped(depth.kept)} of ${songCount(all)} are here. '
                      'Telegram has the rest.',
                null =>
                  '${songCount(depth.kept)} are here. Telegram can have more.',
              },
      ),
    );
  }
}
