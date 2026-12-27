// PULSO — photos of meals and of the scale. They live in the app's private
// folder and nowhere else: no upload, no photo library, no database column.
// The file name IS the record (day, time, kind), so there is no index to lose.
//
// ponytail: not part of the .db export. Zip them alongside if that is missed.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum PhotoKind { comida, peso }

class DiaryPhoto {
  const DiaryPhoto(this.path, this.day, this.minute, this.kind);
  final String path, day; // day is 'YYYY-MM-DD'
  final int minute; // of the local day
  final PhotoKind kind;

  static final _name =
      RegExp(r'^(\d{4}-\d{2}-\d{2})_(\d{2})(\d{2})\d{2}_(comida|peso)\.jpg$');

  /// Null for any file this diary did not name.
  static DiaryPhoto? parse(String path) {
    final m = _name.firstMatch(path.split('/').last);
    if (m == null) return null;
    return DiaryPhoto(path, m[1]!, int.parse(m[2]!) * 60 + int.parse(m[3]!),
        PhotoKind.values.byName(m[4]!));
  }

  static String nameFor(DateTime t, PhotoKind k) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}_${k.name}.jpg';
  }
}

/// A picture that has been taken but not kept yet, and any text read off it.
typedef Shot = ({String path, List<String> text});

class PhotoDiary {
  PhotoDiary._();
  static const _ch = MethodChannel('pulso/photo');

  static Future<Directory> _dir() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/pulso_fotos');

  /// Opens the camera (or the system picker). Null when cancelled. [read] asks
  /// the phone to read the numbers in the picture, on the phone.
  /// Throws [PlatformException] when there is no camera or it is not allowed.
  static Future<Shot?> take({required bool camera, bool read = false}) async {
    final r = await _ch
        .invokeMapMethod<String, dynamic>('take', {'camera': camera, 'read': read});
    final path = r?['path'] as String?;
    if (path == null) return null;
    return (path: path, text: [...((r!['text'] as List?) ?? const []).cast<String>()]);
  }

  static Future<void> keep(Shot s, PhotoKind k, {DateTime? at}) async {
    final d = await _dir();
    await d.create(recursive: true);
    await File(s.path).copy('${d.path}/${DiaryPhoto.nameFor(at ?? DateTime.now(), k)}');
    await discard(s.path);
  }

  static Future<void> discard(String path) async {
    try {
      await File(path).delete();
    } catch (e) {
      debugPrint('photo delete failed: $e');
    }
  }

  /// Oldest first.
  static Future<List<DiaryPhoto>> all() async {
    final d = await _dir();
    if (!await d.exists()) return const [];
    return [
      await for (final f in d.list())
        if (f is File) ?DiaryPhoto.parse(f.path)
    ]..sort((a, b) => a.path.compareTo(b.path));
  }
}

/// The weight on a scale's display, in kg, or null unless exactly one number
/// in the picture can be one. It only pre-fills a field the wearer confirms.
///
/// A decimal is required: a display read without its point ("846") is not
/// guessed at.
double? readScale(List<String> text) {
  final found = <double>{};
  for (final line in text) {
    for (final m in RegExp(r'(?<![\d.,])(\d{2,3})\s?[.,]\s?(\d{1,2})(?![\d.,])')
        .allMatches(line)) {
      final v = double.parse('${m[1]}.${m[2]}');
      if (v >= 30 && v <= 250) found.add(v);
    }
  }
  return found.length == 1 ? found.single : null;
}

/// What was typed, comma or point. Null when it is not a person's weight.
double? parseKg(String s) {
  final v = double.tryParse(s.trim().replaceAll(',', '.'));
  return v == null || v < 30 || v > 250 ? null : v;
}

String kgText(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
