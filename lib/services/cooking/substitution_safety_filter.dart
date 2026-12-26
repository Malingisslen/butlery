import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_dietary.dart';
import 'package:butlery/services/tagging/usual_make.dart';

/// What the ingredient lexicon says about one ingredient line, measured
/// against a set of allergen keys. Sealed, so an exhaustive `switch` has to
/// name [IngredientAllergenUnknown] as a case of its own.
sealed class IngredientAllergenReading {
  const IngredientAllergenReading();
}

/// The line carries a trigger property of every key in [keys], in the order
/// the keys were passed in.
final class IngredientAllergenContains extends IngredientAllergenReading {
  const IngredientAllergenContains(this.keys, {required this.lineIdentified});

  final Set<String> keys;

  /// Every name on the line matched a lexicon row of its own. False when a
  /// trigger came from a dish compound read through its base ingredient
  /// (BUT-2234: "räksallad" through "räka"): the line still contains the
  /// allergen, but substitutes looked up for it are substitutes for the base
  /// ingredient, not for the whole line.
  final bool lineIdentified;
}

/// Every name on the line is a known lexicon row and none of them carries a
/// trigger property of any of the keys.
final class IngredientAllergenClear extends IngredientAllergenReading {
  const IngredientAllergenClear();
}

/// The lexicon could not answer: the name was blank, the lookup failed, a
/// name did not match, a key has no allergen config, a row is marine of an
/// unnamed kind for a marine key, or a row leaves the key open
/// ([UsualMake.mayHold]). Callers show nothing for this line.
final class IngredientAllergenUnknown extends IngredientAllergenReading {
  const IngredientAllergenUnknown();
}

/// Keeps only the substitutes the ingredient lexicon can vouch for against a
/// household's allergen keys, and reads one ingredient line the same way.
///
/// Fails closed: a substitute is kept only when its lookup succeeded, its
/// name was looked up whole, that name matched a lexicon row, and no row
/// carries a trigger property of any key. The trigger properties come from
/// [AllergenConfig], and a row carrying only the generic `seafood` property
/// withholds a clear answer on the marine keys, and one [UsualMake.mayHold] leaves
/// open withholds it on those keys.
class SubstitutionSafetyFilter extends BaseService {
  SubstitutionSafetyFilter({
    required IngredientLookupService lookupService,
    String? Function()? currentUserId,
  }) : _lookupService = lookupService,
       _currentUserId = currentUserId ?? _noUser;

  final IngredientLookupService _lookupService;

  // The tagger looks lines up with the signed-in user's own ingredient rows
  // (TaggingService passes the uid), so the filter does too: a substitute it
  // keeps must not read as CONTAINS once the swapped recipe is retagged.
  final String? Function() _currentUserId;

  static String? _noUser() => null;

  static const Set<String> _marineDetailProperties = {
    'fish',
    'crustacean',
    'mollusc',
  };

  static const String _genericMarineProperty = 'seafood';

  @override
  String get serviceName => 'SubstitutionSafetyFilter';

  /// The [candidates] that are safe for every key in [allergenKeys], in their
  /// original order. With no keys there is nothing to filter against and the
  /// candidates come back unchanged, without a lookup.
  Future<List<IngredientSubstitution>> safeFor({
    required List<IngredientSubstitution> candidates,
    required Set<String> allergenKeys,
  }) async {
    if (allergenKeys.isEmpty) return List.unmodifiable(candidates);
    if (candidates.isEmpty) return const [];

    final kept = <IngredientSubstitution>[];
    for (final candidate in candidates) {
      final read = await lookup(candidate.name);
      if (read == null || !readsWholeName(read, candidate.name)) continue;
      if (readingOf(read, allergenKeys) is IngredientAllergenClear) {
        kept.add(candidate);
      }
    }
    return List.unmodifiable(kept);
  }

