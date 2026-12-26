import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/dish_portions.dart';

/// What the week a suggestion is made for can save on a dish, so the
/// suggestion may take dishes that fit only as cooked (BUT-2483, BUT-2488).
/// Without one the suggestion takes only dishes that fit as written.
class WeekAdmission {
  const WeekAdmission({
    this.householdId,
    this.shared,
    this.swapRoom = 0,
    this.portions,
  });

  /// Null on a person's own week.
  final String? householdId;

  /// On a household's week, what its diner profiles and shares avoid: only
  /// that may cause a choice or a swap there (H-82). Null on a person's own
  /// week.
  final UserAllergenPreferences? shared;

  /// How many swapped rows the week has room for; 0 takes no dish that needs
  /// a swap.
  final int swapRoom;

  /// Who may get a swap on their own portion; null when nobody may.
  final PortionHousehold? portions;
}

/// The swaps a suggestion takes a dish with.
class SuggestedSwap {
  const SuggestedSwap({
    required this.variants,
    required this.freeOf,
    this.householdId,
    this.onPortion = false,
  });

  /// As the week saves them.
  final List<EntryVariant> variants;

  /// Every allergen and diet key the dish must read free of with [variants]
  /// made; where it no longer does, it does not belong in the week. With
  /// [onPortion] only what every portion must be free of; what each person
  /// avoids is worked out where the dish stands.
  final Set<String> freeOf;

  /// The swaps are on one person's portion (BUT-2488 del 5).
  final bool onPortion;

  /// The household whose week it was made for, null for a person's own. In
  /// another week it is not used: a household's takes no swap made for a need
  /// that is not shared there.
  final String? householdId;

  SuggestedSwap inWeekOf(String? householdId) => SuggestedSwap(
    variants: variants,
    freeOf: freeOf,
    householdId: householdId,
    onPortion: onPortion,
  );
}
