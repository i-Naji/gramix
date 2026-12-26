final _name = RegExp(r'^[A-Za-z]\w{3,}$');
final _number = RegExp(r'^\d+$');

/// Paths of t.me that are not usernames.
const _taken = {
  'addemoji', 'addlist', 'addstickers', 'addstyle', 'addtheme', 'auction', //
  'auth', 'boost', 'call', 'confirmphone', 'contact', 'giftcode', 'invoice',
  'joinchat', 'login', 'newbot', 'oauth', 'proxy', 'setlanguage', 'share',
  'socks',
};

/// The tg:// form of a t.me link, or null.
Uri? appLink(Uri link) {
  if (!link.isScheme('https') && !link.isScheme('http')) return null;
  if (!const {'t.me', 'telegram.me', 'telegram.dog'}.contains(link.host)) {
    return null;
  }
  Uri app(String what, Map<String, String> more) => Uri(
    scheme: 'tg',
    host: what,
    queryParameters: {...link.queryParameters, ...more},
  );
  bool name(String part) =>
      _name.hasMatch(part) && !_taken.contains(part.toLowerCase());
  final parts = [
    for (final part in link.pathSegments)
      if (part.isNotEmpty) part,
  ];
  // In a group with topics the topic id comes first.
  return switch (parts) {
    ['joinchat', final code] => app('join', {'invite': code}),
    [final code] when code.length > 1 && code.startsWith('+') => app('join', {
      'invite': code.substring(1),
    }),
    ['c', final chat, ...final post]
        when _number.hasMatch(chat) && _isPost(post) =>
      app('privatepost', {'channel': chat, ..._post(post)}),
    [final chat, ...final post]
        when name(chat) && (post.isEmpty || _isPost(post)) =>
      app('resolve', {'domain': chat, ..._post(post)}),
    _ => null,
  };
}

bool _isPost(List<String> parts) =>
    parts.isNotEmpty && parts.length < 3 && parts.every(_number.hasMatch);

Map<String, String> _post(List<String> parts) => {
  if (parts.length == 2) 'thread': parts.first,
  if (parts.isNotEmpty) 'post': parts.last,
};
