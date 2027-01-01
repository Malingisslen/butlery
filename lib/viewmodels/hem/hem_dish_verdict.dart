import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

/// What the household's allergens say of the dishes Hem shows (BUT-2761),
/// judged as the week judges them ([WeeklyAllergenMarks]) so the two never
/// disagree.
class HemDishVerdict {
  HemDishVerdict({
    required Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? scope,
    required bool Function()? scopeOn,
    required Recipe? Function(String recipeId) recipeById,
    required void Function() onChanged,
  }) {
    if (scope == null) return;
    _marks = WeeklyAllergenMarks(
      resolve: scope,
      recipeFor: recipeById,
      scopeOn: scopeOn ?? () => false,
      onChanged: () {
        _marks?.refresh(_plan);
        onChanged();
      },
    );
  }

  WeeklyAllergenMarks? _marks;
  WeeklyMenuPlan? _plan;

  /// Judges [plan]'s dishes by the library as it is now; null when Hem shows
  /// no planned dish, which reads nothing. The household is read again only
  /// when who eats has changed, or [afresh]. Until an answer is in, nothing
  /// is said; one that cannot be read leaves every dish unjudged.
  void judge(WeeklyMenuPlan? plan, {bool afresh = false}) {
    _plan = plan;
    if (afresh) _marks?.invalidate();
    _marks?.refresh(plan);
  }

  /// [LunchboxVerdict.unsafe], [LunchboxVerdict.unjudged], or null when there
  /// is nothing to say of [entry].
  LunchboxVerdict? of(WeeklyMenuPlanEntry? entry) =>
      entry == null ? null : _marks?.householdMark(entry.id);

  /// [of] for the box at [at].
  LunchboxVerdict? ofBox(BoxSlot at) {
    final marks = _marks;
    if (marks == null || !marks.isAnswered) return null;
    final verdict = marks.boxVerdict(_plan, at);
    return verdict == LunchboxVerdict.safe ? null : verdict;
  }

  void dispose() => _marks?.dispose();
}
