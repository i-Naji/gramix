import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gramix/data/session.dart';
import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/core/glass.dart';
import 'package:gramix/ui/core/line.dart';
import 'package:gramix/ui/core/look.dart';
import 'package:gramix/ui/core/notice.dart';
import 'package:gramix/ui/features/login/proxy_editor.dart';

/// Asks before the IP address can be seen.
Future<bool> mayGoDirect(BuildContext context) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => GlassDialog(
      title: const Text('Connect without a proxy?'),
      content: const Text(
        'Telegram and your internet provider will see your own address.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Connect directly'),
        ),
      ],
    ),
  );
  return yes ?? false;
}

class ProxyList extends ConsumerStatefulWidget {
  const ProxyList({super.key});
  @override
  ConsumerState<ProxyList> createState() => _ProxyListState();
}

class _ProxyListState extends ConsumerState<ProxyList> {
  /// The last ping of each proxy, by link. Null for no answer.
  final _pings = <String, int?>{};
  bool _testing = false;

  SessionController get _session => ref.read(sessionProvider.notifier);

  /// [old] is the one to change, and [from] a link that fills in the form.
  Future<void> _edit({ProxySettings? old, ProxySettings? from}) async {
    final session = _session;
    final choice = await showSheet<ProxySettings>(
      context,
      builder: (_) => ProxyEditor(initial: from ?? old, saved: old != null),
    );
    if (choice == null || !await session.useProxy(choice)) return;
    if (old == null || old.link == choice.link) return;
    try {
      // An open account doesn't wait for the connection.
      await session.ping(choice);
    } catch (_) {
      return;
    }
    await session.removeProxy(old);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    try {
      await _edit(from: ProxySettings.parse(text));
    } on Problem {
      if (!mounted) return;
      say(context, 'There is no proxy link to paste.', wrong: true);
    }
  }

  Future<void> _copy(ProxySettings proxy) async {
    await Clipboard.setData(ClipboardData(text: proxy.link));
    if (mounted) say(context, 'Link copied');
  }

  Future<void> _toggle(bool on) async {
    final session = _session;
    final now = ref.read(sessionProvider);
    if (on) {
      if (now.proxies.isEmpty) return _edit();
      await session.useProxy(now.proxies.first);
      return;
    }
    if (!await mayGoDirect(context)) return;
    if (await session.forgetProxy()) await session.connect();
  }

  Future<void> _connect() async {
    final session = _session;
    final direct = ref.read(sessionProvider).proxy == null;
    if (direct && session.held && !await mayGoDirect(context)) return;
    await session.connect();
  }

  Future<void> _remove(ProxySettings proxy, {required bool inUse}) async {
    final session = _session;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Remove this proxy?'),
        content: Text(
          inUse
              ? '${proxy.endpoint} is in use, so Gramix goes offline until you connect again.'
              : proxy.endpoint,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes == true) await session.removeProxy(proxy);
  }

