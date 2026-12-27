// PULSO — the diary: weight, meals and their photos, by day.
//
// Weight goes into the journal's own `weight_kg` field, so the app's trend, its
// backup and its export already know it. The ceiling written over that field in
// journal_fields.dart holds here too: a seven-day trend, gaps left open, and no
// goal, no prompt and no colour that says good or bad.
//
// ponytail: Spanish and kilos only, as in activation_day.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart' show calendarDaysBetween, dayLabelOf, todayLabel;
import '../../data/db.dart';
import '../../data/journal_fields.dart';
import '../../data/local_repository.dart';
import '../../data/nutrition_store.dart';
import '../../data/photo_diary.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/date_text.dart' show displayDay;
import '../ui2.dart';
import 'detail_load.dart';
import 'home_screen.dart' show clock, repoOf;
import 'log_food.dart' show LogFoodSheet;
import 'metric_detail.dart' show detailScaffold;

const _days = 30;

class DiaryData {
  const DiaryData(
      {this.weight = const {}, this.food = const {}, this.photos = const []});

  /// By day label.
  final Map<String, double> weight;
  final Map<String, List<FoodEntry>> food;
  final List<DiaryPhoto> photos;

  static Future<DiaryData> load() async {
    final n = DateTime.now();
    String back(int d) => dayLabelOf(DateTime(n.year, n.month, n.day - d));
    final rows = await LocalDb.journalMetricsByDay(sinceDaysEpoch: back(179));
    return DiaryData(
      weight: {
        for (final e in rows.entries)
          if (e.value['weight_kg'] case final v? when v.value > 0) e.key: v.value
      },
      food: await NutritionDb.entriesSince(await LocalDb.instance, back(_days - 1)),
      photos: await PhotoDiary.all(),
    );
  }

  /// Days with anything in them, newest first.
  List<String> daysFrom(String since) => {
        ...weight.keys,
        ...food.keys,
        for (final p in photos) p.day,
      }.where((d) => d.compareTo(since) >= 0).toList()
        ..sort((a, b) => b.compareTo(a));
}

