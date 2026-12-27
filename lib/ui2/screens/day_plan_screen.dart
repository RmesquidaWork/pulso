// PULSO — today's plan: what is left to eat, whether to train, when to be in
// bed. It adds up what the app already stores and sets no target of its own:
// protein and energy are the ones typed in Nutrition.
//
// ponytail: copy is Spanish only, as in activation_day.dart.
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../compute/findings.dart'
    show kReadinessEasyBelow, kReadinessRestBelow;
import '../../data/day_label.dart' show todayLabel;
import '../../data/db.dart';
import '../../data/local_repository.dart';
import '../../data/nutrition_store.dart';
import '../../integrations/calendar.dart';
import '../../state/prefs.dart';
import '../../stress/day_plan.dart';
import '../ui2.dart';
import 'detail_load.dart';
import 'home_screen.dart' show HomeData, clock, clockOfTs, go;
import 'log_food.dart' show LogFoodSheet;
import 'metric_detail.dart' show detailLinkRow, detailScaffold;
import 'nutrition_screen.dart' show NutritionScreen;

const _kGoal = 'pulso.weekly_sessions';
const _kPrep = 'pulso.prep_min';

class DayPlanData {
  const DayPlanData({
    this.food,
    this.proteinTarget,
    this.kcalTarget,
    this.recovery,
    this.trained = 0,
    this.bedMin,
    this.wakeMin,
    this.firstEvent,
    this.calendarOn = false,
  });

  final NutritionDay? food;
  final num? proteinTarget, kcalTarget, recovery;

  /// Days trained this week.
  final int trained;
  final num? bedMin, wakeMin;
  final DateTime? firstEvent;
  final bool calendarOn;

  static Future<DayPlanData> load(LocalRepository repo) async {
    final now = DateTime.now(), day = todayLabel();
    final home = await HomeData.load(repo);
    final insights = await repo.getInsights();
    final profile = await repo.getProfile();
    final coach = insights['sleep_coach'];
    num? coachMin(String k, String field) {
      final m = coach is Map ? coach[k] : null;
      final v = m is Map ? m['value'] : null;
      return v is Map ? v[field] as num? : null;
    }

    final entries = await NutritionDb.entriesForDay(await LocalDb.instance, day);
    return DayPlanData(
      food: rollupDay(day, entries, today: day),
      proteinTarget: profile['protein_target'] as num?,
      kcalTarget: profile['kcal_target'] as num?,
      recovery: home.readiness.value,
      trained: trainedDays(
          await repo.getSessions(
              from: DateTime(now.year, now.month, now.day - now.weekday)
                      .millisecondsSinceEpoch ~/
                  1000),
          now),
      bedMin: coachMin('bedtime', 'bedtime_min_of_day'),
      wakeMin: coachMin('wake', 'wake_min_of_day'),
      firstEvent: await firstMorningEvent(comingMorning(now)),
      calendarOn: await calendarEnabled(),
    );
  }
}

class DayPlanScreen extends StatefulWidget {
  const DayPlanScreen({super.key, this.data});
  final DayPlanData? data;

  @override
  State<DayPlanScreen> createState() => _DayPlanScreenState();
}

class _DayPlanScreenState extends DetailState<DayPlanScreen, DayPlanData> {
  _DayPlanScreenState() : super('day_plan');

  @override
  DayPlanData? get handed => widget.data;
  @override
  Future<DayPlanData> read(LocalRepository repo) => DayPlanData.load(repo);
  @override
  DayPlanData shape(DayPlanData? last) => const DayPlanData();

  int get _goal => Prefs.getInt(_kGoal, 3);
  int get _prep => Prefs.getInt(_kPrep, 90);

  void _setGoal(int v) {
    Prefs.setInt(_kGoal, v);
    setState(() {});
  }

  void _setPrep(int v) {
    Prefs.setInt(_kPrep, v);
    setState(() {});
  }

  Future<void> _log() async {
    final ok = await LogFoodSheet.show(context, date: todayLabel());
    if (ok == true && mounted) await load(LoadCause.background);
  }

  Future<void> _calendar() async {
    final ok = await setCalendarEnabled(true);
    if (!mounted) return;
    if (ok) {
      await load(LoadCause.background);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Sin permiso. Puedes darlo en Ajustes del iPhone.')));
    }
  }

  @override
  Widget detail(BuildContext c, DayPlanData? value) => detailScaffold(
          c, 'Tu plan de hoy', sub: 'COMER, MOVERTE Y DORMIR', [
        if (Shown.failed(c, model.key))
          StatusCard(
            'No se ha podido leer tu día',
            'No se ha borrado nada. Ha fallado la lectura.',
            fix: 'Reintentar',
            icon: LucideIcons.databaseZap,
            onFix: () => load(LoadCause.retry),
          )
        else
          detailBody(c, (d) => [_eat(c, d), _move(c, d), _sleep(c, d)]),
      ]);

