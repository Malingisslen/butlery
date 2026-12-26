import 'package:clock/clock.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/menu/next_week_mark.dart';
import 'package:butlery/services/menu/own_next_week_marks.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

export 'package:butlery/services/menu/next_week_mark.dart';

/// "Ta med nästa vecka" (BUT-2541), for both kinds of planner: with a
/// household it is a dish wish with the person's own heart, without one a
/// date on the person's own recipe (`core.nextWeekAt`), which is one write
/// and no read. The next suggested menu places both (`DishWishPlacement`),
/// and the save that puts the dish in a week ends them.
class NextWeekService extends BaseService {
  NextWeekService({
    required String? Function() currentUserId,
    required bool Function() isAdult,
    required Future<String?> Function(String userId) householdIdFor,
    required HouseholdDishWishService Function() wishes,
    required UnifiedRecipeService Function() recipes,
    required Future<List<Recipe>> Function(String userId) sharedRecipesFor,
  }) : _currentUserId = currentUserId,
       _isAdult = isAdult,
       _householdIdFor = householdIdFor,
       _wishes = wishes,
       _recipes = recipes,
       _sharedRecipesFor = sharedRecipesFor;

  /// `permissionService.currentUserId`: whose heart or recipe it is.
  final String? Function() _currentUserId;
  final bool Function() _isAdult;

  /// The household whose week the person plans in, null for their own.
  final Future<String?> Function(String userId) _householdIdFor;
  final HouseholdDishWishService Function() _wishes;
  final UnifiedRecipeService Function() _recipes;

  /// The recipes other adults share with the household, kept a few minutes.
  final Future<List<Recipe>> Function(String userId) _sharedRecipesFor;

  @override
  String get serviceName => 'NextWeekService';

  /// Whether [recipe] can be asked for next week: the person's own recipe,
  /// and for an adult planning in a household one that is shared with it, as
  /// the sheet "Önska en rätt" offers. No read for the person's own.
  Future<bool> canMark(Recipe recipe) async {
    final me = _currentUserId();
    if (me == null) return false;
    if (_isOwn(recipe, me)) return true;
    if (recipe.isReadOnlyCopy || !_isAdult()) return false;
    try {
      if (await _householdIdFor(me) == null) return false;
      final owner = recipe.ownerUid;
      final shared = await _sharedRecipesFor(me);
      return shared.any((r) => r.id == recipe.id && r.ownerUid == owner);
    } catch (e) {
      AppLogger.warning('Next week offer not known (${e.runtimeType})');
      return false;
    }
  }

  /// Whether the person has asked for [recipe] next week. In a household one
  /// document read, otherwise none.
  Future<bool> isMarked(Recipe recipe) async {
    final me = _currentUserId();
    if (me == null) return false;
    if (_isOwn(recipe, me) && _isFresh(_stored(recipe).nextWeekAt)) return true;
    final owner = _ownerOf(recipe, me);
    if (owner == null) return false;
    try {
      final householdId = await _householdIdFor(me);
      if (householdId == null) return false;
      final wish = await _wishes().wishFor(
        householdId,
        recipeOwnerId: owner,
        recipeId: recipe.id,
      );
      return wish?.hasHeartFrom(me) ?? false;
    } catch (e) {
      AppLogger.warning('Next week mark not read (${e.runtimeType})');
      return false;
    }
  }

