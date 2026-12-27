// PULSO — the three decisions left in a day: eat, move, sleep. PURE.

/// Latest time to be in bed, as minutes from the midnight that starts the
/// coming morning (negative = before midnight).
///
/// [bedMin] / [wakeMin] are the sleep coach's own bedtime and wake (minutes of
/// day) and the time in bed between them is kept. An early first event only
/// ever pulls the night EARLIER: a free morning is not a reason to stay up.
({int limit, bool early})? bedLimit(
    {num? bedMin, num? wakeMin, int? firstEventMin, int prepMin = 90}) {
  if (bedMin == null || wakeMin == null) return null;
  final wake = wakeMin.round();
  final inBed = (wake - bedMin.round()) % 1440;
  if (inBed < 240 || inBed > 720) return null; // not a night; do not advise
  final must = firstEventMin == null ? wake : firstEventMin - prepMin;
  final early = must < wake;
  return (limit: (early ? must : wake) - inBed, early: early);
}

/// Minutes from the coming midnight to a clock's minute of day.
int minuteOfDay(int fromMidnight) => fromMidnight % 1440;

/// The morning tonight leads to. Until 04:00 it is still last night.
DateTime comingMorning(DateTime now) =>
    DateTime(now.year, now.month, now.day + (now.hour < 4 ? 0 : 1));

/// Different days trained since Monday. Ten minutes is the floor, so a session
/// started by mistake is not a day of training.
int trainedDays(List<Map<String, dynamic>> sessions, DateTime now) {
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final days = <int>{};
  for (final s in sessions) {
    final a = (s['start_ts'] as num?)?.toInt();
    final b = (s['end_ts'] as num?)?.toInt();
    if (a == null || b == null || b - a < 600) continue;
    final d = DateTime.fromMillisecondsSinceEpoch(a * 1000);
    if (!d.isBefore(monday) && !d.isAfter(now)) days.add(d.weekday);
  }
  return days.length;
}

enum MoveAdvice { rest, easy, train, done, unknown }

/// What today is good for. Recovery outranks the weekly count: a target is
/// never a reason to push through a day the body is asking to skip.
MoveAdvice moveAdvice(
    {num? recovery,
    required int done,
    required int goal,
    required double restBelow,
    required double easyBelow}) {
  if (recovery != null && recovery < restBelow) return MoveAdvice.rest;
  if (recovery != null && recovery < easyBelow) return MoveAdvice.easy;
  if (done >= goal) return MoveAdvice.done;
  return recovery == null ? MoveAdvice.unknown : MoveAdvice.train;
}