  Widget _head(BuildContext c, String text, String sub) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(text, style: F.say.copyWith(color: p.ink)),
      const SizedBox(height: S.x1),
      Text(sub, style: F.cap.copyWith(color: p.ink2, height: 1.4)),
    ]);
  }

  // ── comer ──
  Widget _eat(BuildContext c, DayPlanData d) {
    final p = P.of(c);
    final f = d.food;
    final n = f?.entries.length ?? 0;
    final target = d.proteinTarget;
    final eaten = f?.protein.value;
    final floor = f?.protein.isFloor ?? false;
    final String head, sub;
    if (n == 0) {
      head = 'Todavía no has apuntado nada.';
      sub = 'Apunta lo que comas y aquí verás lo que te falta.';
    } else if (target == null || target <= 0) {
      head = n == 1 ? '1 comida apuntada.' : '$n comidas apuntadas.';
      sub = 'Pon un objetivo de proteína en Nutrición, en la pestaña Objetivos.';
    } else if (eaten == null) {
      head = 'Falta la proteína de lo que has comido.';
      sub = 'Tu objetivo son ${target.round()} g.';
    } else {
      final left = (target - eaten).ceil();
      head = left > 0 ? 'Te faltan $left g de proteína.' : 'Proteína cumplida.';
      sub = '${floor ? 'Al menos ' : ''}${eaten.round()} de ${target.round()} g'
          '${floor ? '. Hay comidas sin ese dato.' : '.'}';
    }
    final kcal = f?.kcal.value;
    return Section(
      'Comer',
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _head(c, head, sub),
          if (kcal != null) ...[
            const SizedBox(height: S.x2),
            Text(
              '${f!.kcal.isFloor ? 'Al menos ' : ''}${kcal.round()} kcal apuntadas'
              '${(d.kcalTarget ?? 0) > 0 ? ' de ${d.kcalTarget!.round()}' : ''}.',
              style: F.cap.copyWith(color: p.ink2),
            ),
          ],
          const SizedBox(height: S.x4),
          BigButton('Apuntar comida',
              icon: LucideIcons.plus, soft: true, color: C.domFood, onTap: _log),
          const SizedBox(height: S.x2),
          detailLinkRow(c, LucideIcons.utensils, 'Nutrición',
              'Semana, agua y objetivos', () => go(c, const NutritionScreen(page: true))),
        ]),
      ),
    );
  }

  // ── moverte ──
  Widget _move(BuildContext c, DayPlanData d) {
    final goal = _goal;
    final a = moveAdvice(
        recovery: d.recovery,
        done: d.trained,
        goal: goal,
        restBelow: kReadinessRestBelow,
        easyBelow: kReadinessEasyBelow);
    final head = switch (a) {
      MoveAdvice.rest => 'Hoy, descanso.',
      MoveAdvice.easy => 'Hoy, algo suave.',
      MoveAdvice.train => 'Buen día para entrenar.',
      MoveAdvice.done => 'Objetivo de la semana cumplido.',
      MoveAdvice.unknown => 'Hoy no tengo tu recuperación.',
    };
    final rec = d.recovery == null ? '' : 'Recuperación ${d.recovery!.round()}. ';
    return Section(
      'Moverte',
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _head(c, head,
              '$rec${d.trained} de $goal días entrenados esta semana.'),
          const SizedBox(height: S.x3),
          _Stepper('Días por semana', '$goal',
              onDown: goal > 1 ? () => _setGoal(goal - 1) : null,
              onUp: goal < 7 ? () => _setGoal(goal + 1) : null),
        ]),
      ),
    );
  }

  // ── dormir ──
  Widget _sleep(BuildContext c, DayPlanData d) {
    final prep = _prep;
    final e = d.firstEvent;
    final r = bedLimit(
        bedMin: d.bedMin,
        wakeMin: d.wakeMin,
        firstEventMin: e == null ? null : e.hour * 60 + e.minute,
        prepMin: prep);
    final at = e == null
        ? null
        : clockOfTs(e.millisecondsSinceEpoch ~/ 1000);
    return Section(
      'Dormir',
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          r == null
              ? _head(c, 'Aún no puedo decirte tu hora.',
                  'Necesito varias noches para saber cuánto duermes y a qué hora te levantas.')
              : _head(
                  c,
                  'En la cama antes de las ${clock(minuteOfDay(r.limit))}.',
                  r.early
                      ? 'Mañana empiezas a las $at. Lo he adelantado para que duermas lo que necesitas.'
                      : at != null
                          ? 'Mañana empiezas a las $at. Te llega con tu hora habitual.'
                          : 'Según lo que necesitas dormir y tu hora de levantarte.'),
          const SizedBox(height: S.x3),
          if (d.calendarOn)
            _Stepper('Antes de lo primero necesito', '$prep min',
                onDown: prep > 30 ? () => _setPrep(prep - 15) : null,
                onUp: prep < 180 ? () => _setPrep(prep + 15) : null)
          else
            detailLinkRow(c, LucideIcons.calendar, 'Usar mi calendario',
                'Para adelantar la hora si madrugas', _calendar),
        ]),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper(this.label, this.value, {this.onDown, this.onUp});
  final String label, value;
  final VoidCallback? onDown, onUp;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget step(IconData i, String say, VoidCallback? tap) => Pressable(
          onTap: tap,
          semanticLabel: '$say: $label',
          child: SizedBox(
            width: S.tap,
            height: S.tap,
            child: Icon(i, size: 18, color: tap == null ? p.track : p.ink2),
          ),
        );
    return Row(children: [
      Expanded(child: Text(label, style: F.cap.copyWith(color: p.ink2))),
      step(LucideIcons.minus, 'Menos', onDown),
      Text(value, style: F.n17.copyWith(color: p.ink)),
      step(LucideIcons.plus, 'Más', onUp),
    ]);
  }
}