  /// Asks for [recipe] next week. Never throws.
  Future<NextWeekMark> mark(Recipe recipe) async {
    final me = _currentUserId();
    final owner = me == null ? null : _ownerOf(recipe, me);
    if (me == null || owner == null) {
      return _ended(NextWeekMarkOutcome.notOffered, recipe.id, recipe.title);
    }
    final String? householdId;
    try {
      householdId = await _householdIdFor(me);
    } catch (e) {
      return _ended(
        e is HouseholdWeekScopeUnknownException
            ? NextWeekMarkOutcome.offline
            : NextWeekMarkOutcome.failed,
        recipe.id,
        recipe.title,
      );
    }
    if (householdId != null) {
      return _wish(householdId, (
        ownerId: owner,
        recipeId: recipe.id,
        title: recipe.title,
      ));
    }
    if (!_isOwn(recipe, me)) {
      return _ended(NextWeekMarkOutcome.notOffered, recipe.id, recipe.title);
    }
    final before = _stored(recipe).nextWeekAt;
    if (_isFresh(before)) {
      return _ended(
        NextWeekMarkOutcome.alreadyMarked,
        recipe.id,
        recipe.title,
        ownerId: me,
      );
    }
    final written = await _recipes().setNextWeekAt(recipe.id, clock.now());
    return NextWeekMark(
      outcome: written
          ? NextWeekMarkOutcome.marked
          : NextWeekMarkOutcome.failed,
      recipeId: recipe.id,
      title: recipe.title,
      ownerId: me,
      previousAt: before,
    );
  }

  /// Takes back that the person asked for [recipe] next week. In a household
  /// only their own heart goes; the wish stays while others want the dish.
  Future<NextWeekUndo> unmark(Recipe recipe) async {
    final me = _currentUserId();
    final owner = me == null ? null : _ownerOf(recipe, me);
    if (me == null || owner == null) return NextWeekUndo.failed;
    try {
      final householdId = await _householdIdFor(me);
      if (householdId != null) {
        final result = await _unheart(householdId, (
          ownerId: owner,
          recipeId: recipe.id,
          title: recipe.title,
        ));
        if (result != NextWeekUndo.undone) return result;
      }
    } catch (e) {
      return e is HouseholdWeekScopeUnknownException
          ? NextWeekUndo.offline
          : NextWeekUndo.failed;
    }
    // A mark from before the person joined the household still counts.
    if (!_isOwn(recipe, me) || _stored(recipe).nextWeekAt == null) {
      return NextWeekUndo.undone;
    }
    return _restore(recipe.id, null);
  }

  /// Ångra for [mark]. A heart or a mark that stood before it is left alone.
  Future<NextWeekUndo> undo(NextWeekMark mark) async {
    if (!mark.created) return NextWeekUndo.undone;
    final owner = mark.ownerId;
    if (owner == null) return NextWeekUndo.failed;
    final householdId = mark.householdId;
    return householdId == null
        ? _restore(mark.recipeId, mark.previousAt)
        : _unheart(householdId, (
            ownerId: owner,
            recipeId: mark.recipeId,
            title: mark.title,
          ));
  }

  /// Whether the dish [entry] of [week] can be asked for next week, without a
  /// read. In a household's week every dish with a known owner can: the
  /// household already eats it. A party's dishes beside its main one cannot:
  /// next week has no party for them.
  bool canMarkEntry(WeeklyMenuPlan week, WeeklyMenuPlanEntry entry) {
    final me = _currentUserId();
    if (me == null || entry.recipeId.isEmpty) return false;
    if (entry.course != null) return false;
    if (week.householdId != null) {
      return entry.recipeOwnerId.orEmpty().isNotEmpty;
    }
    return _ownById(entry.recipeId, me) != null;
  }

  /// Asks for the dish [entry] of [week] next week, as [mark].
  Future<NextWeekMark> markEntry(
    WeeklyMenuPlan week,
    WeeklyMenuPlanEntry entry,
  ) async {
    final me = _currentUserId();
    if (me == null || !canMarkEntry(week, entry)) {
      return _ended(
        NextWeekMarkOutcome.notOffered,
        entry.recipeId,
        entry.recipeTitle,
      );
    }
    final householdId = week.householdId;
    if (householdId == null) return mark(_ownById(entry.recipeId, me)!);
    return _wish(householdId, (
      ownerId: entry.recipeOwnerId!,
      recipeId: entry.recipeId,
      title: entry.recipeTitle,
    ));
  }