  /// Only on a tap, since every proxy sees the IP address.
  Future<void> _test() async {
    final now = ref.read(sessionProvider);
    setState(() => _testing = true);
    await Future.wait([
      for (final proxy in now.proxies.isEmpty ? [null] : now.proxies)
        () async {
          int? ping;
          try {
            ping = await _session.ping(proxy);
          } catch (_) {
            // Shown as no answer.
          }
          if (mounted) setState(() => _pings[proxy?.link ?? ''] = ping);
        }(),
    ]);
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(sessionProvider);
    final look = context.look;
    final proxy = now.proxy;
    final wrong = now.issue != null && !now.online;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(
          children: [
            SwitchListTile(
              title: const Line.title('Use proxy', size: 16),
              subtitle: Text(
                proxy == null
                    ? 'Off'
                    : now.online
                    ? 'Connected to ${proxy.host}'
                    : now.leaving
                    ? 'Signing out…'
                    : now.busy || now.connected
                    ? 'Connecting…'
                    : 'Not connected',
                style: TextStyle(
                  color: proxy != null && now.online
                      ? goodColor(context)
                      : look.muted,
                ),
              ),
              value: proxy != null,
              onChanged: now.leaving ? null : _toggle,
            ),
          ],
        ),
        if (wrong)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(now.issue!, style: TextStyle(color: look.danger)),
            ),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Hint(
            'While this is on, Gramix never connects without the proxy. Music stops if the proxy does.',
          ),
        ),
        if (now.proxies.isNotEmpty) ...[
          RowGroup(
            children: [
              for (final p in now.proxies)
                _ProxyRow(
                  p,
                  inUse: p.link == proxy?.link,
                  tested:
                      _pings.containsKey(p.link) ||
                      (p.link == proxy?.link && now.online && now.ping != null),
                  ping: _pings.containsKey(p.link) || p.link != proxy?.link
                      ? _pings[p.link]
                      : now.ping,
                  onUse: now.leaving || p.link == proxy?.link
                      ? null
                      : () {
                          _pings.remove(p.link);
                          _session.useProxy(p);
                        },
                  onEdit: now.leaving ? null : () => _edit(old: p),
                  onCopy: () => _copy(p),
                  onRemove: now.leaving
                      ? null
                      : () => _remove(p, inUse: p.link == proxy?.link),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        RowGroup(
          children: [
            GroupRow(
              icon: Icons.add_rounded,
              title: 'Add proxy',
              opens: false,
              onTap: now.leaving ? null : _edit,
            ),
            GroupRow(
              icon: Icons.content_paste_rounded,
              title: 'Paste proxy link',
              opens: false,
              onTap: now.leaving ? null : _paste,
            ),
          ],
        ),
        const SizedBox(height: 14),
        RowGroup(
          children: [
            if (now.connected)
              GroupRow(
                icon: Icons.wifi_tethering_rounded,
                title: _testing ? 'Testing…' : 'Test connection',
                opens: false,
                detail: now.proxies.isEmpty && _pings.containsKey('')
                    ? _words(_pings[''])
                    : null,
                onTap: _testing ? null : _test,
              )
            else
              GroupRow(
                icon: now.busy ? Icons.close_rounded : Icons.refresh_rounded,
                title: now.busy ? 'Stop connecting' : 'Connect',
                opens: false,
                onTap: now.leaving
                    ? null
                    : now.busy
                    ? _session.cancel
                    : _connect,
              ),
          ],
        ),
      ],
    );
  }
}

Color goodColor(BuildContext context) =>
    Theme.brightnessOf(context) == Brightness.dark
    ? const Color(0xff66eac6)
    : const Color(0xff007a5a);

String _words(int? ping) => ping == null ? 'No answer' : '$ping ms';

class _ProxyRow extends StatelessWidget {
  const _ProxyRow(
    this.proxy, {
    required this.inUse,
    required this.tested,
    required this.ping,
    required this.onUse,
    required this.onEdit,
    required this.onCopy,
    required this.onRemove,
  });
  final ProxySettings proxy;
  final bool inUse, tested;
  final int? ping;
  final VoidCallback? onUse, onEdit, onRemove;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Semantics(
      selected: inUse,
      child: InkWell(
        onTap: onUse,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Row(
            children: [
              Icon(
                inUse
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: inUse ? look.accent : look.muted,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Line.title(proxy.host, size: 16),
                    Line('${proxy.kind.label}, port ${proxy.port}'),
                    if (tested && large) _Ping(ping),
                  ],
                ),
              ),
              if (tested && !large) ...[const SizedBox(width: 8), _Ping(ping)],
              PopupMenuButton<VoidCallback>(
                tooltip: 'More for ${proxy.endpoint}',
                icon: Icon(Icons.more_horiz_rounded, color: look.muted),
                onSelected: (act) => act(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: onCopy, child: const Text('Copy link')),
                  PopupMenuItem(
                    value: onEdit,
                    enabled: onEdit != null,
                    child: const Text('Edit'),
                  ),
                  PopupMenuItem(
                    value: onRemove,
                    enabled: onRemove != null,
                    child: Text('Remove', style: TextStyle(color: look.danger)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Signal bars and the ping.
class _Ping extends StatelessWidget {
  const _Ping(this.ping);
  final int? ping;
  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final (bars, color) = switch (ping) {
      null => (0, look.danger),
      < 200 => (4, goodColor(context)),
      < 450 => (3, look.muted),
      _ => (2, look.muted),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ping != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 1; i <= 4; i++)
                Container(
                  width: 3,
                  height: 2 + i * 2.6,
                  margin: const EdgeInsetsDirectional.only(end: 1.5),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: i <= bars ? 1 : .25),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
            ],
          ),
        const SizedBox(width: 5),
        Text(_words(ping), style: TextStyle(color: color, fontSize: 14)),
      ],
    );
  }
}
