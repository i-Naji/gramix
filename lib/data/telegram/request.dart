typedef Json = Map<String, dynamic>;
typedef Invoke = Future<Json> Function(Json);

class Problem implements Exception {
  const Problem(this.message);
  final String message;
  @override
  String toString() => message;
}

String howLong(Duration time) {
  final (count, unit) = switch (time) {
    > const Duration(days: 2) => ((time.inHours / 24).ceil(), 'day'),
    > const Duration(minutes: 90) => ((time.inMinutes / 60).ceil(), 'hour'),
    > const Duration(seconds: 90) => ((time.inSeconds / 60).ceil(), 'minute'),
    _ => (time.inSeconds, 'second'),
  };
  return '$count $unit${count == 1 ? '' : 's'}';
}

class FloodWait extends Problem {
  FloodWait(this.wait)
    : super('Too many attempts. Please wait ${howLong(wait)}.');
  final Duration wait;
}

class NoConnection extends Problem {
  const NoConnection(super.message);
}

class Unreachable extends Problem {
  const Unreachable()
    : super('Telegram can\'t be reached. Check your internet, or add a proxy.');
}

class NotFound extends Problem {
  const NotFound() : super('This is no longer on Telegram.');
}

/// The key on this phone doesn't open the files of the account.
class WrongKey extends Problem {
  const WrongKey()
    : super(
        'The saved login can\'t be opened. Sign out in the settings, then sign in again.',
      );
}

class SongGone extends Problem {
  const SongGone() : super('This song is no longer on Telegram.');
}

final _wait = RegExp(r'(?:^FLOOD_WAIT_|retry after )(\d+)$');

Future<Json> checked(Invoke invoke, Json args) async {
  // Just less than [pingRoute] waits, or all is closed before it is noted.
  final limit = args['@type'] == 'pingProxy'
      ? const Duration(milliseconds: 15900)
      : const Duration(seconds: 35);
  final response = await invoke(args).timeout(limit);
  if (response['@type'] == 'error') {
    // TDLib errors can include the input, so only known codes are shown.
    if (args['@type'] == 'pingProxy' || args['@type'] == 'addProxy') {
      throw const Problem(
        'Proxy unavailable. Check the link or try a different proxy.',
      );
    }
    if (response['code'] == 404) throw const NotFound();
    if (response['code'] == 401 && args['@type'] == 'setTdlibParameters') {
      throw const WrongKey();
    }
    final reason = response['message'].toString();
    final wait = _wait.firstMatch(reason);
    if (wait != null) throw FloodWait(Duration(seconds: int.parse(wait[1]!)));
    throw Problem(switch (reason) {
      'PHONE_NUMBER_INVALID' => 'Check the number and country code.',
      'PHONE_NUMBER_BANNED' => 'Telegram has restricted this phone number.',
      'PHONE_CODE_INVALID' ||
      'EMAIL_CODE_INVALID' ||
      'CODE_INVALID' => 'That code is incorrect. Try again.',
      'PHONE_CODE_EXPIRED' ||
      'EMAIL_CODE_EXPIRED' => 'That code expired. Request a new one.',
      'PASSWORD_HASH_INVALID' => 'Incorrect password. Try again.',
      'API_ID_INVALID' =>
        'Telegram did not accept the API ID and hash of this app.',
      'VERIFICATION_FAILED' =>
        'Telegram won\'t send a code to this build. Log in with QR code instead.',
      'PHONE_NUMBER_FLOOD' || 'PHONE_PASSWORD_FLOOD' =>
        'Too many attempts with this number. Please wait before you try again.',
      'EMAIL_INVALID' => 'Check your email address.',
      'PREMIUM_ACCOUNT_REQUIRED' => 'Telegram keeps this for Premium accounts.',
      _ => 'Telegram could not complete the request. Please try again.',
    });
  }
  return response;
}
