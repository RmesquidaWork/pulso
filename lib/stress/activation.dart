// PULSO — body activation, minute by minute.
//
// WHAT IT IS. How far this minute's heart rate sits above, and its beat-to-beat
// variability below, what is usual FOR THIS PERSON at this level of movement
// and time of day. It is arousal, not emotion: coffee, heat, a fever and good
// news all raise it. Upstream refuses an all-day stress score (see the note on
// `_daytimeHrv` in derivation_engine.dart); Pulso departs from that knowingly,
// so there is no 0-100 number and a minute without good input says so.
//
// Reads the curves the derivation already stored, so it writes nothing and
// needs no recompute. PURE: no I/O, no Flutter.
//
// Weights and thresholds are starting points of ours, not published values.
import 'dart:math' as math;

enum BodyState { calm, active, high, effort, recovery, moving, sleep, noData }

/// Learning needs this many prior days before anything is scored, and treats
/// the baseline as settled at [kBaselineDays].
const int kMinBaselineDays = 3;
const int kBaselineDays = 14;

const int _minDayMinutes = 120; // usable minutes for a day to count
const int _minBin = 60; // minutes behind any expected value
const double _movingFrom = .25; // share of seconds with a posture change
const double _effortBpm = 45; // above expected: exertion nobody logged
const int _recoveryMin = 30;

/// One day's stored curves on a per-minute axis. Built from `getDayTimeline`.
class DayTrace {
  DayTrace._(this.start, this.hr, this.lnRmssd, this.move, this.fixed);

  final int start; // epoch seconds, local midnight
  final List<double?> hr, lnRmssd, move;

  /// Minutes whose state is known without scoring (sleep, a saved workout and
  /// the half hour after it).
  final List<BodyState?> fixed;

  int get length => hr.length;

  static DayTrace? from(Map<String, dynamic> t) {
    final start = (t['day_start'] as num?)?.toInt();
    if (start == null) return null;
    // 25 h: the longest local day there is.
    final hr = List<double?>.filled(1500, null);
    final ln = List<double?>.filled(1500, null);
    final mv = List<double?>.filled(1500, null);
    final fixed = List<BodyState?>.filled(1500, null);

    void put(Object? curve, List<double?> out, int span, double? Function(double) f) {
      if (curve is! List) return;
      for (final e in curve) {
        if (e is! Map || e['t'] is! num || e['v'] is! num) continue;
        final i = ((e['t'] as num).toInt() - start) ~/ 60;
        final v = f((e['v'] as num).toDouble());
        if (v == null) continue;
        for (var k = math.max(0, i); k < i + span && k < out.length; k++) {
          out[k] = v;
        }
      }
    }

    put(t['hr'], hr, 1, (v) => v > 0 ? v : null);
    // Emitted a little over a minute apart, so a reading also covers the next.
    put(t['hrv'], ln, 2, (v) => v > 0 ? math.log(v) : null);
    put(t['activity'], mv, 5, (v) => v);

    void mark(Object? from, Object? to, BodyState s) {
      if (from is! num || to is! num) return;
      final a = math.max(0, (from.toInt() - start) ~/ 60);
      final b = math.min(1500, ((to.toInt() - start) / 60).ceil());
      for (var i = a; i < b; i++) {
        fixed[i] = s;
      }
    }

    final sessions = [for (final s in (t['sessions'] as List?) ?? const []) if (s is Map) s];
    for (final s in sessions) {
      final end = s['end_ts'];
      if (end is num) mark(end, end + _recoveryMin * 60, BodyState.recovery);
    }
    for (final s in sessions) {
      mark(s['start_ts'], s['end_ts'], BodyState.effort);
    }
    for (final s in (t['sleep'] as List?) ?? const []) {
      if (s is Map) mark(s['onset_ts'], s['wake_ts'], BodyState.sleep);
    }
    for (final s in (t['naps'] as List?) ?? const []) {
      if (s is Map) mark(s['start'], s['end'], BodyState.sleep);
    }
    final last = hr.lastIndexWhere((v) => v != null);
    if (last < 0) return null;
    final n = last + 1;
    return DayTrace._(start, hr.sublist(0, n), ln.sublist(0, n),
        mv.sublist(0, n), fixed.sublist(0, n));
  }