  /// The person's own recipes asked for next week, the oldest first: the page
  /// "Önskat till nästa vecka" without a household. From memory.
  List<Recipe> ownMarked() {
    final marked = [
      for (final r in _own())
        if (_isFresh(r.nextWeekAt)) r,
    ];
    marked.sort((a, b) {
      final age = a.nextWeekAt!.compareTo(b.nextWeekAt!);
      return age != 0 ? age : a.id.compareTo(b.id);
    });
    return marked;
  }

  /// The person's own recipes that page can add, by title: not those marked
  /// or already in the week ([plannedRecipeIds]), matching [query].
  List<Recipe> ownOffered({
    Set<String> plannedRecipeIds = const {},
    String query = '',
  }) {
    final offered = RecipeSearchMatcher.filter([
      for (final r in _own())
        if (!_isFresh(r.nextWeekAt) && !plannedRecipeIds.contains(r.id)) r,
    ], query);
    return [...offered]..sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
  }

  Iterable<Recipe> _own() {
    final me = _currentUserId();
    if (me == null) return const [];
    return _recipes().recipes.where((r) => _isOwn(r, me));
  }

  bool _isOwn(Recipe recipe, String me) => OwnNextWeekMarks.isOwn(recipe, me);

  Recipe? _ownById(String recipeId, String me) {
    final recipe = _recipes().getRecipeById(recipeId);
    return recipe != null && _isOwn(recipe, me) ? recipe : null;
  }

  /// The copy the app holds, which a page opened earlier can be behind.
  Recipe _stored(Recipe recipe) =>
      _recipes().getRecipeById(recipe.id) ?? recipe;

  String? _ownerOf(Recipe recipe, String me) {
    if (recipe.isReadOnlyCopy) return null;
    return _isOwn(recipe, me) ? me : recipe.ownerUid;
  }

  static bool _isFresh(DateTime? at) =>
      at != null && clock.now().difference(at) <= HouseholdDishWish.maxAge;

  static NextWeekMark _ended(
    NextWeekMarkOutcome outcome,
    String recipeId,
    String title, {
    String? ownerId,
  }) => NextWeekMark(
    outcome: outcome,
    recipeId: recipeId,
    title: title,
    ownerId: ownerId,
  );

  Future<NextWeekMark> _wish(String householdId, DishWishRecipe recipe) async {
    NextWeekMarkOutcome outcome;
    try {
      outcome = switch (await _wishes().create(householdId, recipe)) {
        DishWishHeartOutcome.unchanged => NextWeekMarkOutcome.alreadyMarked,
        _ => NextWeekMarkOutcome.marked,
      };
    } on DishWishOfflineException {
      outcome = NextWeekMarkOutcome.offline;
    } on DishWishCapReachedException {
      outcome = NextWeekMarkOutcome.full;
    } catch (e) {
      AppLogger.warning('Next week wish not written (${e.runtimeType})');
      outcome = NextWeekMarkOutcome.failed;
    }
    return NextWeekMark(
      outcome: outcome,
      recipeId: recipe.recipeId,
      title: recipe.title,
      ownerId: recipe.ownerId,
      householdId: householdId,
    );
  }

  Future<NextWeekUndo> _unheart(
    String householdId,
    DishWishRecipe recipe,
  ) async {
    try {
      await _wishes().removeMyHeart(householdId, recipe);
      return NextWeekUndo.undone;
    } on DishWishOfflineException {
      return NextWeekUndo.offline;
    } catch (e) {
      AppLogger.warning('Next week wish not taken back (${e.runtimeType})');
      return NextWeekUndo.failed;
    }
  }

  Future<NextWeekUndo> _restore(String recipeId, DateTime? at) async =>
      await _recipes().setNextWeekAt(recipeId, at)
      ? NextWeekUndo.undone
      : NextWeekUndo.failed;
}
