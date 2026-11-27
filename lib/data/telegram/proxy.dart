import 'dart:convert';
import 'dart:io';

import 'package:gramix/data/telegram/request.dart';

enum ProxyKind {
  socks('SOCKS5', 'proxyTypeSocks5'),
  mt('MTProxy', 'proxyTypeMtproto'),
  http('HTTP', 'proxyTypeHttp');

  const ProxyKind(this.label, this.tdType);
  final String label, tdType;
}

class ProxySettings {
  const ProxySettings(
    this.kind,
    this.host,
    this.port, {
    this.user = '',
    this.password = '',
    this.secret = '',
  });
  final ProxyKind kind;
  final String host, user, password, secret;
  final int port;

  String get endpoint => '${host.contains(':') ? '[$host]' : host}:$port';
  Json get parameters => {
    '@type': 'proxy',
    'server': host,
    'port': port,
    'type': {
      '@type': kind.tdType,
      if (kind == ProxyKind.mt)
        'secret': secret
      else ...{
        'username': user,
        'password': password,
      },
      if (kind == ProxyKind.http) 'http_only': false,
    },
  };

  String get link => kind == ProxyKind.http
      ? 'http://${user.isEmpty && password.isEmpty ? '' : '${Uri.encodeComponent(user)}:${Uri.encodeComponent(password)}@'}$endpoint'
      : Uri(
          scheme: 'tg',
          host: kind == ProxyKind.mt ? 'proxy' : 'socks',
          queryParameters: {
            'server': host,
            'port': '$port',
            if (kind == ProxyKind.mt) 'secret': secret,
            if (user.isNotEmpty) 'user': user,
            if (password.isNotEmpty) 'pass': password,
          },
        ).toString();

  static const invalid = Problem(
    'Use a Telegram proxy link, a SOCKS5 or HTTP URL, or a host and port.',
  );
  static String _secret(String input) {
    final validHex = RegExp(
      r'^(?:(?:dd)?[a-f0-9]{32}|ee[a-f0-9]{32}(?:[a-f0-9]{2}){1,253})$',
      caseSensitive: false,
    );
    if (validHex.hasMatch(input)) return input;
    if (input.length > 360) throw invalid;
    final bytes = base64Url.decode(base64Url.normalize(input));
    final value = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    if (!validHex.hasMatch(value)) throw invalid;
    return value;
  }

  static ProxySettings parse(String text) {
    try {
      var raw = text.trim();
      if (raw.isEmpty ||
          raw.length > 4096 ||
          raw.contains(RegExp(r'[\r\n\x00]'))) {
        throw invalid;
      }
      if (RegExp(r'^(?:t\.me|telegram\.me)/').hasMatch(raw)) {
        raw = 'https://$raw';
      }
      if (!raw.contains('://')) {
        final parts = raw.split(':');
        if (parts.length == 4 && !raw.contains('@') && !raw.startsWith('[')) {
          raw =
              'socks5://${Uri.encodeComponent(parts[2])}:${Uri.encodeComponent(parts[3])}@${parts[0]}:${parts[1]}';
        } else {
          raw = 'socks5://$raw';
        }
      }
      final uri = Uri.parse(raw);
      if (uri.hasFragment ||
          uri.queryParametersAll.values.any((v) => v.length != 1)) {
        throw invalid;
      }
      final args = uri.queryParameters;
      String host, user = '', password = '', secret = '';
      int? port;
      ProxyKind kind;
      if ({'socks5', 'socks', 'http'}.contains(uri.scheme) &&
          (uri.scheme != 'http' ||
              !{'t.me', 'telegram.me'}.contains(uri.host))) {
        if (uri.hasQuery ||
            (uri.path.isNotEmpty && uri.path != '/') ||
            !RegExp(r':\d+$').hasMatch(uri.authority) &&
                !(uri.scheme == 'http' && RegExp(r':80/?$').hasMatch(raw))) {
          throw invalid;
        }
        kind = uri.scheme == 'http' ? ProxyKind.http : ProxyKind.socks;
        host = uri.host;
        port = uri.port;
        final auth = uri.userInfo.split(':');
        user = Uri.decodeComponent(auth.first);
        password = Uri.decodeComponent(auth.skip(1).join(':'));
      } else {
        if (uri.hasPort || uri.userInfo.isNotEmpty) throw invalid;
        String action;
        if (uri.scheme == 'tg' && (uri.path.isEmpty || uri.path == '/')) {
          action = uri.host;
        } else if ({'https', 'http'}.contains(uri.scheme) &&
            {'t.me', 'telegram.me'}.contains(uri.host)) {
          action = uri.pathSegments.where((s) => s.isNotEmpty).single;
        } else {
          throw invalid;
        }
        kind = switch (action) {
          'proxy' => ProxyKind.mt,
          'socks' => ProxyKind.socks,
          _ => throw invalid,
        };
        host = args['server'] ?? '';
        port = int.tryParse(args['port'] ?? '');
        if (kind == ProxyKind.mt) {
          secret = (args['secret'] ?? '').replaceAll(' ', '+');
        } else {
          user = args['user'] ?? '';
          password = args['pass'] ?? '';
        }
      }
      return validate(kind, host, port, user, password, secret);
    } catch (_) {
      throw invalid;
    }
  }

  static ProxySettings validate(
    ProxyKind kind,
    String host,
    int? port,
    String user,
    String password,
    String secret,
  ) {
    host = host.trim();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty ||
        host.length > 253 ||
        (InternetAddress.tryParse(host) == null &&
            (host
                    .split('.')
                    .any(
                      (label) => !RegExp(
                        r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$',
                      ).hasMatch(label),
                    ) ||
                RegExp(r'^[\d.]+$').hasMatch(host)))) {
      throw const Problem('Enter a valid server name or IP address.');
    }
    if (port == null || port < 1 || port > 65535) {
      throw const Problem('Enter a port between 1 and 65535.');
    }
    if (kind == ProxyKind.mt) {
      try {
        return ProxySettings(kind, host, port, secret: _secret(secret.trim()));
      } catch (_) {
        throw const Problem(
          'Check the MTProxy secret. Use hexadecimal or Base64.',
        );
      }
    }
    if (user.contains('\x00') ||
        password.contains('\x00') ||
        utf8.encode(user).length > 255 ||
        utf8.encode(password).length > 255) {
      throw const Problem('Check the proxy username and password.');
    }
    return ProxySettings(kind, host, port, user: user, password: password);
  }
}