  /// Movement now or just before: the heart lags the wrist.
  double? moveAt(int i) {
    final now = move[i];
    if (now == null) return null; // no accelerometer is not stillness
    final a = i >= 5 ? move[i - 5] ?? 0.0 : 0.0;
    final b = i >= 10 ? move[i - 10] ?? 0.0 : 0.0;
    return math.max(now, math.max(.5 * a, .25 * b));
  }

  /// 0 still, 1 light, 2 moderate; null when unknown or moving too much.
  int? binAt(int i) {
    final m = moveAt(i);
    if (m == null || m >= _movingFrom) return null;
    return m < .03 ? 0 : (m < .10 ? 1 : 2);
  }

  /// Four-hour block of the local day.
  int blockAt(int i) =>
      DateTime.fromMillisecondsSinceEpoch((start + i * 60) * 1000).hour ~/ 4;

  bool usable(int i) => fixed[i] == null && hr[i] != null && binAt(i) != null;

  int get usableMinutes {
    var n = 0;
    for (var i = 0; i < length; i++) {
      if (usable(i)) n++;
    }
    return n;
  }
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Robust spread (scaled median absolute deviation), floored so an unusually
/// even history cannot turn ordinary minutes into alarms.
double _spread(List<double> residuals, double floor) =>
    math.max(floor, 1.4826 * _median([for (final r in residuals) r.abs()]));

/// What is usual for this person, learned from the days before.
class ActivationBaseline {
  ActivationBaseline._(this.days, this._hr, this._block, this._sdHr, this._ln, this._sdLn);

  final int days;
  final Map<int, double> _hr; // movement bin -> bpm
  final Map<int, double> _block; // time of day -> bpm offset
  final double _sdHr;
  final double? _ln, _sdLn; // still minutes only

  static int usableDays(Iterable<DayTrace> days) =>
      days.where((d) => d.usableMinutes >= _minDayMinutes).length;

  static ActivationBaseline? learn(Iterable<DayTrace> history) {
    final days = [
      for (final d in history) if (d.usableMinutes >= _minDayMinutes) d
    ];
    if (days.length < kMinBaselineDays) return null;
    final byBin = <int, List<double>>{};
    final ln = <double>[];
    for (final d in days) {
      for (var i = 0; i < d.length; i++) {
        if (!d.usable(i)) continue;
        final b = d.binAt(i)!;
        (byBin[b] ??= []).add(d.hr[i]!);
        if (b == 0 && d.lnRmssd[i] != null) ln.add(d.lnRmssd[i]!);
      }
    }
    final hr = {
      for (final e in byBin.entries)
        if (e.value.length >= _minBin) e.key: _median(e.value)
    };
    if (hr.isEmpty) return null;
    final byBlock = <int, List<double>>{};
    for (final d in days) {
      for (var i = 0; i < d.length; i++) {
        final m = d.usable(i) ? hr[d.binAt(i)] : null;
        if (m != null) (byBlock[d.blockAt(i)] ??= []).add(d.hr[i]! - m);
      }
    }
    final block = {
      for (final e in byBlock.entries)
        if (e.value.length >= _minBin) e.key: _median(e.value)
    };
    final res = [
      for (final e in byBlock.entries)
        for (final r in e.value) r - (block[e.key] ?? 0)
    ];
    final enough = ln.length >= _minBin;
    final mLn = enough ? _median(ln) : null;
    return ActivationBaseline._(days.length, hr, block, _spread(res, 4), mLn,
        enough ? _spread([for (final v in ln) v - mLn!], .15) : null);
  }

  double? expectedHr(DayTrace d, int i) {
    final m = hr0(d.binAt(i));
    return m == null ? null : m + (_block[d.blockAt(i)] ?? 0);
  }

  double? hr0(int? bin) => bin == null ? null : _hr[bin];

