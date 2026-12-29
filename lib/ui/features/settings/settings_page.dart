import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/data/library/library_db.dart' show keptPerChat;
import 'package:gramix/data/session.dart';
import 'package:gramix/data/settings.dart';
import 'package:gramix/ui/core/theme.dart';
import 'package:gramix/ui/core/clock.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/pictures.dart';
import 'package:gramix/ui/features/library/feed.dart';
import 'package:gramix/ui/features/library/saving.dart';
import 'package:gramix/ui/features/settings/proxy_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider.notifier);
    final offline = session.client == null;
    final keeps = ref.read(downloadsProvider)?.keepsFiles ?? false;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Sign out of Telegram?'),
        content: Text(
          [
            !keeps
                ? 'Your liked songs, playlists and downloads on this phone are deleted too. Your proxies stay.'
                : 'Your liked songs and playlists on this phone are deleted too. The songs in $musicPlace stay on this phone, and your proxies too.',
            if (offline)
              'You are offline, so Telegram still lists this phone. Remove it there under Settings, Devices.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes ?? false) await session.signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(sessionProvider);
    final songs = ref.watch(songCountProvider(false)).value;
    final sync = now.library;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Settings',
          style: TextStyle(fontWeight: heavy, fontSize: 24),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        children: [
          if (now.busy) const LinearProgressIndicator(),
          RowGroup(
            children: [
              GroupRow(
                icon: now.proxy == null
                    ? Icons.public_rounded
                    : Icons.shield_outlined,
                title: now.proxy == null ? 'Connection' : 'Proxy',
                detail: now.status,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ProxyPage()),
                ),
              ),
              if (sync != null)
                GroupRow(
                  icon: Icons.library_music_outlined,
                  title: 'Songs',
                  detail: songs == null ? null : grouped(songs),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const SongsPage()),
                  ),
                ),
              GroupRow(
                icon: Icons.contrast_rounded,
                title: 'Look',
                detail: switch (ref.watch(themeModeProvider)) {
                  ThemeMode.system => 'Like the phone',
                  ThemeMode.light => 'Light',
                  ThemeMode.dark => 'Dark',
                },
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const LookPage()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          RowGroup(
            children: [
              GroupRow(
                icon: Icons.logout_rounded,
                title: now.leaving ? 'Signing out…' : 'Sign out',
                color: context.look.danger,
                opens: false,
                onTap: now.leaving ? null : () => _signOut(context, ref),
              ),
            ],
          ),
          if (now.issue != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  now.issue!,
                  style: TextStyle(color: context.look.danger),
                ),
              ),
            ),
          const EndRoom(),
        ],
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title, style: TextStyle(fontWeight: heavy, fontSize: 24)),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      children: [...children, const EndRoom()],
    ),
  );
}

class SongsPage extends ConsumerWidget {
  const SongsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(sessionProvider.select((s) => s.library));
    final songs = ref.watch(songCountProvider(false)).value;
    final big = [
      for (final c in ref.watch(everyChatProvider).value ?? const <ChatSongs>[])
        if (c.keepAll) c,
    ];
    final all = ref.watch(everywhereProvider).value;
    return _Part('Songs', [
      RowGroup(
        children: [
          GroupRow(
            icon: Icons.cloud_outlined,
            title: 'In all your chats',
            opens: false,
            detail: all == null
                ? null
                : '${grouped(all.songs)}${all.open > 0 ? '+' : ''}',
          ),
          GroupRow(
            icon: Icons.library_music_outlined,
            title: 'On this phone',
            detail: songs == null ? null : grouped(songs),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => allSongsPage)),
          ),
          if (sync?.downloads != null)
            GroupRow(
              icon: Icons.download_for_offline_outlined,
              title: 'Downloads',
              detail: room(ref.watch(savedSizeProvider).value ?? 0),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => downloadsPage)),
            ),
        ],
      ),
      if (sync != null)
        ValueListenableBuilder(
          valueListenable: sync.status,
          builder: (context, index, _) => Hint(
            [
              if (all != null && all.open > 0)
                'Still counting, ${grouped(all.open)} of '
                    '${grouped(all.chats)} chats to go.',
              'The newest songs of each chat are here, up to '
                  '${grouped(keptPerChat)}, and all that you like, play or '
                  'download. With more than 100,000 songs, chats have fewer '
                  'here. Telegram has the older ones.',
              if (searchNote(context, index) case final note?)
                note.endsWith('.') ? note : '$note.',
            ].join(' '),
          ),
        ),
      if (sync != null)
        RowGroup(
          children: [
            SwitchListTile(
              value: ref.watch(hidesArchiveProvider).value ?? true,
              onChanged: sync.library.hideArchive,
              secondary: Icon(
                Icons.archive_outlined,
                color: context.look.accent,
              ),
              title: const Line.title('Hide archived chats', size: 16),
              subtitle: const Text(
                'Their music is only in Chats, under Archived',
              ),
            ),
          ],
        ),
      const SizedBox(height: 26),
      const Heading('Chats with all songs'),
      if (big.isEmpty)
        const Hint(
          'Big chats can have all of their songs in your lists. Open one, and '
          'turn it on in its menu.',
        )
      else
        RowGroup(
          children: [
            for (final c in big)
              SwitchListTile(
                value: true,
                onChanged: (_) => sync?.keepAll(c.chat.id, false),
                secondary: ChatArt(c.chat, size: 40),
                title: Line.title(c.chat.title, size: 16),
                subtitle: Text(songCount(c.songs)),
              ),
          ],
        ),
    ]);
  }
}

class LookPage extends ConsumerWidget {
  const LookPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Part('Look', [
    RowGroup(
      children: [
        const _Theme(),
        SwitchListTile(
          value: ref.watch(glassProvider),
          onChanged: (on) =>
              ref.read(settingsProvider.notifier).set('glass', on),
          secondary: Icon(Icons.blur_on_rounded, color: context.look.accent),
          title: const Line.title('Glass', size: 16),
          subtitle: const Text('Turn it off if scrolling is not smooth'),
        ),
        SwitchListTile(
          value: ref.watch(oneRowProvider),
          onChanged: (on) =>
              ref.read(settingsProvider.notifier).set('oneRow', on),
          secondary: Icon(
            Icons.call_to_action_outlined,
            color: context.look.accent,
          ),
          title: const Line.title('Smaller player', size: 16),
          subtitle: const Text('One row above the tabs, with more songs'),
        ),
        SwitchListTile(
          value: ref.watch(showPostsProvider),
          onChanged: (on) =>
              ref.read(settingsProvider.notifier).set('posts', on),
          secondary: Icon(Icons.notes_rounded, color: context.look.accent),
          title: const Line.title('Captions and comments', size: 16),
          subtitle: const Text('What people wrote with a song'),
        ),
      ],
    ),
  ]);
}

class _Theme extends ConsumerWidget {
  const _Theme();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(themeModeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.contrast_rounded, color: context.look.accent),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Line.title('Theme', size: 16),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (mode, name) in const [
                      (ThemeMode.system, 'System'),
                      (ThemeMode.light, 'Light'),
                      (ThemeMode.dark, 'Dark'),
                    ])
                      Pill(
                        name,
                        on: mode == now,
                        onTap: () => ref
                            .read(settingsProvider.notifier)
                            .set('theme', mode.name),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
