// PULSO — the day's activation: when the body was calm, activated or high,
// in the order it happened. The calculation and its limits are documented in
// lib/stress/activation.dart. No notification is sent from here.
//
// ponytail: copy is Spanish only (a personal build); move it to the ARB files
// if this is ever distributed.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../state/clock_format.dart' show use24HourClock;
import '../../stress/activation.dart';
import '../../stress/activation_answers.dart';
import '../ui2.dart';
import 'day_timeline.dart' show Moment, TimelineData;
import 'detail_load.dart';
import 'home_screen.dart' show clockOfTs;
import 'metric_detail.dart' show dayNavRow, detailScaffold;

class ActivationData {
  const ActivationData({
    this.day,
    this.days = const [],
    this.activation,
    this.learned = 0,
    this.moments = const [],
  });

  final String? day;
  final List<String> days;

  /// Null while still learning, or on a day with no heart rate.
  final DayActivation? activation;

  /// Prior days with enough data to learn from.
  final int learned;
  final List<Moment> moments;

  static Future<ActivationData> load(LocalRepository repo,
          {String? want, AppLocalizations? l}) =>
      repo.sharingDayReads(() async {
        final t = await TimelineData.load(repo, want: want, l: l);
        final day = t.day;
        if (day == null || t.raw == null) {
          return ActivationData(day: day, days: t.days);
        }
        final history = <DayTrace>[];
        // Newest first; days are 'YYYY-MM-DD', so text order is date order.
        final before = [for (final d in t.days) if (d.compareTo(day) < 0) d];
        for (final d in before.take(kBaselineDays)) {
          final trace = DayTrace.from(await repo.getDayTimeline(d));
          if (trace != null) history.add(trace);
        }
        final today = DayTrace.from(t.raw!);
        final base = ActivationBaseline.learn(history);
        return ActivationData(
          day: day,
          days: t.days,
          activation:
              today == null || base == null ? null : DayActivation.of(today, base),
          learned: ActivationBaseline.usableDays(history),
          moments: t.moments,
        );
      });
}

