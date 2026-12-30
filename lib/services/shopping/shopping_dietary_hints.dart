import 'package:flutter/foundation.dart';

import 'package:butlery/services/tagging/config/allergen_config.dart';

/// What the reminder under a shopping row asks of the shopper.
enum ShoppingDietaryHintKind {
  /// A free variant exists on the shelf ("Laktos i hushållet, välj laktosfri").
  chooseFreeVariant,

  /// No free variant to point at, so the shopper reads the pack
  /// ("Innehåller ofta nötter, kolla innehållet").
  checkContents,
}

/// The allergen choices the reminder counts for one viewer, and who may be
/// named for each. A key can be both named and unnamed: Anna shares it under
/// a wording that names her, and the viewer avoids it too.
class HouseholdChoices {
  const HouseholdChoices({
    this.namesByKey = const {},
    this.unnamedKeys = const {},
  });

  /// Choices whose sources may not be named: the viewer's own, children's and
  /// guests' profiles, shares under a wording that does not name the member,
  /// and a member whose name could not be read.
  const HouseholdChoices.unnamed(this.unnamedKeys) : namesByKey = const {};

  /// Choice key → the names of other members who shared it under a wording
  /// that names them (`HouseholdAllergenShare.showsMemberName`).
  final Map<String, Set<String>> namesByKey;
  final Set<String> unnamedKeys;

  Set<String> get keys => {...namesByKey.keys, ...unnamedKeys};

  bool get isEmpty => namesByKey.isEmpty && unnamedKeys.isEmpty;

  HouseholdChoices withUnnamed(Set<String> more) => more.isEmpty
      ? this
      : HouseholdChoices(
          namesByKey: namesByKey,
          unnamedKeys: {...unnamedKeys, ...more},
        );
}

/// One reminder for one household choice on one shopping row.
class ShoppingDietaryHint {
  const ShoppingDietaryHint({
    required this.choiceKey,
    required this.kind,
    this.names = const [],
    this.othersToo = false,
  });

  /// The allergen key as stored in `trackedAllergens` (`laktos`, `nötter`).
  final String choiceKey;
  final ShoppingDietaryHintKind kind;

  /// Who the reminder may name, sorted, at most [maxNames]. Empty means the
  /// reminder names nobody.
  final List<String> names;

  /// Someone besides [names] has this choice too. Only set with [names].
  final bool othersToo;

  static const int maxNames = 3;

  @override
  bool operator ==(Object other) =>
      other is ShoppingDietaryHint &&
      other.choiceKey == choiceKey &&
      other.kind == kind &&
      other.othersToo == othersToo &&
      listEquals(other.names, names);

  @override
  int get hashCode => Object.hash(choiceKey, kind, Object.hashAll(names));

  @override
  String toString() =>
      'ShoppingDietaryHint($choiceKey, ${kind.name}, $names'
      '${othersToo ? ' +others' : ''})';
}

/// The reminders a shopping row gets, decided from the item's name and the
/// ingredient-data properties it resolved to. Deterministic: no AI, no reads.
///
/// A reminder is never a promise about the rows WITHOUT one, which is why an
/// item the ingredient data does not know gets nothing rather than a guess.
abstract final class ShoppingDietaryHints {
  /// Choices whose free variant is an ordinary product to pick instead
  /// (Malin 2026-11-23). Milk protein is not among them: lactose-free milk
  /// still contains it.
  static const freeVariantKeys = {'laktos', 'gluten'};

  /// Choices the household buys on purpose, so a reminder on the steak would
  /// be noise (plan BUT-2494).
  static const ignoredKeys = {'kött', 'fläsk', 'nötkött', 'alkohol'};

  /// [properties] is null when the ingredient data has no match for the item.
  static List<ShoppingDietaryHint> forItem({
    required String itemName,
    required Set<String>? properties,
    required HouseholdChoices householdChoices,
  }) {
    if (properties == null || householdChoices.isEmpty) return const [];
    final name = itemName.toLowerCase();
    final choiceKeys = householdChoices.keys;

    final hits = <AllergenEntry>[
      for (final entry in AllergenConfig.all)
        if (choiceKeys.contains(entry.key) &&
            !ignoredKeys.contains(entry.key) &&
            !_nameSaysFree(name, entry) &&
            entry.triggerProperties.any(properties.contains))
          entry,
    ];
    final hitKeys = {for (final e in hits) e.key};

    return [
      for (final entry in hits)
        if (!_coveredByNarrowerHit(entry, hits) &&
            // Milk allergy outranks lactose: "välj laktosfri" would point a
            // milk-allergic member at a product that still contains milk.
            !(entry.key == 'laktos' && hitKeys.contains('mjölk')))
          _hint(entry.key, householdChoices),
    ];
  }

  static ShoppingDietaryHint _hint(String key, HouseholdChoices choices) {
    final named = (choices.namesByKey[key] ?? const <String>{}).toList()
      ..sort();
    final shown = named.take(ShoppingDietaryHint.maxNames).toList();
    return ShoppingDietaryHint(
      choiceKey: key,
      kind: freeVariantKeys.contains(key)
          ? ShoppingDietaryHintKind.chooseFreeVariant
          : ShoppingDietaryHintKind.checkContents,
      names: shown,
      othersToo:
          shown.isNotEmpty &&
          (named.length > shown.length || choices.unnamedKeys.contains(key)),
    );
  }

  /// Negation immediately before a free-from claim ("ej glutenfri",
  /// "inte laktosfri", "icke mjölkfri", "not glutenfri", "non-glutenfri").
  static final RegExp _negationBefore = RegExp(
    r'(?:^|[^\p{L}])(?:ej|inte|icke|not|non)(?:[\s\-\u2013]+)$',
    unicode: true,
  );

  /// Per choice: "glutenfri" in the name says nothing about lactose, and a
  /// negated claim ("ej glutenfri", "inte laktosfri") never silences the hint.
  static bool _nameSaysFree(String lowerName, AllergenEntry entry) {
    final free = entry.freeTag;
    if (free == null) return false;
    var start = 0;
    while (true) {
      final at = lowerName.indexOf(free, start);
      if (at < 0) return false;
      if (!_negationBefore.hasMatch(lowerName.substring(0, at))) return true;
      start = at + free.length;
    }
  }

  /// `nötter` (tree nut OR peanut) next to a `jordnötter` hit would put two
  /// boxes on the same jar; the narrower one says more.
  static bool _coveredByNarrowerHit(
    AllergenEntry entry,
    List<AllergenEntry> hits,
  ) {
    if (!entry.isCombined) return false;
    final parts = entry.triggerProperties.toSet();
    return hits.any(
      (other) =>
          !other.isCombined && other.triggerProperties.every(parts.contains),
    );
  }
}
