import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

/// One counted ingredient of a recipe line: the foods it may be, in the order
/// the calculator tries them, or a line that adds nothing to the total.
class NutritionReadLine {
  /// The first alternative is the one shown; later ones are tried only when
  /// the earlier ones cannot be counted.
  final List<RecipeIngredient> alternatives;

  /// A line for decoration or brushing that the recipe does not need.
  final bool optional;

  const NutritionReadLine(this.alternatives, {this.optional = false});
}

/// Turns a recipe line as written into the lines the nutrition calculator
/// counts. Lives beside the calculator, not in the shared parser: the recipe
/// reading and the allergen tagging read the same lines for other purposes.
class NutritionLineReader {
  NutritionLineReader._();

  static final _needsReading = RegExp(
    r'\s\+\s|\seller\s|\bknippa\b|\(|:|\sà\s|^(saft|saften|juice|juicen|skal|rivet|knippa|drygt|knappt|nästan|ungefär|cirka|ca\.?|runt)(?=\s|$)|(^|\s)(eventuellt|ev\.?|valfritt|valfri)(\s|$)|till (pensling|bestrykning|dekoration|dekor|garnering|garnityr)\b',
    caseSensitive: false,
  );
  static final _optional = RegExp(
    r'(^|\s)(eventuellt|ev\.?|valfritt|valfri)(\s|$)|till (pensling|bestrykning|dekoration|dekor|garnering|garnityr)\b',
    caseSensitive: false,
  );
  static final _label = RegExp(r'^[^:\d(]{2,40}:\s*(?=\S)');
  static final _approx = RegExp(
    r'^(drygt|knappt|nästan|ungefär|cirka|ca\.?|runt|ungefär)\s+',
    caseSensitive: false,
  );
  static final _amountOnly = RegExp(
    r'^[\d½¼¾.,/]+\s*(dl|msk|tsk|krm|g|kg|ml|cl|l)$',
    caseSensitive: false,
  );
  static final _plus = RegExp(r'\s+\+\s+');
  static final _or = RegExp(r'\s+eller\s+|\(\s*eller\s+', caseSensitive: false);
  static final _generic = RegExp(
    r'^(annan|andra|annat|något|valfri|valfritt|motsvarande)(?=\s|$)',
    caseSensitive: false,
  );
  static final _citrus = RegExp(
    r'^(?:[\wåäö]+\s+)?(skal[\wåäö]*|saft[\wåäö]*|juice[\wåäö]*)(?:\s+och\s+(skal[\wåäö]*|saft[\wåäö]*))?\s+(?:av|från)\s+(?:[\d½¼¾.,/]*\s*)?(?:[\wåäö]+\s+)*?(citron|lime|apelsin)[\wåäö]*',
    caseSensitive: false,
  );
  static final _leadingParen = RegExp(
    r'^\(\s*(?:ca\.?\s*)?([\d½¼¾.,]+)\s*(g|kg|dl|ml|cl|l)\s*\)\s*(.+)$',
    caseSensitive: false,
  );
  static final _trailingParen = RegExp(
    r'\s*\(\s*(?:ca\.?\s*)?([\d½¼¾.,]+)\s*(g|kg|dl|ml)\s*\)?\s*$',
    caseSensitive: false,
  );
  static final _each = RegExp(
    r'^(?:([\d½¼¾.,]+)\s*(?:st|stycken|burkar?|paket|pkt|förp\w*|påsar?)?\s+)?(.+?)\s+à\s*([\d.,]+)\s*(g|ml|dl)\b',
    caseSensitive: false,
  );
  static final _bunch = RegExp(
    r'^(?:([\d½¼¾.,/]+)\s+)?(?:en\s+|ett\s+)?(?:knippa|knippe|knippor)\s+(.+)$',
    caseSensitive: false,
  );

  static List<NutritionReadLine> read(RecipeIngredient entry) {
    var s = entry.raw.trim();
    if (s.isEmpty) {
      return [
        NutritionReadLine([entry]),
      ];
    }
    // A line already split into amount, unit and name is trusted unless its
    // text shows one of the shapes this reader exists for.
    final structured = entry.amount != null || entry.unit != null;
    if (structured && !_needsReading.hasMatch(s)) {
      return [
        NutritionReadLine([entry]),
      ];
    }
    final optional = _optional.hasMatch(s);
    s = s.replaceFirst(_label, '');
    final lines = <NutritionReadLine>[];
    String? pendingAmountUnit;
    final parts = s.split(_plus);
    for (var i = 0; i < parts.length; i++) {
      final alts = _alternatives(parts[i].trim());
      if (alts.isEmpty) continue;
      // "2 dl + 2 msk parmesan": the first part has no name of its own.
      if (alts.first.name.trim().isEmpty ||
          _amountOnly.hasMatch(parts[i].trim())) {
        pendingAmountUnit = parts[i].trim();
        continue;
      }
      lines.add(NutritionReadLine(alts, optional: optional));
    }
    if (pendingAmountUnit != null && lines.isNotEmpty) {
      final name = lines.last.alternatives.first.name;
      final extra = _deriveOne('$pendingAmountUnit $name');
      lines.insert(0, NutritionReadLine([extra], optional: optional));
    }
    return lines.isEmpty
        ? [
            NutritionReadLine([entry]),
          ]
        : lines;
  }