class ActivationScreen extends StatefulWidget {
  const ActivationScreen({super.key, this.day, this.data});
  final String? day;
  final ActivationData? data;

  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState
    extends DetailState<ActivationScreen, ActivationData> {
  _ActivationScreenState() : super('activation_day');

  @override
  ActivationData? get handed => widget.data;
  @override
  String? get initialDay => widget.day;
  @override
  String? resolvedDay(ActivationData data) => data.day;
  @override
  Future<ActivationData> read(LocalRepository repo) => ActivationData.load(repo,
      want: requestedDay, l: AppLocalizations.of(context));
  @override
  ActivationData shape(ActivationData? last) => const ActivationData();

  @override
  Widget detail(BuildContext c, ActivationData? value) => detailScaffold(
          c, 'Estrés del día',
          sub: 'ACTIVACIÓN DEL CUERPO', [
        ...dayNavRow(requestedDay, model.last?.days ?? const [], showDay),
        if (Shown.failed(c, model.key))
          StatusCard(
            'No se ha podido leer este día',
            'No se ha borrado nada. Ha fallado la lectura.',
            fix: 'Reintentar',
            icon: LucideIcons.databaseZap,
            onFix: () => load(LoadCause.retry),
          )
        else
          detailBody(c, (d) => activationBody(c, d)),
      ]);
}

String _name(BodyState s) => switch (s) {
      BodyState.calm => 'Calma',
      BodyState.active => 'Activado',
      BodyState.high => 'Alto',
      BodyState.effort => 'Entreno o esfuerzo',
      BodyState.recovery => 'Bajando tras el esfuerzo',
      BodyState.moving => 'En movimiento',
      BodyState.sleep => 'Durmiendo',
      BodyState.noData => 'Sin datos',
    };

IconData _icon(BodyState s) => switch (s) {
      BodyState.calm => LucideIcons.leaf,
      BodyState.active => LucideIcons.activity,
      BodyState.high => LucideIcons.flame,
      BodyState.effort => LucideIcons.dumbbell,
      BodyState.recovery => LucideIcons.trendingDown,
      BodyState.moving => LucideIcons.footprints,
      BodyState.sleep => LucideIcons.moon,
      BodyState.noData => LucideIcons.circleSlash,
    };

Color _color(P p, BodyState s) => switch (s) {
      BodyState.calm => p.on(C.green),
      BodyState.active => p.on(C.orange),
      BodyState.high => p.on(C.red),
      BodyState.effort || BodyState.recovery => p.on(C.purple),
      BodyState.sleep => p.on(C.blue),
      BodyState.moving => p.ink3,
      BodyState.noData => p.track,
    };

String _dur(int m) => m < 60
    ? '$m min'
    : m % 60 == 0
        ? '${m ~/ 60} h'
        : '${m ~/ 60} h ${m % 60} min';

/// Logged shortly before or during [b]. Adjacency on a clock, never a cause.
List<Moment> momentsNear(ActivationBlock b, List<Moment> all) => [
      for (final m in all)
        if (m.at >= b.from - 45 * 60 &&
            m.at < b.to &&
            m.color != null &&
            m.icon != LucideIcons.trendingUp &&
            m.icon != LucideIcons.trendingDown &&
            m.icon != LucideIcons.moon)
          m
    ];

List<Widget> activationBody(BuildContext c, ActivationData d) {
  final p = P.of(c);
  final a = d.activation;
  final note = F.over.copyWith(color: p.ink3, height: 1.5);
  if (a == null) {
    return [
      d.learned < kMinBaselineDays
          ? StatusCard(
              'Aprendiendo cómo eres tú',
              'Llevo ${d.learned} de $kMinBaselineDays días con datos suficientes. '
                  'Hasta entonces no hay con qué comparar tu pulso.',
              icon: LucideIcons.hourglass,
            )
          : const StatusCard(
              'Este día no tiene pulso guardado',
              'Puede que no llevaras la pulsera o que falte sincronizar.',
              icon: LucideIcons.circleSlash,
            ),
    ];
  }
  final calm = a.minutesOf(BodyState.calm);
  final active = a.minutesOf(BodyState.active);
  final high = a.minutesOf(BodyState.high);
  final read = calm + active + high;
  return [
    Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          read == 0
              ? 'No hay minutos en reposo que leer.'
              : high > 0
                  ? '${_dur(high)} de activación alta.'
                  : active > 0
                      ? '${_dur(active)} de activación, sin picos altos.'
                      : 'Todo en calma en lo que he podido leer.',
          style: F.say.copyWith(color: p.ink),
        ),
        const SizedBox(height: S.x4),
        Semantics(
          label: 'Calma ${_dur(calm)}, activado ${_dur(active)}, '
              'alto ${_dur(high)}',
          child: SizedBox(
            height: 96,
            width: double.infinity,
            child: CustomPaint(
              painter: _DayBars(a, [for (final s in BodyState.values) _color(p, s)]),
            ),
          ),
        ),
        const SizedBox(height: S.x1),
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final h in ['0', '6', '12', '18', '24 h'])
                Text(h, style: F.over.copyWith(color: p.ink3)),
            ],
          ),
        ),
        const SizedBox(height: S.x4),
        Wrap(spacing: S.x2, runSpacing: S.x2, children: [
          Pill('Calma ${_dur(calm)}', C.green),
          Pill('Activado ${_dur(active)}', C.orange),
          Pill('Alto ${_dur(high)}', C.red),
        ]),
      ]),
    ),
    if (d.learned < kBaselineDays) ...[
      const SizedBox(height: S.x3),
      Text(
        'Lectura provisional: comparo con ${d.learned} de $kBaselineDays días tuyos.',
        style: note,
      ),
    ],
    Section(
      'Cómo ha ido',
      Surface(
        pad: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x2),
        child: Column(children: [
          for (final b in a.blocks) _BlockRow(b, momentsNear(b, d.moments)),
        ]),
      ),
    ),
    const SizedBox(height: S.x4),
    Text(
      'Mide activación del cuerpo, no emociones. El café, el calor, la fiebre o '
      'una buena noticia también la suben. Lo que aparece cerca en el tiempo no '
      'tiene por qué ser la causa. No es una prueba médica.',
      style: note,
    ),
  ];
}

