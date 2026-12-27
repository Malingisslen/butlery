import 'dart:convert';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping_table.dart';
import 'package:butlery/services/pantry/food_keeping_words.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';

/// How many days a food lasts in the fridge from when it is bought, and whether
/// it can be frozen instead (BUT-2545). Not advice on how long it is safe.
class KeepsDays {
  const KeepsDays._();

  static final Map<String, ({int days, bool freezes})> _table = {
    for (final line in const LineSplitter().convert(kKeepsDays))
      if (line.isNotEmpty) ..._entry(line),
  };

  static Map<String, ({int days, bool freezes})> _entry(String line) {
    final words = line.split(' ');
    final freezes = words.last == 'f';
    if (freezes) words.removeLast();
    final days = int.parse(words.removeLast());
    return {words.join(' '): (days: days, freezes: freezes)};
  }

  // The list redraws often and a name key is costly to work out.
  static final Map<(String, String?), ({int days, bool freezes})?> _known = {};

  static const _tins = {'burk', 'burkar'};
  static const _smallSpoons = {'krm', 'tsk'};
  static const _oftenDried = ['dragon', 'mynta'];

  /// Null when the app does not know, or the food keeps.
  static ({int days, bool freezes})? of(
    String name, {
    String? ingredientId,
    String? unit,
    String? category,
  }) {
    final spoon = unit?.trim().toLowerCase();
    if (category == ShoppingCategory.frozen || _tins.contains(spoon)) {
      return null;
    }
    // A spoonful of these is usually the dried jar, unless the name says not.
    final lower = name.toLowerCase();
    if (_smallSpoons.contains(spoon) &&
        _oftenDried.any(lower.contains) &&
        !lower.contains('färsk')) {
      return null;
    }
    return _known.putIfAbsent(
      (name, ingredientId),
      () => _lookUp(name, ingredientId),
    );
  }

  static ({int days, bool freezes})? _lookUp(String name, String? id) {
    final clean = ShoppingLineCleaner.clean(name).name;
    // The words first: the key leaves out "fryst", so "fryst lax" would match
    // the fresh one.
    if (FoodKeepingWords.rulesOutDays(name)) return null;
    final byName = _table[IngredientIdentity.nameKey(clean)];
    if (byName != null) return byName;
    // A row can carry the id of the ordinary product.
    if (id == null || FoodKeepingWords.isCured(clean)) return null;
    return _table['#$id'];
  }
}
