import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/nutrition/nutrition_line_shapes.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

/// One counted ingredient of a recipe line: the foods it may be, in the order
/// the calculator tries them, or a line that adds nothing to the total.
class NutritionReadLine {
  /// The first alternative is the one shown; later ones are tried only when
  /// the earlier ones cannot be counted.
  final List<RecipeIngredient> alternatives;

  /// A line for decoration or brushing that the recipe does not need.
  final bool optional;

  /// [optional] because the recipe says so ("till garnering", "ev."), not
  /// because the line is an alternative or a note in parentheses.
  final bool garnish;

  const NutritionReadLine(
    this.alternatives, {
    this.optional = false,
    this.garnish = false,
  });
}

/// Turns a recipe line as written into the lines the nutrition calculator
/// counts. Lives beside the calculator, not in the shared parser: the recipe
/// reading and the allergen tagging read the same lines for other purposes.
class NutritionLineReader {
  NutritionLineReader._();

  static final _needsReading = RegExp(
    r'\d\s+(?:to|till)\s+\d|\s\+\s|\seller\s|^eller\s|\bknippa\b|\(|:|\s[àá]\s|styck\b|/\s*(?:st|styck|stycke|skiva|bit)\b|\sper\s(?:st|styck|stycke|skiva|bit)\b|[\d½¼¾⅓⅔]\s*[–—‒-]\s*[\d½¼¾⅓⅔]|(?<!\d),\s*\d|^(saft|saften|juice|juicen|skal|rivet|knippa|drygt|knappt|nästan|ungefär|cirka|ca\.?|runt)(?=\s|$)|(^|\s)(eventuellt|ev\.?|valfritt|valfri)(\s|$)|till (pensling|bestrykning|dekoration|dekor|garnering|garnityr)\b|•|\s·\s|\si olika färger\b',
    caseSensitive: false,
  );
  // A cookbook page read by the camera can put a whole row of ingredients on
  // one line, with a dot between them.
  static final _bullet = RegExp(r'\s*•\s*|\s+·\s+');
  static final _dashBeforeAmount = RegExp(r'\s+[-–]\s+(?=[\d½¼¾])');
  static final _optional = RegExp(
    r'(^|\s)(eventuellt|ev\.?|valfritt|valfri)(\s|$)|till (pensling|bestrykning|dekoration|dekor|garnering|garnityr)\b|\(\s*kan (uteslutas|utelämnas)\s*\)',
    caseSensitive: false,
  );
  static final _alternativeTail = RegExp(r'^eller\s', caseSensitive: false);
  static final _wrapped = RegExp(r'^\(([^()]*)\)$');
  static final _containerLead = RegExp(
    r'^(?:[\d½¼¾.,/]+\s+)?(?:[\wåäö]+\s+)?(burk|burkar|paket|pkt|påse|påsar|förp\w*)(?=\s|$)',
    caseSensitive: false,
  );
  // ", 2 dl socker": a second ingredient after a comma, told from a note
  // like ", 8 stora" by its unit or by a name that is not a size or a time.
  static final _commaAmount = RegExp(
    r'(?<!\d),\s*(?=[\d½¼¾][\d½¼¾.,/ ]*\s*(?:(?:dl|msk|tsk|krm|st|g|kg|ml|cl|l|klyft\w*)\s+(?!styck\b)[a-zåäö]|(?!(?:stora|små|medelstora|större|mindre|ca|cirka|timmar|timme|minuter|min|dagar|dygn)(?:\s|$))[a-zåäö]{3,}))',
    caseSensitive: false,
  );
  static final _range = RegExp(
    r'^([\d½¼¾⅓⅔][\d½¼¾⅓⅔.,/ ]*?)\s*[–—‒-]\s*'
    r'((?:\d+ (?=\d+/|[½¼¾⅓⅔]))?[\d½¼¾⅓⅔][\d½¼¾⅓⅔.,/]*)(?=\s|$)',
  );
  static const _containers = {
    'burk',
    'burkar',
    'paket',
    'pkt',
    'påse',
    'påsar',
    'flaska',
    'flaskor',
    'nät',
    'näten',
  };
  static const _pieces = {'bit', 'bitar', 'st', 'stycke', 'stycken'};
  static final _grossAfterComma = RegExp(
    r',\s*(?:ca\.?\s*)?([\d½¼¾.,]+)\s*(g|kg|dl|cl|ml)\b.*$',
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
  // "(400 g), avrunna" and "(à 400 g)": a note may follow the weight, and
  // "à" gives it per container.
  static final _trailingParen = RegExp(
    r'\s*\(\s*(?:ca\.?\s*)?(à\s*)?([\d½¼¾.,]+)\s*(g|kg|dl|ml|cl)\s*\)?\s*(?:,[^()]*)?$',
    caseSensitive: false,
  );
  static final _each = RegExp(
    r'^(?:([\d½¼¾.,]+)\s*(?:st|stycken|bit|bitar|burkar?|paket|pkt|förp\w*|påsar?)?\s+)?(.+?)\s+\(?[àá]\s*(?:ca\.?\s*)?([\d.,]+)\s*(g|gram|ml|dl)\b',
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
    if (structured &&
        !_needsReading.hasMatch(s) &&
        !NutritionLineShapes.needsReading.hasMatch(s)) {
      return [
        NutritionReadLine([entry]),
      ];
    }
    final wrapped = _wrapped.firstMatch(s);
    if (wrapped != null) s = wrapped.group(1)!.trim();
    s = NutritionLineShapes.dropSubstitute(s);
    final noNumber = !RegExp(r'\d').hasMatch(s);
    final garnish = _optional.hasMatch(s);
    final optional =
        garnish || _alternativeTail.hasMatch(s) || noNumber && wrapped != null;
    s = s.replaceFirst(_label, '');
    s = NutritionLineShapes.rewrite(s);
    final bulleted = _bullet.hasMatch(s);
    if (bulleted) {
      s = s.replaceAll(_bullet, ' + ').replaceAll(_dashBeforeAmount, ' + ');
    }
    if (!_containerLead.hasMatch(s)) s = s.replaceAll(_commaAmount, ' + ');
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
      lines.add(NutritionReadLine(alts, optional: optional, garnish: garnish));
    }
    // On a line split at dots a bare amount is dropped.
    if (pendingAmountUnit != null && lines.isNotEmpty && !bulleted) {
      final name = lines.last.alternatives.first.name;
      final extra = _deriveOne('$pendingAmountUnit $name');
      lines.insert(
        0,
        NutritionReadLine([extra], optional: optional, garnish: garnish),
      );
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
      if (i + 1 < segments.length) {
        d = NutritionLineShapes.borrowNoun(d, segments[i + 1]);
      }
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

  static RecipeIngredient _deriveOne(String text) =>
      NutritionLineShapes.finish(_deriveRaw(text), text);

  static RecipeIngredient _deriveRaw(String text) {
    var t = text.trim().replaceFirst(_approx, '');
    t = NutritionLineShapes.cleanNotes(t);
    final shaped = NutritionLineShapes.amountShape(t, text);
    if (shaped != null) return shaped;
    t = NutritionLineShapes.amountFromParen(t);
    t = QuantityParser.normalizeMixedFraction(
      t,
    ).replaceFirstMapped(_range, _midpoint);

    final citrus = _citrus.firstMatch(t);
    if (citrus != null) {
      final fruit = citrus.group(3)!.toLowerCase();
      final parts = '${citrus.group(1)} ${citrus.group(2).orEmpty()}'
          .toLowerCase();
      // Juice of lemon and lime is on the negligible list.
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
          each.group(4)!.toLowerCase() == 'gram'
              ? 'g'
              : each.group(4)!.toLowerCase(),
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
      final amount = _number(trailing.group(2)!);
      if (amount != null) {
        return _make(
          derived.name.trim(),
          text,
          amount,
          trailing.group(3)!.toLowerCase(),
        );
      }
    }
    final gross = _containerGross(t, derived);
    if (gross != null) return gross;
    final clove = RegExp(
      r'^(?:[\wåäö]+\s+)?vitlöksklyft(a|or)(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(derived.name);
    // The import parser may already have filled in "st" for the bare count.
    final pieces = derived.unit == null || derived.unit!.toLowerCase() == 'st';
    if (clove != null && pieces && derived.amount != null) {
      return _make('vitlök', text, derived.amount!, 'klyfta');
    }
    return derived;
  }

  // "1 burk tomater (400 g)": the weight the recipe gives for one container
  // replaces the container, which the food table cannot weigh.
  static RecipeIngredient? _containerGross(String t, RecipeIngredient derived) {
    final unit = derived.unit?.toLowerCase();
    final count = derived.amount;
    // "1 bit rotselleri, ca 200 g": the weight beside the piece is its own.
    if (count == null ||
        unit == null ||
        !(_containers.contains(unit) || _pieces.contains(unit))) {
      return null;
    }
    final paren = _trailingParen.firstMatch(t);
    final perContainer = paren?.group(1) != null;
    // "2 burkar (400 g)" may give the total or one container's weight, so
    // only "à" says which.
    if (count != 1 && !perContainer) return null;
    final comma = _grossAfterComma.firstMatch(t);
    final grams = paren != null
        ? _number(paren.group(2)!)
        : comma == null
        ? null
        : _number(comma.group(1)!);
    final measure = paren?.group(3) ?? comma?.group(2);
    if (grams == null || measure == null) return null;
    final name = StructuredIngredientDeriver.derive(
      t.replaceFirst(_trailingParen, '').replaceFirst(_grossAfterComma, ''),
    ).name.trim();
    // A can holds the canned food: "kikärtor på burk" has a row of its own,
    // and a name without one falls back to the food before "på".
    final canned = unit.startsWith('burk') && !name.contains(' på burk');
    // "(400 g), avrunna": the label weight includes the liquid poured off,
    // taken as 40 %, the share the table's canned beans lose (240 g of 400 g).
    final drained =
        canned && RegExp('avrunn', caseSensitive: false).hasMatch(t);
    return _make(
      canned ? '$name på burk' : name,
      t,
      count * grams * (drained ? 0.6 : 1),
      measure.toLowerCase(),
    );
  }

  static String _midpoint(Match m) {
    double? total(String text) {
      var sum = 0.0;
      for (final token in text.trim().split(RegExp(r'\s+'))) {
        final n = QuantityParser.amountValue(token) ?? _number(token);
        if (n == null) return null;
        sum += n;
      }
      return sum;
    }

    final midpoint = QuantityParser.midpoint(m[0]!);
    if (midpoint != null) {
      return midpoint.toString().replaceFirst(RegExp(r'\.0$'), '');
    }
    final lo = total(m.group(1)!);
    final hi = total(m.group(2)!);
    if (lo == null || hi == null) return m.group(0)!;
    final mid = (lo + hi) / 2;
    return mid == mid.roundToDouble()
        ? mid.round().toString()
        : mid.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }

  static RecipeIngredient _make(
    String name,
    String raw,
    num amount,
    String unit,
  ) => NutritionLineShapes.make(name, raw, amount, unit);

  static double? _number(String text) => NutritionLineShapes.number(text);
}