  /// [safeFor], and of those the ones that keep every diet in [dietKeys] as
  /// the tagger judges a dish of that food alone; one it cannot say that of is
  /// left out.
  Future<List<IngredientSubstitution>> allowedFor({
    required List<IngredientSubstitution> candidates,
    required Set<String> allergenKeys,
    required Set<String> dietKeys,
  }) async {
    final safe = await safeFor(
      candidates: candidates,
      allergenKeys: allergenKeys,
    );
    if (dietKeys.isEmpty || safe.isEmpty) return safe;
    final kept = <IngredientSubstitution>[];
    for (final candidate in safe) {
      final read = await lookup(candidate.name);
      if (read == null || !readsWholeName(read, candidate.name)) continue;
      final diets = dietsOf(read);
      if (dietKeys.every((k) => diets[k] == TriState.free)) kept.add(candidate);
    }
    return List.unmodifiable(kept);
  }

  /// Which of [allergenKeys] the lexicon rows of [ingredientName] trigger.
  /// [ingredientName] may be a whole recipe line ("2 dl grädde"); the lookup
  /// parses the amount away. With no keys the answer is
  /// [IngredientAllergenClear], without a lookup.
  Future<IngredientAllergenReading> containedKeys({
    required String ingredientName,
    required Set<String> allergenKeys,
  }) async {
    if (allergenKeys.isEmpty) return const IngredientAllergenClear();
    final read = await lookup(ingredientName);
    if (read == null) return const IngredientAllergenUnknown();
    return readingOf(read, allergenKeys);
  }

  /// What the tagger says of a dish of [read]'s food alone, per diet key.
  static Map<String, TriState> dietsOf(IngredientLookupResult read) =>
      Phase1DietaryCalculator.calculate(read, null).status;

  /// [ingredientName], or a whole recipe line, in the lexicon. Null for a
  /// blank name or when the lookup threw.
  Future<IngredientLookupResult?> lookup(String ingredientName) async {
    if (ingredientName.trim().isEmpty) return null;
    return executeServiceOperation<IngredientLookupResult>(
      () => _lookupService.lookupFromRaw([
        ingredientName,
      ], userId: _currentUserId()),
      operationName: 'Ingredient lookup for "$ingredientName"',
      requiresAuth: false,
    );
  }

  /// The parser read [name] as one ingredient under its own name. It can
  /// shorten a compound it does not know to a base it does ("blomkålsgrädde"
  /// is looked up as "blomkål"), and a substitute read that way would be
  /// vouched for under another ingredient's properties.
  static bool readsWholeName(IngredientLookupResult lookup, String name) {
    final lines = lookup.lines;
    if (lines.length != 1 || lines.single.names.length != 1) return false;
    final cleaned = IngredientLookupService.cleanForLookup(name);
    return cleaned.isNotEmpty &&
        IngredientLookupService.cleanForLookup(lines.single.names.single) ==
            cleaned;
  }

  /// What a line already looked up says of [allergenKeys].
  static IngredientAllergenReading readingOf(
    IngredientLookupResult lookup,
    Set<String> allergenKeys,
  ) {
    final contained = <String>{};
    var everyKeyConfigured = true;
    var withheld = false;

    final genericMarine = lookup.matched.any(
      (row) =>
          row.hasProperty(_genericMarineProperty) &&
          !row.hasAnyProperty(_marineDetailProperties),
    );

    final leftOpen = {
      for (final row in lookup.matched) ...UsualMake.mayHold(row),
    };

    for (final key in allergenKeys) {
      final entry = AllergenConfig.getByKey(key);
      if (entry == null) {
        AppLogger.warning(
          'No allergen config for key "$key"; reading withheld',
          'SubstitutionSafetyFilter',
        );
        everyKeyConfigured = false;
        continue;
      }
      final triggers = entry.triggerProperties;
      if (lookup.matched.any((row) => row.hasAnyProperty(triggers))) {
        contained.add(key);
      } else if (genericMarine &&
              triggers.any(_marineDetailProperties.contains) ||
          triggers.any(leftOpen.contains)) {
        withheld = true;
      }
    }

    final lines = lookup.lines;
    // A line is known only when every name on it matched a row of its own,
    // so this also rules out an unmatched name and an empty match.
    final everyLineKnown =
        lines.isNotEmpty && lines.every((line) => line.known);

    if (contained.isNotEmpty) {
      return IngredientAllergenContains(
        contained,
        lineIdentified: everyLineKnown,
      );
    }

    if (!everyLineKnown || !everyKeyConfigured || withheld) {
      return const IngredientAllergenUnknown();
    }
    return const IngredientAllergenClear();
  }
}