  /// Activation in units of this person's own usual variation; 0 is ordinary.
  double? score(DayTrace d, int i) {
    final e = expectedHr(d, i), hr = d.hr[i];
    if (e == null || hr == null) return null;
    final zHr = ((hr - e) / _sdHr).clamp(-4.0, 4.0);
    final ln = d.lnRmssd[i], m = _ln, sd = _sdLn;
    // Beat timing at the wrist only holds up while still.
    if (d.binAt(i) != 0 || ln == null || m == null || sd == null) return zHr;
    return .6 * zHr + .4 * ((m - ln) / sd).clamp(-4.0, 4.0);
  }
}

class ActivationBlock {
  const ActivationBlock(this.state, this.from, this.to);
  final BodyState state;
  final int from, to; // epoch seconds, [from, to)
  int get minutes => (to - from) ~/ 60;
}

class DayActivation {
  DayActivation(this.start, this.score, this.state);
  final int start;
  final List<double?> score;
  final List<BodyState> state;

  int minutesOf(BodyState s) => state.where((e) => e == s).length;

  static DayActivation of(DayTrace d, ActivationBaseline base) {
    final n = d.length;
    final st = List<BodyState>.filled(n, BodyState.noData);
    final raw = List<double?>.filled(n, null);
    final hard = List<bool>.filled(n, false);
    for (var i = 0; i < n; i++) {
      final f = d.fixed[i];
      if (f != null) {
        st[i] = f;
        continue;
      }
      final m = d.moveAt(i);
      if (d.hr[i] == null || m == null) continue;
      if (m >= _movingFrom) {
        st[i] = BodyState.moving;
        continue;
      }
      final e = base.expectedHr(d, i);
      if (e == null) continue;
      hard[i] = d.hr[i]! >= e + _effortBpm;
      raw[i] = base.score(d, i);
    }
    // Exertion the wrist did not show (a bike, weights): five minutes of it is
    // effort, and what follows is the body coming down, not stress.
    _runs(n, (i) => hard[i], (i) => d.fixed[i] == null, 5, (a, b) {
      for (var i = a; i <= b; i++) {
        st[i] = BodyState.effort;
      }
      for (var i = b + 1; i < n && i <= b + _recoveryMin; i++) {
        if (d.fixed[i] == null && !hard[i]) st[i] = BodyState.recovery;
      }
    });

    final s = List<double?>.filled(n, null);
    for (var i = 0; i < n; i++) {
      if (st[i] != BodyState.noData || raw[i] == null) continue;
      final w = [
        for (var k = math.max(0, i - 2); k <= math.min(n - 1, i + 2); k++) ?raw[k]
      ];
      if (w.length >= 3) s[i] = _median(w);
    }
    for (var i = 0; i < n; i++) {
      if (s[i] != null) st[i] = BodyState.calm;
    }
    bool open(int i) => st[i].index <= BodyState.high.index || st[i] == BodyState.noData;
    for (final (from, len, to) in [
      (1.0, 5, BodyState.active),
      (2.0, 10, BodyState.high)
    ]) {
      _runs(n, (i) => (s[i] ?? -9) >= from, open, len, (a, b) {
        for (var i = a; i <= b; i++) {
          st[i] = to;
        }
      });
    }
    return DayActivation(d.start, s, st);
  }

  /// Runs where [hit] holds, bridging gaps of up to two [open] minutes.
  static void _runs(int n, bool Function(int) hit, bool Function(int) open,
      int minLen, void Function(int first, int last) found) {
    var i = 0;
    while (i < n) {
      if (!hit(i)) {
        i++;
        continue;
      }
      var last = i;
      for (var k = i + 1; k < n && k - last <= 3 && open(k); k++) {
        if (hit(k)) last = k;
      }
      if (last - i + 1 >= minLen) found(i, last);
      i = last + 1;
    }
  }

  /// The day in order. Anything of five minutes or less that is not itself a level
  /// joins the stretch before it, so the list reads as a day, not as noise.
  List<ActivationBlock> get blocks {
    final out = <ActivationBlock>[];
    void add(BodyState s, int a, int b) {
      if (out.isNotEmpty &&
          (out.last.state == s ||
              (b - a <= 5 && s != BodyState.active && s != BodyState.high))) {
        out[out.length - 1] =
            ActivationBlock(out.last.state, out.last.from, start + b * 60);
      } else {
        out.add(ActivationBlock(s, start + a * 60, start + b * 60));
      }
    }

    var a = 0;
    for (var i = 1; i <= state.length; i++) {
      if (i == state.length || state[i] != state[a]) {
        add(state[a], a, i);
        a = i;
      }
    }
    return out;
  }
}
