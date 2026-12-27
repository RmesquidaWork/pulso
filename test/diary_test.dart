// The diary: what a scale photo may pre-fill, how a photo's name carries its
// day, and that the screen shows entries without judging them.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';
import 'package:openstrap_edge/data/photo_diary.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

String _back(int d) {
  final n = DateTime.now();
  return dayLabelOf(DateTime(n.year, n.month, n.day - d));
}

DiaryData syntheticDiary() => DiaryData(
      weight: {
        for (var i = 0; i < 20; i++)
          if (i % 3 != 1) _back(i): 90 + (i % 4) * .4
      },
      food: {
        _back(0): [
          FoodEntry(
              id: 'a',
              date: _back(0),
              meal: 'lunch',
              label: 'Pollo con arroz',
              kcal: 650,
              proteinG: 52),
        ],
      },
    );

void main() {
  test('a scale photo pre-fills only one unmistakable number', () {
    expect(readScale(['84.6 kg']), 84.6);
    expect(readScale(['84,6', 'kg']), 84.6);
    expect(readScale(['102.35']), 102.35);
    expect(readScale(['84.6', '84.6 kg']), 84.6);
    expect(readScale(['846']), isNull, reason: 'the point was not read');
    expect(readScale(['84.6', '31.2']), isNull, reason: 'which one?');
    expect(readScale(['27.12.2026', '21.4']), isNull);
    expect(readScale(['BMI 24.1']), isNull);
    expect(readScale(const []), isNull);
  });

  test('typed weight takes a comma and refuses nonsense', () {
    expect(parseKg(' 84,6 '), 84.6);
    expect(parseKg('84.6'), 84.6);
    expect(parseKg('8'), isNull);
    expect(parseKg('846'), isNull);
    expect(parseKg(''), isNull);
  });

  test('a photo name gives back its day, time and kind', () {
    final n = DiaryPhoto.nameFor(DateTime(2026, 1, 5, 8, 7, 9), PhotoKind.peso);
    expect(n, '2026-01-05_080709_peso.jpg');
    final p = DiaryPhoto.parse('/x/$n')!;
    expect((p.day, p.minute, p.kind), ('2026-01-05', 487, PhotoKind.peso));
    expect(DiaryPhoto.parse('/x/.DS_Store'), isNull);
  });

  testWidgets('the diary lists the day and fits a small phone', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 6000);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> show(DiaryData d) async {
      await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.dark), home: DiaryScreen(data: d)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await show(syntheticDiary());
    expect(find.textContaining('Pollo con arroz · 650 kcal'), findsOneWidget);
    expect(find.text('Tendencia de 7 días'), findsOneWidget);
    await show(const DiaryData());
    expect(find.text('Todavía no has apuntado tu peso.'), findsOneWidget);
    expect(find.textContaining('0,0'), findsNothing);
  });

  testWidgets('the sheet will not save something that is not a weight',
      (t) async {
    double? got;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await showModalBottomSheet<double>(
              context: c,
              isScrollControlled: true,
              builder: (_) => const WeightSheet()),
          child: const Text('abrir'),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '846');
    await t.pump();
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(find.byType(WeightSheet), findsOneWidget);
    await t.enterText(find.byType(TextField), '84,6');
    await t.pump();
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(got, 84.6);
  });
}
