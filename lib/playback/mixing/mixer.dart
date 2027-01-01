import 'dart:async';
import 'dart:math';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:gramix/playback/mixing/bytes.dart';
import 'package:gramix/playback/mixing/change.dart';
import 'package:gramix/playback/mixing/deck_bus.dart';
import 'package:gramix/playback/mixing/track.dart';

final _soloud = SoLoud.instance;
Duration _sec(double s) => Duration(microseconds: (max(0, s) * 1e6).round());

/// A song for the mixer.
class Cue {
  Cue(this.open);

  /// Gives the song ready to play from a second on. Null if it was stopped.
  final Future<Track?> Function(double from, Stop stop) open;

  /// The volume that makes it as loud as the other songs. A song that plays
  /// already gets there slowly.
  double gain = 1;
}

/// One playing song, and where it is at any time.
class Voice {
  Voice(
    this.cue,
    this.track,
    this.handle,
    this.bus,
    double at,
    double place, {
    double speed = 1,
    this.from = 0,
    this.into = 0,
  }) : gain = cue.gain {
    _parts.add((at, place, speed, speed, 0));
  }
  final Cue cue;
  final Track track;
  final SoundHandle handle;
  final int bus;

  /// The part of its volume that it has.
  double gain;

  /// Where the song began, and until where the one before it was heard.
  double from, into;

  /// It is past the place where the change would begin, so the next song
  /// only follows.
  bool alone = false;

  /// It stood still in the middle of a change.
  bool moved = false;

  /// It stands still until more of it arrives.
  bool waiting = false;

  // Time, place, speed before, speed after, and how long that takes.
  final List<(double, double, double, double, double)> _parts = [];

  void ramp(double at, double to, double over) {
    final p = _parts.last;
    _parts.add((at, place(at), p.$4, to, over));
  }

  void shift(double by) {
    for (final (i, p) in _parts.indexed) {
      _parts[i] = (p.$1, p.$2 + by, p.$3, p.$4, p.$5);
    }
  }

  void reset(double at, double place, {double speed = 1}) => _parts
    ..clear()
    ..add((at, place, speed, speed, 0));

  double place(double t) {
    final (at, place, v, w, over) = _parts.lastWhere(
      (p) => p.$1 <= t,
      orElse: () => _parts.first,
    );
    final d = t - at;
    if (over <= 0) return place + d * w;
    if (d >= over) return place + over * (v + w) / 2 + (d - over) * w;
    return place + d * v + d * d * (w - v) / (2 * over);
  }

  /// The speed at [t], the one it changes to, and how long that still takes.
  /// Null while the speed stays.
  (double, double, double)? ramping(double t) {
    final (at, _, v, w, over) = _parts.lastWhere(
      (p) => p.$1 <= t,
      orElse: () => _parts.first,
    );
    final left = at + over - t;
    if (over <= 0 || left <= 0) return null;
    return (v + (w - v) * (t - at) / over, w, left);
  }

