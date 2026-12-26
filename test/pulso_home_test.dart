// Pulso's home card: recovery leads with its score inside the large dial, and
// strain and sleep follow. An unscored recovery never prints a number.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Metric _m(num v) => Metric(value: v, confidence: .8, tier: MetricTier.high);

Future<void> _pump(WidgetTester t, HomeData d,
    {double w = 390, double scale = 1}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(w, 1600);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(MaterialApp(
    locale: const Locale('es'),
    theme: buildTheme(Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: RingTrio(d: d))),
  ));
  await t.pumpAndSettle();
}

void main() {
  HomeData day({num? recovery}) => HomeData(
        dayId: '2026-10-04',
        readiness: recovery == null ? Metric.empty : _m(recovery),
        strain: _m(8.4),
        sleepMin: _m(450),
        sleepNeedMin: _m(480),
      );

  testWidgets('the score sits above strain, which sits above sleep', (t) async {
    await _pump(t, day(recovery: 78));
    final score = t.getCenter(find.text('78')).dy;
    final strain = t.getCenter(find.byIcon(LucideIcons.zap)).dy;
    final sleep = t.getCenter(find.byIcon(LucideIcons.moon)).dy;
    expect(score, lessThan(strain));
    expect(strain, lessThan(sleep));
  });

  testWidgets('an unscored recovery shows its icon, not a number', (t) async {
    await _pump(t, day());
    expect(find.byIcon(LucideIcons.batteryCharging), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('no overflow on a narrow phone with larger text', (t) async {
    await _pump(t, day(recovery: 100), w: 320, scale: 1.25);
    expect(t.takeException(), isNull);
  });
}
