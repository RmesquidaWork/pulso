// PULSO — "¿he acertado?": what the wearer says an activated stretch was.
// Kept on the phone (and in its own full export) so the thresholds can later be
// checked against a person instead of guessed.
import 'dart:convert';

import '../state/prefs.dart';
import 'activation.dart' show ActivationBlock;

enum ActivationAnswer {
  stress('Estrés'),
  coffee('Café'),
  heat('Calor'),
  other('Otra cosa'),
  nothing('Nada');

  const ActivationAnswer(this.label);
  final String label;
}

class ActivationAnswers {
  ActivationAnswers._();
  static const _key = 'pulso.activation_answers';
  static const _keep = 500;

  static Map<int, ActivationAnswer> all() {
    try {
      final j = jsonDecode(Prefs.getString('pulso.activation_answers', '{}'));
      return {
        for (final e in (j as Map).entries)
          int.parse(e.key as String):
              ActivationAnswer.values.byName(e.value as String)
      };
    } catch (_) {
      return {};
    }
  }

  /// Matched by time, not by identity: a later sync can move a stretch's edges
  /// by a minute or two and the answer has to stay on it.
  static ActivationAnswer? of(
      ActivationBlock b, Map<int, ActivationAnswer> all) {
    for (final e in all.entries) {
      if (e.key >= b.from && e.key < b.to) return e.value;
    }
    return null;
  }

  static void set(ActivationBlock b, ActivationAnswer a) {
    final m = all()..removeWhere((t, _) => t >= b.from && t < b.to);
    m[(b.from + b.to) ~/ 2] = a;
    final keys = m.keys.toList()..sort();
    final kept = keys.length > _keep ? keys.sublist(keys.length - _keep) : keys;
    Prefs.setString(_key, jsonEncode({for (final k in kept) '$k': m[k]!.name}));
  }
}