class DiaryScreen extends StatefulWidget {
  const DiaryScreen({super.key, this.data});
  final DiaryData? data;

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends DetailState<DiaryScreen, DiaryData> {
  _DiaryScreenState() : super('diary');
  bool _busy = false;

  @override
  DiaryData? get handed => widget.data;
  @override
  Future<DiaryData> read(LocalRepository repo) => DiaryData.load();
  @override
  DiaryData shape(DiaryData? last) => const DiaryData();

  void _say(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m)));

  Future<void> _reload() async {
    if (mounted) await load(LoadCause.background);
  }

  /// One picture at a time, and a refusal is said out loud.
  Future<Shot?> _shoot({required bool camera, bool read = false}) async {
    if (_busy) return null;
    _busy = true;
    try {
      return await PhotoDiary.take(camera: camera, read: read);
    } on PlatformException catch (e) {
      if (mounted) {
        _say(e.code == 'denied'
            ? 'Sin permiso para la cámara. Puedes darlo en Ajustes del iPhone.'
            : 'No se ha podido usar esa foto.');
      }
    } on MissingPluginException {
      if (mounted) _say('Este dispositivo no permite hacer fotos aquí.');
    } finally {
      _busy = false;
    }
    return null;
  }

  Future<void> _meal({required bool camera}) async {
    final s = await _shoot(camera: camera);
    if (s == null) return;
    try {
      await PhotoDiary.keep(s, PhotoKind.comida);
    } catch (_) {
      if (mounted) _say('No se ha podido guardar la foto.');
    }
    await _reload();
  }

  Future<void> _scale() async {
    final s = await _shoot(camera: true, read: true);
    if (s == null) return;
    if (!mounted) return PhotoDiary.discard(s.path);
    await _weigh(todayLabel(), shot: s, value: readScale(s.text));
  }

  Future<void> _weigh(String day, {Shot? shot, double? value}) async {
    final repo = repoOf(context);
    if (repo == null) return;
    final had = model.last?.weight.containsKey(day) ?? false;
    final kg = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: P.of(context).card,
      builder: (_) => WeightSheet(shot: shot, value: value, canDelete: had && shot == null),
    );
    if (kg == null) {
      if (shot != null) await PhotoDiary.discard(shot.path);
      return;
    }
    final now = DateTime.now();
    try {
      await repo.editJournalMetrics(day, (d) {
        if (kg <= 0) {
          d.remove('weight_kg');
        } else {
          d['weight_kg'] = JournalMetricValue(kg,
              atMinuteOfDay: day == todayLabel() ? now.hour * 60 + now.minute : null);
        }
      });
      if (shot != null) await PhotoDiary.keep(shot, PhotoKind.peso, at: now);
    } catch (_) {
      if (mounted) _say('No se ha podido guardar. Prueba otra vez.');
    }
    await _reload();
  }

  Future<void> _food() async {
    final ok = await LogFoodSheet.show(context, date: todayLabel());
    if (ok == true) await _reload();
  }

  Future<void> _open(DiaryPhoto photo) async {
    final gone = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (c) => detailScaffold(c, clock(photo.minute), [
              ClipRRect(
                  borderRadius: R.rLg,
                  child: Image.file(File(photo.path), fit: BoxFit.contain)),
              const SizedBox(height: S.x4),
              BigButton('Borrar foto',
                  icon: LucideIcons.trash2,
                  soft: true,
                  color: C.red,
                  onTap: () => Navigator.of(c).pop(true)),
            ])));
    if (gone != true) return;
    await PhotoDiary.discard(photo.path);
    await _reload();
  }

  @override
  Widget detail(BuildContext c, DiaryData? value) =>
      detailScaffold(c, 'Diario', sub: 'PESO, COMIDA Y FOTOS', [
        if (Shown.failed(c, model.key))
          StatusCard(
            'No se ha podido leer el diario',
            'No se ha borrado nada. Ha fallado la lectura.',
            fix: 'Reintentar',
            icon: LucideIcons.databaseZap,
            onFix: () => load(LoadCause.retry),
          )
        else
          detailBody(c, (d) => [_weightCard(c, d), _foodCard(c, d), _list(c, d)]),
      ]);

  Widget _weightCard(BuildContext c, DiaryData d) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final trend = weightTrendEwma(d.weight);
    final keys = d.weight.keys.toList()..sort();
    final vals = <double?>[];
    if (keys.isNotEmpty) {
      final first = DateTime.parse(keys.first);
      final span = calendarDaysBetween(first, DateTime.parse(keys.last));
      for (var i = 0; i <= span; i++) {
        vals.add(trend[dayLabelOf(DateTime(first.year, first.month, first.day + i))]);
      }
    }
    final axis = trend.length < 2
        ? null
        : AxisSpec.of([for (final v in vals) ?v], format: axisFixed);
    return Section(
      'Peso',
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              keys.isEmpty
                  ? 'Todavía no has apuntado tu peso.'
                  : '${kgText(d.weight[keys.last]!)} kg',
              style: F.say.copyWith(color: p.ink)),
          const SizedBox(height: S.x1),
          Text(
              keys.isEmpty
                  ? 'Haz una foto a la báscula o escríbelo.'
                  : displayDay(keys.last, l),
              style: F.cap.copyWith(color: p.ink2)),
          if (axis != null) ...[
            const SizedBox(height: S.x4),
            ChartFrame(
              title: 'Tendencia de 7 días',
              unit: 'kg',
              height: 120,
              yAxis: axis,
              xLabels: [displayDay(keys.first, l), displayDay(keys.last, l)],
              footnote: 'El agua y la comida mueven la báscula 1 o 2 kg de un '
                  'día a otro. Mira la línea, no el número suelto.',
              series: vals,
              child: CustomPaint(
                  size: Size.infinite,
                  painter: LineChart(vals, p.on(C.blue), fill: false, axis: axis)),
            ),
          ],
          const SizedBox(height: S.x4),
          BigButton('Foto a la báscula',
              icon: LucideIcons.camera, soft: true, color: C.blue, onTap: _scale),
          const SizedBox(height: S.x2),
          BigButton('Escribir peso',
              icon: LucideIcons.pencil,
              soft: true,
              color: C.blue,
              onTap: () => _weigh(todayLabel())),
        ]),
      ),
    );
  }

  Widget _foodCard(BuildContext c, DiaryData d) => Section(
        'Comida',
        Surface(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BigButton('Foto de lo que como',
                icon: LucideIcons.camera,
                soft: true,
                color: C.domFood,
                onTap: () => _meal(camera: true)),
            const SizedBox(height: S.x2),
            BigButton('Elegir de mis fotos',
                icon: LucideIcons.image,
                soft: true,
                color: C.domFood,
                onTap: () => _meal(camera: false)),
            const SizedBox(height: S.x2),
            BigButton('Apuntar comida',
                icon: LucideIcons.plus, soft: true, color: C.domFood, onTap: _food),
            const SizedBox(height: S.x3),
            Text(
                'La foto es un recuerdo: no calcula calorías. Para que cuente en '
                'tu proteína, apunta también la comida.',
                style: F.over.copyWith(color: P.of(c).ink3, height: 1.5)),
          ]),
        ),
      );

  Widget _list(BuildContext c, DiaryData d) {
    final n = DateTime.now();
    final days =
        d.daysFrom(dayLabelOf(DateTime(n.year, n.month, n.day - (_days - 1))));
    if (days.isEmpty) return const SizedBox.shrink();
    return Section(
      'Últimos $_days días',
      Column(children: [
        for (final day in days) ...[
          _day(c, d, day),
          const SizedBox(height: S.x3),
        ]
      ]),
    );
  }

  Widget _day(BuildContext c, DiaryData d, String day) {
    final p = P.of(c);
    final kg = d.weight[day];
    final photos = [for (final x in d.photos) if (x.day == day) x];
    return Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(displayDay(day, AppLocalizations.of(c)),
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
        if (kg != null)
          Pressable(
            onTap: () => _weigh(day, value: kg),
            semanticLabel: 'Peso ${kgText(kg)} kg. Cambiar',
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Peso ${kgText(kg)} kg',
                  style: F.cap.copyWith(color: p.ink2)),
            ),
          ),
        for (final e in d.food[day] ?? const <FoodEntry>[])
          Padding(
            padding: const EdgeInsets.only(top: S.x1),
            child: Text(
                [
                  e.label,
                  if (e.kcal != null) '${e.kcal!.round()} kcal',
                  if (e.proteinG != null) '${e.proteinG!.round()} g de proteína',
                ].join(' · '),
                style: F.cap.copyWith(color: p.ink2)),
          ),
        if (photos.isNotEmpty) ...[
          const SizedBox(height: S.x3),
          Wrap(spacing: S.x2, runSpacing: S.x2, children: [
            for (final x in photos)
              Pressable(
                onTap: () => _open(x),
                semanticLabel:
                    '${x.kind == PhotoKind.peso ? 'Foto de la báscula' : 'Foto de comida'}, ${clock(x.minute)}',
                child: ClipRRect(
                  borderRadius: R.rMd,
                  child: Image.file(File(x.path),
                      width: 88,
                      height: 88,
                      fit: BoxFit.cover,
                      cacheWidth: 264,
                      errorBuilder: (_, _, _) => Container(
                          width: 88,
                          height: 88,
                          color: p.card2,
                          child: Icon(LucideIcons.imageOff,
                              size: 18, color: p.ink3))),
                ),
              ),
          ]),
        ],
      ]),
    );
  }
}

