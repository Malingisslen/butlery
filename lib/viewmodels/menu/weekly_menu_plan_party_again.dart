// "Senast ni bjöd" on a party's page (BUT-2546, V-255). A part of the
// week-menu view model because laying the dishes in is one write of the week
// on screen, published and rolled back as its other edits are.
part of 'weekly_menu_plan_viewmodel.dart';

/// A dish of an earlier party whose recipe can be read now.
typedef PartyDishAgain = ({WeeklyMenuPlanEntry was, Recipe recipe});

extension PartyAgain on WeeklyMenuPlanViewModel {
  /// The latest party of the household or person whose week is on screen, or
  /// null when there is none or it could not be read.
  Future<LastParty?> lastParty() async {
    final plan = _plan;
    return plan == null ? null : _service.lastParties.seenFrom(plan);
  }

  /// [last]'s dishes with their recipes as they are now, for the party on
  /// [day]. Another member's recipe is read from them, one read each.
  /// [missing] names those that are gone or may not be read. The main dish is
  /// in neither where a box holds the middag.
  Future<({List<PartyDishAgain> found, List<String> missing})> dishesOfLast(
    LastParty last,
    DayOfWeek day,
  ) async {
    final plan = _plan;
    final found = <PartyDishAgain>[];
    final missing = <String>[];
    for (final dish in last.dishes) {
      if (dish.course == null && (plan?.hasBoxAt(day, dish.slot) ?? false)) {
        continue;
      }
      final recipe =
          _recipeService.libraryRecipeById(dish.recipeId) ??
          await _membersRecipe(plan, dish);
      recipe == null
          ? missing.add(dish.recipeTitle)
          : found.add((was: dish, recipe: recipe));
    }
    return (found: found, missing: missing);
  }

  /// Whether [dish] is another household member's recipe.
  bool isAnotherMembers(WeeklyMenuPlanEntry dish) =>
      _otherOwnerOf(_plan, dish) != null;

  String? _otherOwnerOf(WeeklyMenuPlan? plan, WeeklyMenuPlanEntry dish) =>
      HouseholdRecipeOpener.foreignOwnerOf(
        plan,
        dish,
        _service.overflowTrayOwnerId,
      );

  Future<Recipe?> _membersRecipe(
    WeeklyMenuPlan? plan,
    WeeklyMenuPlanEntry dish,
  ) async {
    final owner = _otherOwnerOf(plan, dish);
    if (owner == null) return null;
    try {
      return await _recipeService.fetchFriendRecipe(
        ownerId: owner,
        recipeId: dish.recipeId,
      );
    } catch (e) {
      AppLogger.warning(
        'A dish of the last party is unread (${e.runtimeType})',
      );
      return null;
    }
  }

  /// Lays [dishes] on the party on [day] of the week [weekId], in one save:
  /// the old main dish in the place of the one there, the others beside it.
  /// Only the recipes come along. Whether they suit whoever eats is asked by
  /// the screen, as for every dish put in by hand. Gives Ångra for
  /// [rewindWeek] once the dishes are on screen, or null when nothing changed:
  /// the party is gone, or has got other dishes meanwhile.
  Future<WeekRewind?> usePartyAgain(
    List<PartyDishAgain> dishes, {
    required DayOfWeek day,
    required String weekId,
  }) async {
    WeeklyMenuPlan? before;
    WeekRewind? rewind;
    final ok = await _answered(
      true,
      (shown) => _writeWeek(
        (now) {
          if (now.id != weekId ||
              !now.isPartyOn(day) ||
              now.partyExtrasOn(day).isNotEmpty) {
            return now;
          }
          before = now;
          return dishes.fold(now, (week, dish) => _laidIn(week, day, dish));
        },
        errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
        onPublished: () {
          rewind = WeekRewind(
            before: before!,
            publishedRevId: _plan?.revId,
            ofOneDish: true,
          );
          shown?.call();
        },
      ),
    );
    return ok ? rewind : null;
  }

  WeeklyMenuPlan _laidIn(
    WeeklyMenuPlan week,
    DayOfWeek day,
    PartyDishAgain dish,
  ) {
    final course = dish.was.course;
    final fresh = _service.newDish(
      plan: week,
      day: day,
      slot: course == null ? MealSlot.middag : MealSlot.ovrigt,
      recipe: dish.recipe,
    );
    // A copy the person kept has an id of its own and is theirs, whoever owned
    // the recipe it was made from.
    final row = dish.recipe.id == dish.was.recipeId
        ? fresh.copyWith(recipeOwnerId: _otherOwnerOf(week, dish.was))
        : fresh;
    if (course != null) {
      return PartyEdits.addCourse(week, day: day, course: course, dish: row);
    }
    if (week.hasBoxAt(day, MealSlot.middag)) return week;
    final there = week.entryAt(day, MealSlot.middag);
    if (there == null) return week.copyWith(entries: [...week.entries, row]);
    return _service.replaceEntryRecipe(
      plan: week,
      entryId: there.id,
      recipeId: row.recipeId,
      recipeTitle: row.recipeTitle,
      recipeImageUrl: row.recipeImageUrl,
      recipeOwnerId: row.recipeOwnerId,
    );
  }
}
