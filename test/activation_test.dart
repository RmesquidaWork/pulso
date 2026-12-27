// The activation calculation on synthetic days: an ordinary day stays calm, a
// still rise is flagged, and exercise, sleep and gaps are never called stress.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/stress/activation.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

int _start(int day) =>
    DateTime(2026, 10, day).millisecondsSinceEpoch ~/ 1000;

/// Awake 08:00-24:00 at a gently varying 68-72 bpm and 38-42 ms.
Map<String, dynamic> _day(int day,
    {double Function(int m)? hr,
    double Function(int m)? hrv,
    double Function(int m)? move,
    bool Function(int m)? worn,
    List<Map<String, dynamic>> sessions = const []}) {
  final s = _start(day);
  final on = [for (var m = 0; m < 1440; m++) if (worn?.call(m) ?? true) m];
  double wob(int m) => (m % 5) - 2.0;
  return {
    'day_start': s,
    'hr': [
      for (final m in on)
        {'t': s + m * 60, 'v': m < 480 ? 52.0 : (hr?.call(m) ?? 70) + wob(m)}
    ],
    'hrv': [
      for (final m in on)
        {'t': s + m * 60, 'v': (hrv?.call(m) ?? 40) + wob(m)}
    ],
    'activity': [
      for (final m in on)
        if (m % 5 == 0) {'t': s + m * 60, 'v': move?.call(m) ?? 0.01}
    ],
    'sleep': [
      {'onset_ts': s - 1800, 'wake_ts': s + 480 * 60}
    ],
    'sessions': sessions,
  };
}

ActivationBaseline _base([int n = 5]) => ActivationBaseline.learn(
    [for (var d = 1; d <= n; d++) DayTrace.from(_day(d))!])!;

DayActivation _run(Map<String, dynamic> t) =>
    DayActivation.of(DayTrace.from(t)!, _base());

ActivationData syntheticActivation() {
  final s = _start(8);
  final d = _day(8,
      hr: (m) => m >= 600 && m < 640
          ? 88
          : m >= 960 && m < 985
              ? 79
              : m >= 1140 && m < 1200
                  ? 140
                  : 70,
      hrv: (m) => m >= 600 && m < 640 ? 20 : 40,
      move: (m) => m >= 780 && m < 810 ? .5 : .01,
      worn: (m) => m < 840 || m >= 900,
      sessions: [
        {'start_ts': s + 1140 * 60, 'end_ts': s + 1200 * 60}
      ]);
  return ActivationData(
    day: '2026-10-08',
    days: const ['2026-10-08', '2026-10-07'],
    activation: _run(d),
    learned: 5,
    moments: [
      Moment(
          at: s + 590 * 60,
          title: 'Café',
          icon: LucideIcons.notebookPen,
          color: C.domMind)
    ],
  );
}

void main() {
  test('an ordinary day is calm', () {
    final a = _run(_day(8));
    expect(a.minutesOf(BodyState.calm), 960);
    expect(a.minutesOf(BodyState.sleep), 480);
  });

  test('a still rise with low variability is high, for as long as it lasts', () {
    final a = _run(_day(8,
        hr: (m) => m >= 600 && m < 640 ? 88 : 70,
        hrv: (m) => m >= 600 && m < 640 ? 20 : 40));
    expect(a.minutesOf(BodyState.high), closeTo(40, 3));
    expect(a.state[620], BodyState.high);
    expect(a.state[700], BodyState.calm);
  });

  test('a three-minute spike changes nothing', () {
    final a = _run(_day(8, hr: (m) => m >= 600 && m < 603 ? 95 : 70));
    expect(a.minutesOf(BodyState.high) + a.minutesOf(BodyState.active), 0);
  });

  test('exercise, logged or not, and coming down from it are not stress', () {
    final s = _start(8);
    double ride(int m) => m >= 600 && m < 640
        ? 140
        : m >= 640 && m < 665
            ? 95
            : 70;
    for (final logged in [true, false]) {
      final a = _run(_day(8, hr: ride, sessions: [
        if (logged) {'start_ts': s + 600 * 60, 'end_ts': s + 640 * 60}
      ]));
      expect(a.state[620], BodyState.effort, reason: 'logged: $logged');
      expect(a.state[650], BodyState.recovery, reason: 'logged: $logged');
      expect(a.minutesOf(BodyState.high) + a.minutesOf(BodyState.active), 0,
          reason: 'logged: $logged');
    }
  });

  test('moving a lot and not wearing the band are never scored', () {
    final a = _run(_day(8,
        hr: (m) => m >= 600 && m < 700 ? 95 : 70,
        move: (m) => m >= 600 && m < 700 ? .5 : .01,
        worn: (m) => m < 800 || m >= 860));
    expect(a.state[650], BodyState.moving);
    expect(a.state[830], BodyState.noData);
    expect(a.score[650], isNull);
    expect(a.score[830], isNull);
    expect(a.minutesOf(BodyState.high), 0);
  });

  test('no accelerometer is not stillness', () {
    final t = _day(8, hr: (_) => 95)..['activity'] = const [];
    final a = _run(t);
    expect(a.minutesOf(BodyState.noData), 960);
  });

  test('two days are not enough to learn from', () {
    final two = [for (var d = 1; d <= 2; d++) DayTrace.from(_day(d))!];
    expect(ActivationBaseline.learn(two), isNull);
    expect(ActivationBaseline.usableDays(two), 2);
    expect(DayTrace.from(const {}), isNull);
  });

  test('blocks cover the day in order without gaps', () {
    final b = syntheticActivation().activation!.blocks;
    for (var i = 1; i < b.length; i++) {
      expect(b[i].from, b[i - 1].to);
      expect(b[i].state, isNot(b[i - 1].state));
    }
  });

  testWidgets('the screen names the episode, what was near it, and its limits',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 3000);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> show(ActivationData d) async {
      await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: ActivationScreen(day: d.day, data: d)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await show(syntheticActivation());
    expect(find.text('Alto'), findsOneWidget);
    expect(find.textContaining('Cerca: Café'), findsOneWidget);
    expect(find.textContaining('no emociones'), findsOneWidget);

    await show(const ActivationData(day: '2026-10-09', learned: 1));
    expect(find.text('Aprendiendo cómo eres tú'), findsOneWidget);
    expect(find.text('Alto'), findsNothing);
  });
}