  /// When the song gets to [to], at the speed it ends up with. Never if it
  /// stands still.
  double when(double to) {
    final (at, start, v, w, over) = _parts.last;
    if (w == 0) return double.infinity;
    return at + over + (to - start - over * (v + w) / 2) / w;
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Two decks in one mixer. Times inside are deck times: the audio clock
/// without the pauses.
class Mixer {
  Mixer({
    required this.next,
    required this.plan,
    this.onNext,
    this.onEnd,
    this.onWaiting,
  });

  /// The song that follows. Null after the last one.
  final Cue? Function() next;
  final Change Function(Voice now, Cue next) plan;

  /// The song before is gone, and this one is the current one.
  final void Function(Cue cue)? onNext;

  /// The song ended and nothing could follow it.
  final void Function()? onEnd;

  /// The current song waits for more data, or goes on.
  final void Function(bool on)? onWaiting;

  static Future<void>? _opening;

  /// The bus of each deck. They live as long as the app.
  static late final List<DeckBus> _bus;

  static Future<void> _ready() => _opening ??= () async {
    try {
      await _soloud.init(lowLatency: false);
      _bus = [DeckBus('a'), DeckBus('b')];
      for (final b in _bus) {
        _soloud.setPause(b.handle, true);
      }
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }();

  final Set<Track> _open = {};
  Voice? _on;
  Voice? get on => _on;

  /// Two songs sound, or the last echo of the first one.
  bool get changing => _changing;
  bool _changing = false;

  /// The next song is being opened. Jumps are still possible.
  bool get preparing => _preparing;
  bool _preparing = false;

  /// A new song is being opened from the start.
  bool _loading = false;

  /// Jumps that wait for their place. No change may begin meanwhile.
  int _jumps = 0;
  bool _ended = false;

  /// The song that comes with the change that runs or is prepared.
  Cue? _coming;

  /// A next song that can't be mixed. The current one ends without it.
  Cue? _skip;

  Future<void> setVolume(double volume) async {
    if (_opening == null) return;
    await _opening;
    _soloud.setGlobalVolume(volume);
  }

  int changes = 0;

  /// Why something was not mixed as planned, for tests.
  final notes = <String>[];

  Stop _stop = Stop();
  Change? _current;
  int _run = 0;
  double _shift = 0;
  double? _paused = 0;
  Timer? _tick;
  Future<void> _last = Future.value();

  static double get clock => _soloud.getEngineTime().inMicroseconds / 1e6;
  bool get paused => _paused != null;
  double get _offset => _shift + (_paused == null ? 0 : clock - _paused!);
  double get time => (_paused ?? clock) - _shift;
  double get place => _on?.place(time) ?? 0;

  /// The change that runs, or the one that is planned.
  Change? get change {
    if (_current != null) return _current;
    final v = _on, s = next();
    return v == null || s == null || s == _skip ? null : _wanted(v, s);
  }

  /// One command after the other.
  Future<void> _do(Future<void> Function() f) =>
      _last = _last.catchError((Object _) {}).then((_) => f());

  Future<Track> _load(Cue cue, double from, int run) async {
    if (run != _run) throw const _Cancelled();
    final track = await cue.open(from, _stop);
    if (track == null) throw const _Cancelled();
    if (run != _run) {
      await track.close();
      throw const _Cancelled();
    }
    _open.add(track);
    return track;
  }

  Future<void> _close(Track track) async {
    track
      ..onMoved = null
      ..onWaiting = null;
    if (_open.remove(track)) await track.close();
  }

  /// Every command that ends the current one goes through here.
  int _begin() {
    _stop.on = true;
    _stop = Stop();
    return ++_run;
  }

  /// The player takes 3 dB off a centred sound.
  static const _full = sqrt2;

  Voice _start(
    Cue cue,
    Track track,
    int bus,
    double at,
    double from, {
    double speed = 1,
    double? begin,
    double into = 0,
  }) {
    // The stretcher begins with 60 ms at normal speed.
    final stretched = (speed - 1).abs() > 1e-4;
    final head = stretched ? 0.06 * (1 - speed) : 0.0;
    final volume = _full * cue.gain;
    final h = paused
        ? _soloud.play(track.source, busId: _bus[bus].bus.busId, volume: volume)
        : _soloud.playScheduled(
            track.source,
            _sec(at + _offset),
            busId: _bus[bus].bus.busId,
            volume: volume,
            scale: speed,
            preservePitch: stretched ? PreservePitchMode.music : null,
          );
    final skip = from - track.begins - head;
    if (skip > 0) _soloud.seek(h, _sec(skip)).ignore();
    _soloud.setProtectVoice(h, true);
    final v = Voice(
      cue,
      track,
      h,
      bus,
      paused ? time : at,
      from,
      speed: speed,
      from: begin ?? 0,
      into: into,
    );
    track
      ..onMoved = v.shift
      ..onWaiting = (on) => _waits(v, on);
    return v;
  }

  void _waits(Voice v, bool on) {
    v.waiting = on;
    if (_changing) v.moved = true;
    // Until the song before is gone, the change goes on.
    if (v != _on || _current != null) return;
    on ? v.reset(time, v.place(time), speed: 0) : _anchor(v);
    onWaiting?.call(on);
  }

  void _curves(int bus, Curves c) {
    _bus[bus].set(c.later(_offset));
    // Kept without the pauses, for the next resume.
    _bus[bus].curves = c;
  }

  /// Takes over the place that the player tells. Only after a jump or a pause
  /// for more data: before that it also counts the silence before the start.
  void _anchor(Voice v) {
    if (!_soloud.getIsValidVoiceHandle(v.handle)) return;
    for (var i = 0; i < 20; i++) {
      final before = clock;
      // Both numbers have to come from the same moment.
      final at =
          v.track.begins + _soloud.getPosition(v.handle).inMicroseconds / 1e6;
      if (clock == before) {
        return v.reset((_paused ?? before) - _shift, at);
      }
    }
  }

  /// Plays another song. The current one goes on until that is ready. False
  /// if another command came first.
  Future<bool> play(Cue cue, {double from = 0}) async {
    final run = _begin();
    _loading = true;
    try {
      await _ready();
      final track = await _load(cue, from, run);
      await _do(() async {
        if (run != _run) {
          await _close(track);
          throw const _Cancelled();
        }
        await _clear(but: track);
        _curves(0, Curves());
        _curves(1, Curves());
        final v = _on = _start(cue, track, 0, time + 0.1, from);
        _check(v, from);
        _tick = Timer.periodic(
          const Duration(milliseconds: 200),
          (_) => _watch(),
        );
      });
      return true;
    } on _Cancelled {
      return false;
    } finally {
      if (run == _run) _loading = false;
    }
  }

  /// Whether the change can still come after a jump to [place].
  void _check(Voice v, double place) {
    _ended = false;
    _skip = null;
    v.alone = false;
    final c = change;
    v.alone = c != null && place > c.from - 1.5;
  }

  Future<void> _clear({Track? but}) async {
    _tick?.cancel();
    _on = null;
    _changing = _preparing = _ended = false;
    _current = null;
    _coming = _skip = null;
    // Not all sources of the player: that would stop the buses too.
    for (final t in _open.toList()) {
      if (t != but) await _close(t);
    }
  }

  Future<void> stop() {
    _begin();
    _loading = false;
    return _do(() async {
      await _clear();
      if (!paused && _opening != null) _hold();
    });
  }

  /// Ends a change halfway: the current song goes on alone.
  Future<void> _settle() async {
    final v = _on;
    if (v == null) return;
    for (final t in _open.toList()) {
      if (t != v.track) await _close(t);
    }
    if (_changing) {
      _curves(v.bus, _bus[v.bus].curves.released(time));
      _curves(1 - v.bus, Curves());
      if (_soloud.getIsValidVoiceHandle(v.handle)) {
        _soloud
          ..setRelativePlaySpeed(v.handle, 1)
          ..setPreservePitch(v.handle, null);
      }
      v.reset(time, v.place(time));
    }
    _changing = _preparing = false;
    _current = null;
    _coming = null;
  }

  /// This song is no longer the next one.
  Future<void> drop(Cue cue) async {
    if (_skip == cue) _skip = null;
    if (_coming != cue) return;
    _begin();
    await _do(_settle);
  }

  void _watch() {
    final v = _on;
    if (v == null || _changing || _loading || _jumps > 0 || paused) return;
    if (!_soloud.getIsValidVoiceHandle(v.handle) ||
        v.track.covered == double.infinity &&
            v.place(time) > v.track.seconds + 0.3) {
      if (_ended) return;
      _ended = true;
      return onEnd?.call();
    }
    if (_preparing) return;
    if (v.gain != v.cue.gain) {
      v.gain = v.cue.gain;
      _soloud.fadeVolume(v.handle, _full * v.gain, const Duration(seconds: 6));
    }
    final s = next();
    if (s == null || s == _skip) return;
    // The end is only a guess until all of it is here.
    if (!v.track.exact && v.track.covered.isFinite) return;
    // Early, as the next song may still have to arrive.
    if (v.when(_wanted(v, s).from) - time < 20) unawaited(_change(s, _run));
  }

  Change _wanted(Voice v, Cue s) =>
      v.alone ? Change.join(v.track.seconds) : plan(v, s);

  Future<void> _until(double t, int run) async {
    var seen = clock;
    final still = Stopwatch()..start();
    while (true) {
      if (run != _run) throw const _Cancelled();
      final left = t - time;
      if (!paused && left <= 0) return;
      if (clock != seen || paused) {
        seen = clock;
        still.reset();
      } else if (still.elapsedMilliseconds > 5000) {
        throw StateError('the audio clock stands still');
      }
      await Future<void>.delayed(
        Duration(milliseconds: paused || left > 0.15 ? 50 : 4),
      );
    }
  }

  /// Picks what can be done with what has arrived, and when it begins. Null
  /// if the next song did not come in time.
  Future<(Change, double)?> _choose(Track b, Cue cue, int run) async {
    for (var level = 0; ;) {
      if (run != _run) throw const _Cancelled();
      // A jump puts another voice in its place, so ask for it each time.
      final v = _on!, a = v.track;
      final wanted = _wanted(v, cue);
      final c = switch (level) {
        0 => wanted,
        1 => Change.fade(a.seconds, start: wanted.start),
        _ => Change.join(a.seconds, start: wanted.start),
      };
      final t = v.when(c.from), left = t - time;
      if (left < 0.9 && !paused) {
        if (left > 0.2 &&
            (!c.strict || a.exact && b.exact) &&
            a.covered >= min(c.needA, a.seconds - 0.3) &&
            b.covered >= c.needB) {
          return (c, t);
        }
        if (level < 2) {
          notes.add('${c.kind.name} not possible');
          level++;
          continue;
        }
        if (left <= 0.2) return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  Future<void> _change(Cue s, int run) async {
    _preparing = true;
    _coming = s;
    Voice? b;
    try {
      final track = await _load(s, _wanted(_on!, s).start, run);
      final chosen = await _choose(track, s, run);
      if (chosen == null) {
        _skip = s;
        return await _settle();
      }
      final (c, t) = chosen;
      final a = _on!;
      _changing = true;
      _current = c;
      final other = 1 - a.bus;
      final (ca, cb) = c.curves(t);
      _curves(other, cb);
      _curves(a.bus, ca);
      final done = t + c.ease + c.length;
      b = _start(
        s,
        track,
        other,
        t + c.join,
        c.start,
        speed: c.rb,
        begin: c.start,
        into: c.kind == ChangeKind.join ? 0 : c.into,
      );
      if (c.ease > 0) {
        _soloud.setPreservePitch(a.handle, PreservePitchMode.music);
        // A new speed is heard about 70 ms later.
        await _until(t - 0.07, run);
        _soloud.fadeRelativePlaySpeed(a.handle, c.ra, _sec(c.ease));
        a.ramp(t, c.ra, c.ease);
      }
      await _until(done, run);
      _on = b;
      _coming = null;
      _current = null;
      _skip = null;
      changes++;
      onNext?.call(s);
      if ((c.rb - 1).abs() > 1e-4) {
        _soloud.fadeRelativePlaySpeed(b.handle, 1, _sec(8 * c.bar));
        b.ramp(done + 0.07, 1, 8 * c.bar);
        if (b.waiting) _waits(b, true);
        await _until(done + 8 * c.bar + 0.4, run);
        _soloud.setPreservePitch(b.handle, null);
      } else {
        if (b.waiting) _waits(b, true);
        // The echo rings on. Without one a short song may end soon.
        await _until(done + (c.kind == ChangeKind.join ? 0.1 : 2.5), run);
      }
      _curves(other, Curves());
      await _close(a.track);
      if (b.moved && !b.waiting) _anchor(b);
      _changing = _preparing = false;
    } on _Cancelled {
      // Another command cleans up.
    } catch (e) {
      if (run != _run) return;
      // The current song goes on, and tells when it is over.
      notes.add('$e');
      _skip = s;
      await _settle();
    }
  }

  void _hold() {
    if (paused) return;
    // Without a running sound the phone's audio is let go.
    for (final b in _bus) {
      _soloud.setPause(b.handle, true);
    }
    _paused = clock;
  }

  Future<void> pause() => _do(() async {
    if (_opening != null) _hold();
  });

  Future<void> resume() => _do(() async {
    await _ready();
    if (!paused) return;
    _shift += clock - _paused!;
    _paused = null;
    final v = _on;
    // The speed went on changing meanwhile. It is heard 70 ms later.
    if (v != null && _soloud.getIsValidVoiceHandle(v.handle)) {
      if (v.ramping(time + 0.07) case (final now, final to, final left)) {
        _soloud
          ..setRelativePlaySpeed(v.handle, now)
          ..fadeRelativePlaySpeed(v.handle, to, _sec(left));
      }
    }
    for (var i = 0; i < 2; i++) {
      _curves(i, _bus[i].curves);
      _soloud.setPause(_bus[i].handle, false);
    }
  });

  /// Goes to [to]. A song that still arrives goes on until the new place is
  /// ready. A change that runs is ended. False if another command came first.
  Future<bool> seek(double to) async {
    if (_on == null) return false;
    final run = _begin();
    var ok = false;
    _jumps++;
    try {
      await _do(_settle);
      final v = _on;
      if (v == null || run != _run) return false;
      final fresh = v.track.at(to, _stop), track = await fresh;
      if (fresh != null && track == null) return false;
      await _do(() async {
        if (run != _run || _on != v) return await track?.close();
        if (track != null || !_soloud.getIsValidVoiceHandle(v.handle)) {
          final t = track ?? v.track;
          _open.add(t);
          _on = _start(
            v.cue,
            t,
            v.bus,
            time + 0.1,
            to,
            begin: v.from,
            into: v.into,
          );
          if (track != null) {
            if (!paused) {
              _soloud.fadeVolume(v.handle, 0, const Duration(milliseconds: 90));
              await Future<void>.delayed(const Duration(milliseconds: 110));
            }
            await _close(v.track);
          }
        } else if (paused) {
          await _soloud.seek(v.handle, _sec(to));
          v.reset(time, to);
        } else {
          v.reset(time, to);
          await _soloud.seek(
            v.handle,
            _sec(to),
            fade: const Duration(milliseconds: 15),
          );
          await Future<void>.delayed(const Duration(milliseconds: 120));
          if (!paused) _anchor(v);
        }
        final now = _on!;
        if (to < now.from) now.from = now.into = 0;
        _check(now, to);
        ok = true;
      });
    } on _Cancelled {
      return false;
    } finally {
      _jumps--;
    }
    return ok;
  }
}