  static List<RecipeIngredient> _alternatives(String part) {
    final segments = part
        .split(_or)
        .map((s) => s.replaceAll(RegExp(r'\)\s*$'), '').trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final result = <RecipeIngredient>[];
    for (var i = 0; i < segments.length; i++) {
      if (i > 0 && _generic.hasMatch(segments[i])) continue;
      var d = _deriveOne(segments[i]);
      final first = result.isEmpty ? null : result.first;
      if (first != null && d.amount == null && first.amount != null) {
        d = RecipeIngredient(
          name: d.name,
          raw: d.raw,
          amount: first.amount,
          unit: first.unit,
        );
      }
      result.add(d);
    }
    return result;
  }

  static RecipeIngredient _deriveOne(String text) {
    var t = text.trim().replaceFirst(_approx, '');

    final citrus = _citrus.firstMatch(t);
    if (citrus != null) {
      final fruit = citrus.group(3)!.toLowerCase();
      final parts = '${citrus.group(1)} ${citrus.group(2).orEmpty()}'
          .toLowerCase();
      // Juice of lemon and lime is on the negligible list; orange juice has
      // no entry, so a line naming both counts as the peel.
      final peel =
          parts.contains('skal') &&
          (fruit == 'apelsin' ||
              !parts.contains('saft') && !parts.contains('juice'));
      return _make(peel ? '${fruit}skal' : '${fruit}saft', text, 1, 'st');
    }
    final lead = _leadingParen.firstMatch(t);
    if (lead != null) {
      t = '${lead.group(1)} ${lead.group(2)} ${lead.group(3)}';
    }
    final each = _each.firstMatch(t);
    if (each != null) {
      final count = each.group(1) == null ? 1.0 : _number(each.group(1)!);
      final per = _number(each.group(3)!);
      if (count != null && per != null) {
        return _make(
          each.group(2)!.trim(),
          text,
          count * per,
          each.group(4)!.toLowerCase(),
        );
      }
    }
    final bunch = _bunch.firstMatch(t);
    if (bunch != null) {
      final count = bunch.group(1) == null ? 1.0 : _number(bunch.group(1)!);
      return _make(bunch.group(2)!.trim(), text, count ?? 1, 'knippe');
    }

    final trailing = _trailingParen.firstMatch(t);
    final derived = StructuredIngredientDeriver.derive(
      trailing == null ? t : t.replaceFirst(_trailingParen, ''),
    );
    if (trailing != null && derived.amount == null) {
      final amount = _number(trailing.group(1)!);
      if (amount != null) {
        return _make(
          derived.name.trim(),
          text,
          amount,
          trailing.group(2)!.toLowerCase(),
        );
      }
    }
    final clove = RegExp(
      r'^vitlöksklyft(a|or)\b',
      caseSensitive: false,
    ).firstMatch(derived.name);
    if (clove != null && derived.unit == null && derived.amount != null) {
      return _make('vitlök', text, derived.amount!, 'klyfta');
    }
    return derived;
  }

  static RecipeIngredient _make(
    String name,
    String raw,
    num amount,
    String unit,
  ) => RecipeIngredient(name: name, raw: raw, amount: amount, unit: unit);

  static double? _number(String text) {
    var t = text.trim();
    const fractions = {'½': 0.5, '¼': 0.25, '¾': 0.75};
    var extra = 0.0;
    for (final e in fractions.entries) {
      if (t.contains(e.key)) {
        extra = e.value;
        t = t.replaceAll(e.key, '');
      }
    }
    if (t.isEmpty) return extra == 0 ? null : extra;
    final slash = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(t);
    if (slash != null) {
      final d = double.parse(slash.group(2)!);
      return d == 0 ? null : double.parse(slash.group(1)!) / d + extra;
    }
    final base = double.tryParse(t.replaceAll(',', '.'));
    return base == null ? null : base + extra;
  }
}
