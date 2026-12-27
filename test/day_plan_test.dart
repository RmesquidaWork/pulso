// Today's plan: bed limit, training days, and advice that never pushes past a
// low recovery. The answers to "¿qué era?" survive a stretch moving a little.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/stress/activation.dart';
import 'package:openstrap_edge/stress/activation_answers.dart';
import 'package:openstrap_edge/stress/day_plan.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

DayPlanData syntheticPlan() => DayPlanData(
      food: rollupDay(
          '2026-10-08',
          const [
            FoodEntry(
                id: 'a',
                date: '2026-10-08',
                meal: 'lunch',
                label: 'Pollo con arroz',
                kcal: 650,
                proteinG: 52),
          ],
          today: '2026-10-08'),
      proteinTarget: 130,
      recovery: 64,
      trained: 1,
      bedMin: 23 * 60 + 30,
      wakeMin: 7 * 60 + 45,
      firstEvent: DateTime(2026, 10, 9, 8, 30),
      calendarOn: true,
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
  });

  test('an early start pulls the night earlier; a late one never delays it', () {
    const bed = 23 * 60 + 30, wake = 7 * 60 + 45; // 8 h 15 in bed
    expect(bedLimit(bedMin: bed, wakeMin: wake)!.limit, bed - 1440);
    final early = bedLimit(
        bedMin: bed, wakeMin: wake, firstEventMin: 510, prepMin: 90)!;
    expect(early.early, isTrue);
    expect(minuteOfDay(early.limit), 22 * 60 + 45);
    final late = bedLimit(bedMin: bed, wakeMin: wake, firstEventMin: 780)!;
    expect(late, (limit: bed - 1440, early: false));
    // Bed after midnight stays on the same night.
    expect(minuteOfDay(bedLimit(bedMin: 60, wakeMin: 540)!.limit), 60);
    expect(bedLimit(bedMin: null, wakeMin: wake), isNull);
    expect(bedLimit(bedMin: wake, wakeMin: wake), isNull);
  });

  test('before 04:00 the coming morning is today', () {
    expect(comingMorning(DateTime(2026, 10, 8, 1)), DateTime(2026, 10, 8));
    expect(comingMorning(DateTime(2026, 10, 31, 22)), DateTime(2026, 11, 1));
  });

  test('training counts days since Monday, not sessions or mistakes', () {
    Map<String, dynamic> s(int day, int minutes) {
      final a = DateTime(2026, 10, day, 18).millisecondsSinceEpoch ~/ 1000;
      return {'start_ts': a, 'end_ts': a + minutes * 60};
    }

    // Thursday the 8th; Monday was the 5th.
    expect(
        trainedDays([s(4, 60), s(5, 60), s(5, 30), s(6, 3), s(7, 45)],
            DateTime(2026, 10, 8, 20)),
        2);
  });

  test('a low recovery outranks the weekly target', () {
    MoveAdvice f(num? r, int done) => moveAdvice(
        recovery: r, done: done, goal: 3, restBelow: 26, easyBelow: 37);
    expect(f(20, 0), MoveAdvice.rest);
    expect(f(30, 0), MoveAdvice.easy);
    expect(f(60, 1), MoveAdvice.train);
    expect(f(60, 3), MoveAdvice.done);
    expect(f(null, 1), MoveAdvice.unknown);
  });

  test('an answer stays on a stretch whose edges moved', () {
    const b = ActivationBlock(BodyState.high, 6000, 8400);
    ActivationAnswers.set(b, ActivationAnswer.coffee);
    ActivationAnswers.set(b, ActivationAnswer.stress);
    final all = ActivationAnswers.all();
    expect(all.length, 1);
    expect(
        ActivationAnswers.of(
            const ActivationBlock(BodyState.high, 6120, 8520), all),
        ActivationAnswer.stress);
    expect(
        ActivationAnswers.of(
            const ActivationBlock(BodyState.high, 9000, 9900), all),
        isNull);
  });

  testWidgets('the plan says what is left, and says when it does not know',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 2600);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> show(DayPlanData d) async {
      await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.dark), home: DayPlanScreen(data: d)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await show(syntheticPlan());
    expect(find.text('Te faltan 78 g de proteína.'), findsOneWidget);
    expect(find.text('Buen día para entrenar.'), findsOneWidget);
    expect(find.textContaining('1 de 3 días'), findsOneWidget);
    expect(find.textContaining('En la cama antes de las'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Más: Días por semana'));
    await t.pumpAndSettle();
    expect(find.textContaining('1 de 4 días'), findsOneWidget);

    await show(const DayPlanData());
    expect(find.text('Aún no puedo decirte tu hora.'), findsOneWidget);
    expect(find.text('Hoy no tengo tu recuperación.'), findsOneWidget);
    expect(find.textContaining('0 g'), findsNothing);
  });

  testWidgets('one tap answers what a stretch was', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 2600);
    addTearDown(t.view.reset);
    const s = 1791410400;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: ActivationScreen(
        data: ActivationData(
          day: '2026-10-08',
          learned: 14,
          activation: DayActivation(
              s,
              [for (var i = 0; i < 60; i++) i < 30 ? 0.0 : 2.5],
              [
                for (var i = 0; i < 60; i++)
                  i < 30 ? BodyState.calm : BodyState.high
              ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('¿Qué era?'), findsOneWidget);
    await t.tap(find.text('Café'));
    await t.pumpAndSettle();
    expect(find.text('Lo que me has dicho'), findsOneWidget);
    expect(ActivationAnswers.all().values.single, ActivationAnswer.coffee);
  });
}
