part of 'menu_shopping_aggregator.dart';

/// What [recipe] names first on [row] when the list writes something else:
/// another alternative of its choice line, or the row's swap in [cooked].
String? _swappedFrom(
  Recipe recipe,
  Recipe cooked,
  int row,
  String? alternative,
  String nameKey,
) {
  final swapped = cooked.core.ingredients[row] != recipe.core.ingredients[row];
  if (alternative == null && !swapped) return null;
  final first =
      EntryChoices.lineAt(recipe, row)?.alternatives.first.name ??
      (swapped
          ? IngredientQuantity.shoppingLine(
              recipe.structuredIngredients[row],
            ).name
          : null);
  if (first == null) return null;
  final cleaned = ShoppingLineCleaner.clean(first).name;
  return IngredientIdentity.nameKey(cleaned) == nameKey ? null : cleaned;
}

/// BUT-2795: assigns a shared [groupKey] to accumulators that carry the same
/// unambiguous canonical `ingredientId` across different `nameKey`s (e.g. a
/// Swedish and an English recipe asking for the same ingredient) AND share
/// identical free-from, product-mark, and shelf-state attributes. Then merges
/// any same-unit rows that now share a [groupKey].
List<_Accumulator> _groupByCanonicalId(
  Iterable<_Accumulator> rows,
) {
  final list = rows.toList();
  // Propagate an unambiguous id across rows of the same nameKey (e.g. one
  // line with id + one line without id in another unit).
  final idsByName = <String, Set<String>>{};
  for (final row in list) {
    idsByName.putIfAbsent(row.nameKey, () => {}).addAll(row.ingredientIds);
  }

  String? canonicalKeyFor(_Accumulator row) {
    final id =
        row.ingredientId ??
        (idsByName[row.nameKey]?.length == 1
            ? idsByName[row.nameKey]!.single
            : null);
    if (id == null || id.isEmpty) return null;
    return 'id:$id|${_safetySignature(row.displayName, id)}';
  }

  final namesPerCanonical = <String, Set<String>>{};
  for (final row in list) {
    final ck = canonicalKeyFor(row);
    if (ck != null) {
      namesPerCanonical.putIfAbsent(ck, () => {}).add(row.nameKey);
    }
  }

  // Only promote to canonical-id grouping when multiple distinct nameKeys
  // actually meet on the same (ingredientId, safetySignature); single-name
  // rows keep their nameKey so existing same-name disagreement rules (e.g.
  // "bringa" beef vs lamb) remain untouched.
  final byGroupUnit = <String, _Accumulator>{};
  for (final row in list) {
    final ck = canonicalKeyFor(row);
    final groupKey = ck != null && (namesPerCanonical[ck]?.length ?? 0) > 1
        ? ck
        : row.nameKey;
    row.groupKey = groupKey;
    final isCount = PantryUnitFactor.isCount(row.unit);
    final sumUnit = isCount ? '' : row.unit;
    final unitKey = '$groupKey|$sumUnit';
    final existing = byGroupUnit[unitKey];
    if (existing == null) {
      byGroupUnit[unitKey] = row;
    } else {
      if (isCount && row.unit.isNotEmpty) existing.unit = row.unit;
      existing.sourceCount += row.sourceCount;
      existing.placements.addAll(row.placements);
      existing.origins.addAll([row.origins]);
      existing.ingredientIds.addAll(row.ingredientIds);
      existing.allDisplayNames.addAll(row.allDisplayNames);
      if (row.hasAmount) {
        existing.sum = QuantityParser.finiteQuantityOr1(
          existing.sum + row.sum,
          'menu_shopping_aggregator canonical id merge',
        );
        existing.hasAmount = true;
      }
    }
  }
  return byGroupUnit.values.toList();
}

/// Attributes that must match before two differently-named rows with the
/// same `ingredientId` may merge: allergen/free-from marks, plant/brand
/// marks, shelf states (fresh vs dried vs frozen vs smoked vs crushed), and
/// distinct non-default colours (red vs yellow onion, black vs white beans).
/// A state/colour already pinned by [ingredientId] itself (e.g. `white` in
/// `cabbage-white` for "vitkål" + "white cabbage") is ignored.
String _safetySignature(String displayName, String ingredientId) {
  final freeFrom = FreeFromMarks.of(displayName).marks.join(',');
  final product = ProductMarks.join(ProductMarks.of(displayName).marks);
  final idParts = ingredientId.toLowerCase().split('-').toSet();
  final tokens = displayName
      .toLowerCase()
      .split(RegExp(r'[^a-zåäöéèü]+'))
      .where((t) => t.isNotEmpty);
  final shelf = <String>{};
  for (final token in tokens) {
    final tag = _canonicalShelfState[token];
    if (tag != null && !idParts.contains(tag)) shelf.add(tag);
  }
  final sortedShelf = shelf.toList()..sort();
  return '$freeFrom|$product|${sortedShelf.join(',')}';
}