class _BlockRow extends StatelessWidget {
  const _BlockRow(this.b, this.near);
  final ActivationBlock b;
  final List<Moment> near;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final level = b.state == BodyState.active || b.state == BodyState.high;
    final quiet = b.state == BodyState.noData || b.state == BodyState.moving;
    // Not merged when there are answers to tap: each one is its own control.
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: MediaQuery.textScalerOf(c).scale(use24HourClock ? 58 : 84),
            child: Text(clockOfTs(b.from), style: F.n17.copyWith(color: p.ink3)),
          ),
          Icon(_icon(b.state),
              size: 17, color: quiet ? p.ink3 : _color(p, b.state)),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(b.state),
                  style: F.body.copyWith(
                      color: quiet ? p.ink2 : p.ink,
                      fontWeight: level ? FontWeight.w600 : FontWeight.w400)),
              Text('Hasta las ${clockOfTs(b.to)} · ${_dur(b.minutes)}',
                  style: F.cap.copyWith(color: p.ink2)),
              if (level && near.isNotEmpty)
                Text(
                    'Cerca: ${near.take(3).map((m) => '${m.title} (${clockOfTs(m.at)})').join(', ')}',
                    style: F.cap.copyWith(color: p.ink3)),
              if (level) _Ask(b, key: ValueKey(b.from)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "¿He acertado?" One tap answers it, another changes it.
class _Ask extends StatefulWidget {
  const _Ask(this.b, {super.key});
  final ActivationBlock b;

  @override
  State<_Ask> createState() => _AskState();
}

class _AskState extends State<_Ask> {
  late ActivationAnswer? _answer =
      ActivationAnswers.of(widget.b, ActivationAnswers.all());

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_answer == null ? '¿Qué era?' : 'Lo que me has dicho',
            style: F.over.copyWith(color: p.ink3)),
        Wrap(spacing: S.x2, children: [
          for (final a in ActivationAnswer.values)
            Semantics(
              selected: a == _answer,
              child: Pressable(
                semanticLabel: a.label,
                onTap: () {
                  ActivationAnswers.set(widget.b, a);
                  setState(() => _answer = a);
                },
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: S.x3, vertical: S.x1),
                    decoration: BoxDecoration(
                      color: a == _answer ? p.fill(C.greenD) : p.card2,
                      borderRadius: R.rPill,
                    ),
                    child: Text(a.label,
                        style: F.cap.copyWith(
                            color: a == _answer ? p.inkOnFill : p.ink2)),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// One column per minute: taller and warmer the further above usual. States
/// that are not scored draw as a low band, and no data as a hairline.
class _DayBars extends CustomPainter {
  _DayBars(this.a, this.colors);
  final DayActivation a;
  final List<Color> colors; // by BodyState index

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / math.max(1440, a.state.length);
    final paint = Paint();
    canvas.drawRect(Rect.fromLTWH(0, size.height - 1, size.width, 1),
        paint..color = colors[BodyState.noData.index]);
    for (var i = 0; i < a.state.length; i++) {
      final s = a.state[i];
      if (s == BodyState.noData) continue;
      final v = s.index <= BodyState.high.index ? a.score[i] : null;
      final h = v == null
          ? .10
          : (.18 + .82 * (v.clamp(0.0, 3.5) / 3.5)).toDouble();
      canvas.drawRect(
        Rect.fromLTWH(i * w, size.height * (1 - h), w + .4, size.height * h),
        paint..color = colors[s.index],
      );
    }
  }

  @override
  bool shouldRepaint(_DayBars old) =>
      !identical(old.a, a) || old.colors.first != colors.first;
}
