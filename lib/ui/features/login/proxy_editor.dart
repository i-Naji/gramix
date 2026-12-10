import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'package:gramix/data/telegram/proxy.dart';
import 'package:gramix/data/telegram/telegram.dart';
import 'package:gramix/ui/features/login/phone_number.dart';
import 'package:gramix/ui/features/login/proxy_scanner.dart';

/// The form for one proxy.
class ProxyEditor extends StatefulWidget {
  const ProxyEditor({super.key, this.initial, this.saved = false});
  final ProxySettings? initial;

  final bool saved;

  @override
  State<ProxyEditor> createState() => _ProxyEditorState();
}

class _ProxyEditorState extends State<ProxyEditor> {
  final link = TextEditingController(),
      host = TextEditingController(),
      port = TextEditingController(),
      user = TextEditingController(),
      password = TextEditingController(),
      secret = TextEditingController();
  ProxyKind? kind;
  String? error;
  bool visible = false;
  bool importing = false;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) fill(widget.initial!);
  }

  void fill(ProxySettings proxy) {
    kind = proxy.kind;
    host.text = proxy.host;
    port.text = '${proxy.port}';
    user.text = proxy.user;
    password.text = proxy.password;
    secret.text = proxy.secret;
    link.clear();
    error = null;
    visible = false;
  }

  @override
  void dispose() {
    for (final c in [link, host, port, user, password, secret]) {
      c.dispose();
    }
    super.dispose();
  }

  void readLink(String raw) {
    try {
      final proxy = ProxySettings.parse(raw);
      setState(() => fill(proxy));
    } on Problem catch (e) {
      setState(() => error = e.message);
    }
  }

  Future<void> import(bool camera) async {
    FocusScope.of(context).unfocus();
    setState(() {
      importing = true;
      error = null;
    });
    try {
      String? text;
      if (camera) {
        text = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => const ProxyScanner()),
        );
      } else {
        final image = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        );
        if (image == null || !mounted) return;
        text = await readQrImage(image.path);
        if (text == null) {
          throw const Problem('Choose a photo with one proxy QR code.');
        }
      }
      if (mounted && text != null) readLink(text);
    } on Problem catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not read the QR code. Try another image or paste a link.',
        );
      }
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  void submit() {
    if (kind == null) {
      readLink(link.text);
      return;
    }
    try {
      final proxy = ProxySettings.validate(
        kind!,
        host.text,
        int.tryParse(port.text),
        user.text,
        password.text,
        secret.text,
      );
      Navigator.pop(context, proxy);
    } on Problem catch (e) {
      setState(() => error = e.message);
    }
  }

  Widget input(
    TextEditingController c,
    String label, {
    bool hidden = false,
    bool number = false,
    Widget? suffix,
  }) {
    return TextField(
      controller: c,
      obscureText: hidden && !visible,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      inputFormatters: number
          ? [
              // A Persian keyboard has its own digits.
              TextInputFormatter.withFunction(
                (_, now) => now.copyWith(text: latinDigits(now.text)),
              ),
              FilteringTextInputFormatter.digitsOnly,
            ]
          : null,
      onChanged: (_) {
        if (error != null) setState(() => error = null);
      },
      decoration: InputDecoration(
        labelText: label,
        suffixIcon:
            suffix ??
            (hidden
                ? IconButton(
                    tooltip: visible ? 'Hide' : 'Show',
                    icon: Icon(
                      visible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () => setState(() => visible = !visible),
                  )
                : null),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = kind != null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.saved ? 'Edit proxy' : 'Add proxy',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!editing) ...[
                const Text(
                  'Paste a Telegram link, SOCKS5 or HTTP URL, or server:port. Plain addresses use SOCKS5.',
                ),
                const SizedBox(height: 16),
                input(link, 'Proxy link', hidden: true),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final data = await Clipboard.getData(
                          Clipboard.kTextPlain,
                        );
                        if (mounted) readLink(data?.text ?? '');
                      },
                      icon: const Icon(Icons.content_paste_rounded),
                      label: const Text('Paste'),
                    ),
                    TextButton.icon(
                      onPressed: importing ? null : () => import(true),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan QR'),
                    ),
                    TextButton.icon(
                      onPressed: importing ? null : () => import(false),
                      icon: const Icon(Icons.photo_outlined),
                      label: const Text('Photo'),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  children: [
                    for (final k in ProxyKind.values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: kind == k,
                            label: Center(
                              child: FittedBox(child: Text(k.label)),
                            ),
                            onSelected: (_) => setState(() {
                              kind = k;
                              error = null;
                              visible = false;
                            }),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(flex: 2, child: input(host, 'Server')),
                    const SizedBox(width: 10),
                    Expanded(child: input(port, 'Port', number: true)),
                  ],
                ),
                const SizedBox(height: 12),
                if (kind == ProxyKind.mt)
                  input(secret, 'Secret', hidden: true)
                else ...[
                  input(user, 'Username (optional)'),
                  const SizedBox(height: 12),
                  input(password, 'Password (optional)', hidden: true),
                ],
                const SizedBox(height: 14),
                const Text(
                  'Only connect to a proxy you trust. Its operator can see your IP address.',
                ),
              ],
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: importing ? null : submit,
                child: Text(editing ? 'Save and connect' : 'Review proxy'),
              ),
              TextButton(
                onPressed: importing
                    ? null
                    : () => setState(() {
                        kind = editing ? null : ProxyKind.socks;
                        error = null;
                        visible = false;
                      }),
                child: Text(
                  editing ? 'Import another proxy' : 'Enter details manually',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
