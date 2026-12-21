// lib/viewmodels/menu/meal_eater_allergens.dart

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/menu_allergen_trust.dart';

/// What is known about one eater's allergies.
///
/// Another account holder's list is readable only through a share they
/// consented to (BUT-1693); without one the caller must pass [unknown], never
/// an empty list, or the eater would read as safe.
class EaterAllergenSource {
  /// [prefs] null or with nothing tracked: the eater declared no allergies.
  const EaterAllergenSource.known(this.memberId, UserAllergenPreferences? prefs)
    : _prefs = prefs,
      isKnown = true;

  const EaterAllergenSource.unknown(this.memberId)
    : _prefs = null,
      isKnown = false;

  final String memberId;
  final bool isKnown;
  final UserAllergenPreferences? _prefs;
}

/// One eater against one dish.
class EaterAllergenFinding {
  const EaterAllergenFinding._({
    required this.memberId,
    required this.contains,
    required this.unchecked,
    required this.allergiesUnknown,
  });

  final String memberId;

  /// Allergen keys this eater avoids that the dish contains, sorted.
  final List<String> contains;

  /// Allergen keys this eater avoids that the dish could not be checked for,
  /// sorted. Never safe, never called contains.
  final List<String> unchecked;

  /// What this eater avoids is not known, so nothing about them is clear.
  final bool allergiesUnknown;

  bool get hasConflict => contains.isNotEmpty;

  bool get isClear =>
      contains.isEmpty && unchecked.isEmpty && !allergiesUnknown;
}

/// Who eating one meal avoids an allergen its dish contains ("Vilka äter?").
///
/// Judged per allergen by [MenuAllergenTrust], the call the menu filter makes,
/// so the sheet and the calendar cannot disagree about a dish. Built for the
/// whole roster at once; the sheet asks about whoever is ticked right now.
class MealEaterAllergens {
  MealEaterAllergens._(this.judged, this._byMember);

  /// A null [recipe] (not loaded, or deleted) is not judged, and then no
  /// eater is clear.
  factory MealEaterAllergens.check(
    Recipe? recipe,
    Iterable<EaterAllergenSource> eaters,
  ) {
    if (recipe == null) return MealEaterAllergens._(false, const {});
    return MealEaterAllergens._(true, {
      for (final eater in eaters) eater.memberId: _judge(recipe, eater),
    });
  }

  final bool judged;
  final Map<String, EaterAllergenFinding> _byMember;

  /// Null when the dish was not judged or [memberId] was not passed in.
  EaterAllergenFinding? findingFor(String memberId) => _byMember[memberId];

  /// The findings with a conflict among [memberIds], in the order given.
  List<EaterAllergenFinding> conflictsAmong(Iterable<String> memberIds) =>
      memberIds
          .map((id) => _byMember[id])
          .nonNulls
          .where((f) => f.hasConflict)
          .toList();

  /// True only when the dish was judged and every one of [memberIds] was
  /// judged clear. An eater not passed to [check] is not clear.
  bool allClearAmong(Iterable<String> memberIds) =>
      judged && memberIds.every((id) => _byMember[id]?.isClear ?? false);

  static EaterAllergenFinding _judge(
    Recipe recipe,
    EaterAllergenSource eater,
  ) {
    if (!eater.isKnown) {
      return EaterAllergenFinding._(
        memberId: eater.memberId,
        contains: const [],
        unchecked: const [],
        allergiesUnknown: true,
      );
    }
    final contains = <String>[];
    final unchecked = <String>[];
    for (final key in eater._prefs?.trackedAllergens ?? const <String>{}) {
      switch (MenuAllergenTrust.effectiveAllergenStatus(recipe, key)) {
        case TriState.contains:
          contains.add(key);
        case TriState.unknown:
          unchecked.add(key);
        case TriState.free:
          break;
      }
    }
    return EaterAllergenFinding._(
      memberId: eater.memberId,
      contains: List.unmodifiable(contains..sort()),
      unchecked: List.unmodifiable(unchecked..sort()),
      allergiesUnknown: false,
    );
  }
}