/// Pops the weight to store, 0 to delete the day's, or null for nothing.
class WeightSheet extends StatefulWidget {
  const WeightSheet({super.key, this.shot, this.value, this.canDelete = false});
  final Shot? shot;
  final double? value;
  final bool canDelete;

  @override
  State<WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<WeightSheet> {
  late final _text = TextEditingController(
      text: widget.value == null ? '' : kgText(widget.value!));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final kg = parseKg(_text.text);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            S.x5, S.x5, S.x5, S.x5 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Tu peso', style: F.t2.copyWith(color: p.ink)),
            if (widget.shot != null) ...[
              const SizedBox(height: S.x3),
              ClipRRect(
                borderRadius: R.rLg,
                child: Image.file(File(widget.shot!.path),
                    height: 180,
                    fit: BoxFit.cover,
                    cacheHeight: 540,
                    errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
              const SizedBox(height: S.x2),
              Text(
                  widget.value == null
                      ? 'No he podido leer el número. Escríbelo tú.'
                      : 'He leído ${kgText(widget.value!)} kg. Compruébalo antes de guardar.',
                  style: F.cap.copyWith(color: p.ink2)),
            ],
            const SizedBox(height: S.x3),
            TextField(
              controller: _text,
              autofocus: widget.value == null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: F.n24.copyWith(color: p.ink),
              decoration: const InputDecoration(labelText: 'Peso', suffixText: 'kg'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: S.x4),
            BigButton('Guardar',
                color: C.greenD,
                onTap: kg == null ? null : () => Navigator.of(c).pop(kg)),
            if (widget.canDelete) ...[
              const SizedBox(height: S.x2),
              BigButton('Borrar este peso',
                  soft: true,
                  color: C.red,
                  onTap: () => Navigator.of(c).pop(0.0)),
            ],
          ],
        ),
      ),
    );
  }
}
