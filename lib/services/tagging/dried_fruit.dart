import 'package:butlery/models/tagging/ingredient_data.dart';

/// Dried fruit is often sulphured, and the parser drops "torkade" before the
/// registry is asked, so "torkade aprikoser" is read as the fresh fruit. No
/// verdict may say such a row is free of sulfites (BUT-2683, Malin
/// 2026-12-24).
abstract final class DriedFruit {
  /// Laid on the match in place of the drying the match does not say.
  static const property = 'unsaid-drying';

  /// Freeze-dried fruit is not sulphured.
  static final _dried = RegExp(
    '(?<!frys|freeze-|freeze )(?:torka(?:d|t|de)|dried)(?![a-zåäö])',
  );

  static final _saysUnsulphured = RegExp(
    'osvavla|unsul(?:ph|f)ur|sulfitfri|sul(?:ph|f)ite[ -]free',
  );

  /// Rows of the registry's dried-fruit group that are sold without sulfites
  /// as a rule.
  static const _unsulphured = {'dates-fresh', 'dates-medjool', 'coconut-dried'};

  /// [hit], read from [name], marked when it is a fruit and [line] says dried.
  /// [others] are the other names of the line as written: in "apelsin och
  /// torkad timjan" the drying is the thyme's. One that holds [name] itself
  /// ("kyckling med torkade aprikoser") says nothing of whose it is.
  static IngredientData mark(
    String line,
    String name,
    IngredientData hit, {
    Iterable<String> others = const [],
  }) {
    if (!hit.group.startsWith('fruit/')) return hit;
    final written = line.toLowerCase();
    if (_saysUnsulphured.hasMatch(written)) return hit;
    final elsewhere = others
        .map((other) => other.toLowerCase())
        .where((o) => _dried.matchAsPrefix(o) != null && !o.contains(name))
        .length;
    if (_dried.allMatches(written).length <= elsewhere) return hit;
    return hit.copyWith(properties: {...hit.properties, property});
  }

  /// Whether [row] is dried fruit that may hold sulfites.
  static bool mayBeSulphured(IngredientData row) =>
      row.hasProperty(property) ||
      row.group == 'fruit/dried' && !_unsulphured.contains(row.id);
}