const _canonicalShelfState = {
  // Fresh vs dried vs frozen vs smoked vs crushed (Swedish + English)
  'färsk': 'fresh',
  'färskt': 'fresh',
  'färska': 'fresh',
  'fresh': 'fresh',
  'torkad': 'dried',
  'torkat': 'dried',
  'torkade': 'dried',
  'frystorkad': 'dried',
  'frystorkat': 'dried',
  'frystorkade': 'dried',
  'dried': 'dried',
  'fryst': 'frozen',
  'frysta': 'frozen',
  'djupfryst': 'frozen',
  'djupfrysta': 'frozen',
  'frozen': 'frozen',
  'rökt': 'smoked',
  'rökta': 'smoked',
  'smoked': 'smoked',
  'krossad': 'crushed',
  'krossat': 'crushed',
  'krossade': 'crushed',
  'crushed': 'crushed',
  'passerad': 'pureed',
  'passerat': 'pureed',
  'passerade': 'pureed',
  'inlagd': 'pickled',
  'inlagda': 'pickled',
  'pickled': 'pickled',
  // Distinct product colours (yellow/gul omitted so "lök"/"gul lök"/"yellow onion" match)
  'röd': 'red',
  'röda': 'red',
  'rött': 'red',
  'rödlök': 'red',
  'rödlökar': 'red',
  'red': 'red',
  'grön': 'green',
  'gröna': 'green',
  'grönt': 'green',
  'green': 'green',
  'svart': 'black',
  'svarta': 'black',
  'black': 'black',
  'vit': 'white',
  'vita': 'white',
  'vitt': 'white',
  'white': 'white',
};

/// Picks the first specific aisle across merged Swedish/English display
/// names so an English-first merged row still lands in the right aisle.
String _bestAisle(_Accumulator acc) {
  final primary = ShoppingAisle.of(acc.displayName);
  if (primary != ShoppingCategory.other) return primary;
  for (final name in acc.allDisplayNames) {
    final aisle = ShoppingAisle.of(name);
    if (aisle != ShoppingCategory.other) return aisle;
  }
  return primary;
}

/// BUT-2304: third pass. Rows left sharing a group key (their units are not
/// convertible) fold into the first-seen row; the first row with an amount
/// is primary, later amount-bearing rows become extra amounts. Amount-less
/// rows add nothing visible beyond their source count.
List<_Accumulator> _foldByName(Iterable<_Accumulator> rows) {
  final byName = <String, List<_Accumulator>>{};
  for (final row in rows) {
    byName.putIfAbsent(row.groupKey, () => []).add(row);
  }
  return [
    for (final group in byName.values)
      if (group.length == 1) group.first else _foldGroup(group),
  ];
}

_Accumulator _foldGroup(List<_Accumulator> unordered) {
  // Pass 2 emits unjoinable rows before joined ones; restore first-seen
  // order so the display name and primary amount are deterministic.
  final group = [...unordered]..sort((a, b) => a.order.compareTo(b.order));
  final withAmount = group.where((r) => r.hasAmount).toList();
  final primary = withAmount.isEmpty ? group.first : withAmount.first;
  return _Accumulator(
      displayName: group.first.displayName,
      nameKey: primary.nameKey,
      unit: primary.unit,
      order: group.first.order,
    )
    ..groupKey = primary.groupKey
    ..sum = primary.sum
    ..hasAmount = primary.hasAmount
    ..sourceCount = group.fold(0, (n, r) => n + r.sourceCount)
    ..placements.addAll(group.expand((r) => r.placements))
    ..origins.addAll(group.map((r) => r.origins))
    ..ingredientIds.addAll(group.expand((r) => r.ingredientIds))
    ..allDisplayNames.addAll(group.expand((r) => r.allDisplayNames))
    ..extraAmounts = [
      for (final r in withAmount.skip(1)) (amount: r.sum, unit: r.unit),
    ];
}

/// BUT-1278: second pass that collapses same-name lines whose units share a
/// measurement family (dl+ml, g+kg) into one line, summed in the family base
/// unit and re-displayed in the most readable Swedish unit.
///
/// Lines that can't be reduced to a canonical base (unit-less counts like
/// "st", amount-less lines, unknown units) pass through untouched — they
/// already merged exactly-by-unit-string in the first pass.
Iterable<_Accumulator> _mergeCompatibleUnits(
  Iterable<_Accumulator> accumulators,
  _ConversionCount converted,
) {
  // Keyed by "<nameKey>|<baseUnit>" — only entries with a usable amount AND
  // a recognized family unit are candidates; everything else stays as-is.
  final byBase = <String, _MergeGroup>{};
  final passthrough = <_Accumulator>[];

  for (final acc in accumulators) {
    final canonical = acc.hasAmount
        ? SmartUnitConverter.toCanonicalBase(acc.sum, acc.unit)
        : null;
    if (canonical == null) {
      passthrough.add(acc);
      continue;
    }
    final group = byBase.putIfAbsent(
      '${acc.groupKey}|${canonical.baseUnit}',
      () => _MergeGroup(firstSeen: acc, baseUnit: canonical.baseUnit),
    );
    // BUT-2067: pass 2 needs its own guard, because `toCanonicalBase`
    // MULTIPLIES on the way to the base unit (x100 for dl, x1000 for l and
    // kg). A total that pass 1 passed as finite can overflow right here, and
    // this route needs ONE row rather than two — `RecipeIngredient` parses
    // its amount with a bare `num.tryParse`, so an imported or OCR-read line
    // carries any magnitude it likes into the conversion.
    group.baseQuantity = QuantityParser.finiteQuantityOr1(
      group.baseQuantity + canonical.quantity,
      'menu_shopping_aggregator unit merge',
    );
    group.sourceCount += acc.sourceCount;
    group.placements.addAll(acc.placements);
    group.origins.add(acc.origins);
    group.memberUnits.add(acc.unit);
    group.ingredientIds.addAll(acc.ingredientIds);
    group.allDisplayNames.addAll(acc.allDisplayNames);
  }

  final result = <_Accumulator>[...passthrough];
  for (final group in byBase.values) {
    final joined = group.toAccumulator();
    // P6-U02: a row counts as converted when it was joined with another
    // row and now reads in a unit other than its own ("2 dl + 100 ml blir
    // 3 dl": the 100 ml row is converted).
    if (group.memberUnits.length > 1) {
      converted.value += group.memberUnits
          .where((unit) => unit != joined.unit)
          .length;
    }
    result.add(joined);
  }
  return result;
}
