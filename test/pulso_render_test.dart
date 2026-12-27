// Prints the home card as a base64 PNG when PULSO_RENDER is set, so a change
// can be looked at from the CI log. Asserts nothing; skipped otherwise.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'activation_test.dart' show syntheticActivation;
import 'day_plan_test.dart' show syntheticPlan;
import 'diary_test.dart' show syntheticDiary;

Metric _m(num v) => Metric(value: v, confidence: .8, tier: MetricTier.high);

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(rootBundle.load('assets/fonts/$f'));
  }
  await l.load();
}

void main() {
  testWidgets('render', (t) async {
    await t.runAsync(() async {
      await _font('Newsreader',
          ['Newsreader/Newsreader-300.ttf', 'Newsreader/Newsreader-400.ttf']);
      await _font('.SF Pro Text',
          ['Manrope/Manrope-400.ttf', 'Manrope/Manrope-600.ttf']);
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 640);
    addTearDown(t.view.reset);
    final key = GlobalKey();
    HomeData d(num? r) => HomeData(
        dayId: '2026-10-04',
        readiness: r == null ? Metric.empty : _m(r),
        strain: _m(8.4),
        sleepMin: _m(448),
        sleepNeedMin: _m(485));
    await t.pumpWidget(MaterialApp(
      locale: const Locale('es'),
      theme: buildTheme(Brightness.dark),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: RepaintBoundary(
        key: key,
        child: Scaffold(
          body: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final r in [78, null])
              Expanded(
                  child: Padding(
                      padding: const EdgeInsets.all(S.x4),
                      child: RingTrio(d: d(r)))),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await _print(t, key, 'PNG');

    // The stress screen, on the synthetic day the calculation is tested with.
    final a = GlobalKey();
    t.view.physicalSize = const Size(390, 1700);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: RepaintBoundary(
        key: a,
        child: ActivationScreen(day: '2026-10-08', data: syntheticActivation()),
      ),
    ));
    await t.pumpAndSettle();
    await _print(t, a, 'PNGB');

    final b = GlobalKey();
    t.view.physicalSize = const Size(390, 1000);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: RepaintBoundary(key: b, child: DayPlanScreen(data: syntheticPlan())),
    ));
    await t.pumpAndSettle();
    await _print(t, b, 'PNGC');

    final diary = GlobalKey();
    t.view.physicalSize = const Size(390, 1300);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: RepaintBoundary(key: diary, child: DiaryScreen(data: syntheticDiary())),
    ));
    await t.pumpAndSettle();
    await _print(t, diary, 'PNGD');
  }, skip: Platform.environment['PULSO_RENDER'] == null);
}

Future<void> _print(WidgetTester t, GlobalKey key, String tag) =>
    t.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage();
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final s = base64Encode(png!.buffer.asUint8List());
      for (var i = 0; i < s.length; i += 800) {
        // ignore: avoid_print
        print('$tag:${s.substring(i, i + 800 > s.length ? s.length : i + 800)}');
      }
    });
