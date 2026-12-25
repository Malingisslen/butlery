import 'dart:convert';

import 'package:clock/clock.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping_table.dart';
import 'package:butlery/services/pantry/food_keeping_words.dart';
import 'package:butlery/services/shopping/ingredient_categorizer.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';

/// Whether food at home can still be counted on (BUT-2491): fresh food for
/// [freshDays] days after it was bought or confirmed, everything else until
/// it runs out. One answer for the shopping list and the check-off.
class FoodKeeping {
  const FoodKeeping._();

  /// Fresh food is struck from the list up to and including this day.
  static const int freshDays = 5;

  /// Fresh food older than this is not even uncertain: it is gone.
  static const int uncertainDays = 14;

  static final Set<String> _fresh = _keys(kFreshFoods);
  static final Set<String> _lasting = _keys(kLastingFoods);

  static Set<String> _keys(String table) =>
      const LineSplitter().convert(table).where((k) => k.isNotEmpty).toSet();

  /// Whether [name] is fresh food. The name goes before the id, since a row
  /// can carry the id of the ordinary product; [location] answers only for
  /// food the registry does not know.
  static bool isFresh(
    String name, {
    String? ingredientId,
    PantryLocation? location,
    String? unit,
  }) {
    if (location == PantryLocation.freezer) return false;
    final clean = ShoppingLineCleaner.clean(name).name;
    final key = IngredientIdentity.nameKey(clean);
    // The words first: the key leaves out "fryst", so "fryst spenat" would
    // match the fresh one.
    if (FoodKeepingWords.saysItKeeps(clean) || _lasting.contains(key)) {
      return false;
    }
    if (location != PantryLocation.fridge && _isTinned(unit, clean)) {
      return false;
    }
    if (_fresh.contains(key)) return true;
    if (ingredientId != null) {
      if (_fresh.contains('#$ingredientId')) return true;
      if (_lasting.contains('#$ingredientId')) return false;
    }
    return location == PantryLocation.fridge ||
        _freshAisles.contains(IngredientCategorizer.categorize(clean));
  }

  static const _freshAisles = {
    ShoppingCategory.dairy,
    ShoppingCategory.meat,
    ShoppingCategory.fish,
    ShoppingCategory.fruit,
    ShoppingCategory.veg,
  };

  /// Counted in tins ("bönor", 2 burk). Dairy also comes in a "burk", and
  /// hummus too, so only the aisles that are sold in tins are read as tinned.
  static bool _isTinned(String? unit, String name) =>
      _tins.contains(unit?.trim().toLowerCase()) &&
      _tinnedAisles.contains(IngredientCategorizer.categorize(name));

  static const _tins = {'burk', 'burkar'};
  static const _tinnedAisles = {
    ShoppingCategory.meat,
    ShoppingCategory.fish,
    ShoppingCategory.fruit,
    ShoppingCategory.veg,
    ShoppingCategory.canned,
    ShoppingCategory.dryGoods,
  };

  static bool isFreshItem(PantryItem item) => isFresh(
    item.ingredientName,
    ingredientId: item.ingredientId,
    location: item.location,
    unit: item.unit,
  );

  /// Calendar days since [item] was bought or confirmed, null when that is
  /// not stored. A phone whose clock runs a little ahead gives 0; a date
  /// further ahead than a day says nothing about the age.
  static int? ageInDays(PantryItem item) {
    if (!item.addedAtKnown) return null;
    final now = clock.now();
    final then = item.addedAt.toLocal();
    // Counted in UTC, where every day is 24 hours.
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
    if (days < -1) return null;
    return days < 0 ? 0 : days;
  }

  /// The age of the newest of [items], as the measurement of the rules reads
  /// it: never the exact number of days.
  static String ageBucket(Iterable<PantryItem> items) {
    int? newest;
    for (final item in items) {
      final age = ageInDays(item);
      if (age != null && (newest == null || age < newest)) newest = age;
    }
    return switch (newest) {
      null => 'unknown',
      <= freshDays => '0-5',
      <= uncertainDays => '6-14',
      _ => '15+',
    };
  }

  /// Bought or confirmed within [freshDays].
  static bool isRecent(PantryItem item) {
    final age = ageInDays(item);
    return age != null && age <= freshDays;
  }

  /// Fresh food too old to be counted. A date on the row that has not passed
  /// goes before its age.
  static bool isPastFresh(PantryItem item) =>
      item.expiryDate == null && !isRecent(item) && isFreshItem(item);

  /// Nothing of [item] is counted on: its date has passed, or it is fresh
  /// food that is too old.
  static bool isGone(PantryItem item) =>
      item.expiryStatus == PantryExpiryStatus.expired || isPastFresh(item);

  /// [isPastFresh], but young enough that it may still be there.
  static bool mayStillBeHome(PantryItem item) {
    final age = ageInDays(item);
    return age != null && age <= uncertainDays;
  }

  static const _spoonUnits = {'krm', 'tsk', 'msk'};

  /// Measured from a jar or a bag: the amount says nothing about what is left.
  static bool isSpoonUnit(String unit) =>
      _spoonUnits.contains(unit.trim().toLowerCase());
}
