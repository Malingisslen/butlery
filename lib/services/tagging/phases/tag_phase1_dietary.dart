import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart'
    as static_dietary;
import 'package:butlery/services/tagging/phases/tag_phase1_base.dart';
import 'package:butlery/services/tagging/unsaid_animal.dart';
import 'package:butlery/services/tagging/usual_make.dart';

/// Dietary status calculation for Phase 1.
class Phase1DietaryCalculator {
  /// Calculates dietary status.
  ///
  /// Returns both status map and decision logs.
  static StatusWithDecisions calculate(
    IngredientLookupResult lookup,
    FirebaseTagConfig? firebaseConfig,
  ) {
    final status = <String, TriState>{};
    final decisions = <TagDecision>[];
    final coveragePercent = (lookup.coverage * 100).round();

    final dietaryEntries = firebaseConfig?.dietary.enabledEntries;
    final excludedByKey = <String, List<String>>{};

    if (dietaryEntries != null) {
      for (final dietary in dietaryEntries) {
        excludedByKey[dietary.key] = dietary.excludedProperties;
        _processDietaryEntry(
          lookup: lookup,
          key: dietary.key,
          excludedProperties: dietary.excludedProperties,
          requiredProperties: dietary.requiredProperties.isEmpty
              ? null
              : dietary.requiredProperties,
          requiresFullCoverage: dietary.requiresFullCoverage,
          status: status,
          decisions: decisions,
          coveragePercent: coveragePercent,
        );
      }
    } else {
      AppLogger.warning(
        'Firebase dietary config unavailable - using static fallback. '
            'Admin config changes will not be applied.',
        'Phase1DietaryCalculator',
      );
      for (final dietary in static_dietary.DietaryConfig.all) {
        excludedByKey[dietary.key] = dietary.excludedProperties;
        _processDietaryEntry(
          lookup: lookup,
          key: dietary.key,
          excludedProperties: dietary.excludedProperties,
          requiredProperties: dietary.requiredProperties,
          requiresFullCoverage: dietary.requiresFullCoverage,
          status: status,
          decisions: decisions,
          coveragePercent: coveragePercent,
        );
      }
    }

    _withholdMeatFreeOnUnspecifiedBroth(
      lookup: lookup,
      status: status,
      decisions: decisions,
      excludedByKey: excludedByKey,
    );
    _withholdFreeOnUnsaidAnimal(
      lookup: lookup,
      status: status,
      decisions: decisions,
      excludedByKey: excludedByKey,
    );
    _withholdFreeOnUnknownMake(
      lookup: lookup,
      status: status,
      decisions: decisions,
      excludedByKey: excludedByKey,
    );
    _kosherBrokenByMeatWithMilk(
      lookup: lookup,
      status: status,
      decisions: decisions,
    );

    return StatusWithDecisions(status: status, decisions: decisions);
  }

  /// Rows that name a bouillon or sauce without saying what it is made
  /// from: they may be made on meat or fish whatever properties the row
  /// carries.
  static const Set<String> _unspecifiedBrothNames = {
    'buljong',
    'buljongtärning',
    'buljongpulver',
    'fond',
    'sås',
  };

  static const String _meatProperty = 'meat';
  static const String _dairyProperty = 'dairy';
  static const String _kosherKey = 'kosheranpassad';

  /// An unspecified bouillon or sauce cannot prove a dish free of meat or
  /// fish: every FREE on a key that excludes meat becomes UNKNOWN
  /// (BUT-2572, facit 0d "oklar buljong").
  static void _withholdMeatFreeOnUnspecifiedBroth({
    required IngredientLookupResult lookup,
    required Map<String, TriState> status,
    required List<TagDecision> decisions,
    required Map<String, List<String>> excludedByKey,
  }) {
    final rows = lookup.matched
        .where(
          (i) =>
              _unspecifiedBrothNames.contains(i.swedish.toLowerCase()) &&
              !i.hasProperty(_meatProperty),
        )
        .map((i) => i.swedish)
        .toList();
    if (rows.isEmpty) return;

    for (final entry in excludedByKey.entries) {
      final key = entry.key;
      if (!entry.value.contains(_meatProperty)) continue;
      if (status[key] != TriState.free) continue;
      status[key] = TriState.unknown;
      decisions.removeWhere((d) => d.type == 'dietary' && d.key == key);
      decisions.add(
        TagDecision.dietary(
          key: key,
          result: TriState.unknown,
          reason: 'Unspecified bouillon or sauce - may be made on meat or fish',
          triggeringIngredients: rows,
        ),
      );
    }
  }

  /// "Rökt bog" says no animal, so no diet that leaves one out is proven.
  static void _withholdFreeOnUnsaidAnimal({
    required IngredientLookupResult lookup,
    required Map<String, TriState> status,
    required List<TagDecision> decisions,
    required Map<String, List<String>> excludedByKey,
  }) {
    final rows = UnsaidAnimal.rowsIn(lookup.matched);
    if (rows.isEmpty) return;
    final open = {
      for (final row in lookup.matched) ...UnsaidAnimal.openFor(row),
    };
    for (final entry in excludedByKey.entries) {
      final key = entry.key;
      if (!entry.value.any(open.contains)) continue;
      if (status[key] != TriState.free) continue;
      status[key] = TriState.unknown;
      decisions.removeWhere((d) => d.type == 'dietary' && d.key == key);
      decisions.add(
        TagDecision.dietary(
          key: key,
          result: TriState.unknown,
          reason: UnsaidAnimal.reason,
          triggeringIngredients: rows,
        ),
      );
    }
  }

