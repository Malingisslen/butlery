// BUT-2490: marks, on the personal calendar, a dish that does not clear the
// allergen demand of the fixed day governing its place. A hand pick is never
// blocked; it is marked, as the household allergen marks do.

import 'dart:async';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_allergen_check.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';

class FixedDayAllergenMarks {
  FixedDayAllergenMarks({
    required List<RecurringDayRule> Function() rules,
    required Future<Lexicon> Function() loadLexicon,
    required Recipe? Function(String recipeId) recipeFor,
    required void Function() onChanged,
  }) : _rules = rules,
       _loadLexicon = loadLexicon,
       _recipeFor = recipeFor,
       _onChanged = onChanged {
    unawaited(_load());
  }

  final List<RecurringDayRule> Function() _rules;
  final Future<Lexicon> Function() _loadLexicon;
  final Recipe? Function(String recipeId) _recipeFor;
  final void Function() _onChanged;

  Lexicon? _lexicon;
  bool _disposed = false;

  Future<void> _load() async {
    try {
      final lexicon = await _loadLexicon();
      if (_disposed) return;
      _lexicon = lexicon;
      _onChanged();
    } catch (e) {
      // No lexicon means no demand can be read, so nothing is marked.
      AppLogger.warning('Fixed-day lexicon unreadable (${e.runtimeType})');
    }
  }

  /// Whether [entry]'s dish is loaded and does not clear the allergen demand
  /// of the active fixed day on its day and meal.
  bool isBroken(WeeklyMenuPlanEntry entry) {
    final lexicon = _lexicon;
    if (lexicon == null) return false;
    final rule = RecurringDayRules.activeAt(_rules(), entry.day, entry.slot);
    if (rule == null) return false;
    final demand = FixedDayAllergenCheck.demandOf(rule, lexicon);
    if (demand.isEmpty) return false;
    final recipe = _recipeFor(entry.recipeId);
    if (recipe == null) return false;
    final cooked = SwappedDish.asCooked(recipe, entry.variants);
    return !cooked.settled ||
        !FixedDayAllergenCheck.satisfies(cooked.recipe, demand);
  }

  void dispose() => _disposed = true;
}
