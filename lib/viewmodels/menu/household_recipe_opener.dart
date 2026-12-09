import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';

/// Reads one recipe from another user's collection; null when it is missing or
/// the rules refuse it, a thrown error for anything else (offline included).
typedef HouseholdRecipeReader =
    Future<Recipe?> Function({
      required String ownerId,
      required String recipeId,
    });

sealed class HouseholdRecipeOutcome {
  const HouseholdRecipeOutcome();
}

/// The recipe is read and may be shown, read-only.
class HouseholdRecipeOpened extends HouseholdRecipeOutcome {
  const HouseholdRecipeOpened(this.recipe, this.ownerId);
  final Recipe recipe;
  final String ownerId;
}

/// The week is further ahead than the server grants access for; nothing was
/// read.
class HouseholdRecipeTooFarAhead extends HouseholdRecipeOutcome {
  const HouseholdRecipeTooFarAhead();
}

/// Still missing or refused after the retries.
class HouseholdRecipeNotOpenable extends HouseholdRecipeOutcome {
  const HouseholdRecipeNotOpenable();
}

/// The read failed for a reason other than "not there": offline, unavailable.
class HouseholdRecipeReadFailed extends HouseholdRecipeOutcome {
  const HouseholdRecipeReadFailed();
}

/// Opens a recipe a household member put in the week from their own
/// collection. The recipe is only ever returned, never written to the
/// reader's own recipes.
class HouseholdRecipeOpener {
  HouseholdRecipeOpener({
    required HouseholdRecipeReader read,
    DateTime Function()? now,
    this.retryPause = const Duration(milliseconds: 1500),
  }) : _read = read,
       _now = now ?? DateTime.now;

  /// The server grants a recipe for weeks up to this many ISO weeks ahead.
  static const int grantWeeksAhead = 8;

  /// Reads after the first one when it comes back empty: a dish added a
  /// moment ago may be waiting for its grant to be written.
  static const int retries = 2;

  final HouseholdRecipeReader _read;
  final DateTime Function() _now;
  final Duration retryPause;

  /// The owner to read from, when [entry] on [plan] is another member's recipe
  /// the caller could not find in its own cache; null otherwise.
  static String? foreignOwnerOf(
    WeeklyMenuPlan? plan,
    WeeklyMenuPlanEntry entry,
    String? currentUserId,
  ) {
    final owner = entry.recipeOwnerId;
    if (plan == null || plan.householdId == null) return null;
    if (owner == null || owner.isEmpty || owner == currentUserId) return null;
    return owner;
  }

  /// Whether [weekStart] lies more than [grantWeeksAhead] ISO weeks after the
  /// current week.
  bool isTooFarAhead(DateTime weekStart) {
    final now = _now();
    final thisMonday = _mondayUtc(now);
    final weekMonday = _mondayUtc(weekStart);
    final weeks = weekMonday.difference(thisMonday).inDays ~/ 7;
    return weeks > grantWeeksAhead;
  }

  Future<HouseholdRecipeOutcome> open({
    required WeeklyMenuPlan plan,
    required String ownerId,
    required String recipeId,
    void Function()? onFetching,
  }) async {
    if (isTooFarAhead(plan.weekStartDate)) {
      return const HouseholdRecipeTooFarAhead();
    }
    onFetching?.call();
    try {
      for (var attempt = 0; attempt <= retries; attempt++) {
        if (attempt > 0) await Future<void>.delayed(retryPause);
        final recipe = await _read(ownerId: ownerId, recipeId: recipeId);
        if (recipe != null) return HouseholdRecipeOpened(recipe, ownerId);
      }
    } catch (_) {
      return const HouseholdRecipeReadFailed();
    }
    return const HouseholdRecipeNotOpenable();
  }

  static DateTime _mondayUtc(DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day);
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }
}