  /// Bought products where more than 1 in 5 Swedish products carry an excluded
  /// property (e.g. egg, dairy, fish, shellfish) cannot prove a diet FREE
  /// (`UsualMake.openFor`, mirroring `Phase1AllergenCalculator`).
  static void _withholdFreeOnUnknownMake({
    required IngredientLookupResult lookup,
    required Map<String, TriState> status,
    required List<TagDecision> decisions,
    required Map<String, List<String>> excludedByKey,
  }) {
    for (final entry in excludedByKey.entries) {
      final key = entry.key;
      if (status[key] != TriState.free) continue;
      final rows = lookup.matched
          .where((i) => UsualMake.openFor(i).any(entry.value.contains))
          .map((i) => i.swedish)
          .toList();
      if (rows.isEmpty) continue;

      status[key] = TriState.unknown;
      decisions.removeWhere((d) => d.type == 'dietary' && d.key == key);
      decisions.add(
        TagDecision.dietary(
          key: key,
          result: TriState.unknown,
          reason: 'Bought product of unknown make - contents vary by brand',
          triggeringIngredients: rows,
        ),
      );
    }
  }

  /// Meat and milk in the same dish break kosher whatever else the dish
  /// holds (BUT-2572).
  static void _kosherBrokenByMeatWithMilk({
    required IngredientLookupResult lookup,
    required Map<String, TriState> status,
    required List<TagDecision> decisions,
  }) {
    if (!status.containsKey(_kosherKey)) return;
    if (status[_kosherKey] == TriState.contains) return;
    final meat = lookup.matched
        .where((i) => i.hasProperty(_meatProperty))
        .map((i) => i.swedish);
    final milk = lookup.matched
        .where((i) => i.hasProperty(_dairyProperty))
        .map((i) => i.swedish);
    if (meat.isEmpty || milk.isEmpty) return;

    status[_kosherKey] = TriState.contains;
    decisions.removeWhere((d) => d.type == 'dietary' && d.key == _kosherKey);
    decisions.add(
      TagDecision.dietary(
        key: _kosherKey,
        result: TriState.contains,
        reason: 'Meat and milk in the same dish',
        triggeringIngredients: [...meat, ...milk],
      ),
    );
  }

  static void _processDietaryEntry({
    required IngredientLookupResult lookup,
    required String key,
    required List<String> excludedProperties,
    required List<String>? requiredProperties,
    required bool requiresFullCoverage,
    required Map<String, TriState> status,
    required List<TagDecision> decisions,
    required int coveragePercent,
  }) {
    // A matched excluded ingredient decides CONTAINS before coverage is
    // consulted: the unmatched rows cannot un-know it (BUT-2247). Coverage
    // only gates the FREE verdicts below.
    final hasExcluded = lookup.hasAnyProperty(excludedProperties);

    if (hasExcluded) {
      status[key] = TriState.contains;

      final triggers = <String>[];
      for (final prop in excludedProperties) {
        triggers.addAll(
          lookup.matched
              .where((i) => i.hasProperty(prop))
              .map((i) => i.swedish),
        );
      }
      decisions.add(
        TagDecision.dietary(
          key: key,
          result: TriState.contains,
          reason: 'Has excluded property (${excludedProperties.join(", ")})',
          triggeringIngredients: triggers.isNotEmpty ? triggers : null,
        ),
      );
    } else if (requiresFullCoverage && lookup.coverage < 1.0) {
      status[key] = TriState.unknown;
      decisions.add(
        TagDecision.dietary(
          key: key,
          result: TriState.unknown,
          reason: 'Coverage $coveragePercent% < 100% - cannot confirm',
        ),
      );
    } else if (requiredProperties != null) {
      // HIGH-4: PESCETARIAN LOGIC
      // Pescetarian can eat any dish without meat - whether or not it contains fish.
      final hasRequired = lookup.hasAnyProperty(requiredProperties);
      if (hasRequired) {
        status[key] = TriState.free;
        decisions.add(
          TagDecision.dietary(
            key: key,
            result: TriState.free,
            reason:
                'Has required (${requiredProperties.join(", ")}), no excluded',
          ),
        );
      } else {
        // HIGH-4: No fish AND no meat = FREE (vegetarian dishes are pescetarian-compatible)
        status[key] = TriState.free;
        decisions.add(
          TagDecision.dietary(
            key: key,
            result: TriState.free,
            reason:
                'No excluded properties (vegetarian dishes are pescetarian-compatible)',
          ),
        );
      }
    } else {
      status[key] = TriState.free;
      decisions.add(
        TagDecision.dietary(
          key: key,
          result: TriState.free,
          reason: 'No excluded properties at 100% coverage',
        ),
      );
    }
  }
}
