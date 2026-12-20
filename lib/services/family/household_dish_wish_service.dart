import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';

export 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart'
    show
        DishWishRecipe,
        DishWishHeartOutcome,
        DishWishOfflineException,
        DishWishCapReachedException;

/// A household's dish wishes (hushållet del 6b). The 28-day limit and the
/// order live here, so every reader shows and places the same wishes.
///
/// Reads only when asked: never when a week is opened (read budget H-74).
class HouseholdDishWishService extends BaseService {
  HouseholdDishWishService({required HouseholdDishWishRepository repository})
    : _repository = repository;

  final HouseholdDishWishRepository _repository;

  /// The wish ids per household this session knows exist, from the last
  /// [list] and the hearts written since, so a saved week's wished dishes
  /// can be deleted without reading the wishes again.
  final Map<String, Set<String>> _knownIds = {};

  StreamSubscription<WeeklyMenuPlan>? _savedSub;

  @override
  String get serviceName => 'HouseholdDishWishService';

  /// Runs [deleteStandingIn] for every household week on [savedWeeks]
  /// (`WeeklyMenuPlanService.savedHouseholdWeeks`), without holding up the
  /// save; a failure is only logged.
  void followSavedWeeks(Stream<WeeklyMenuPlan> savedWeeks) {
    unawaited(_savedSub?.cancel());
    _savedSub = savedWeeks.listen((week) => unawaited(deleteStandingIn(week)));
  }

  @override
  Future<void> onDispose() async {
    await _savedSub?.cancel();
  }

  /// [householdId]'s wishes not older than [HouseholdDishWish.maxAge], most
  /// hearts first, then the oldest. One query of at most
  /// [HouseholdDishWish.cap] documents. Throws when it cannot be read.
  Future<List<HouseholdDishWish>> list(String householdId) async {
    final wishes = await executeServiceOperation<List<HouseholdDishWish>>(
      () => _repository.list(householdId),
      operationName: 'list',
    );
    if (wishes == null) {
      throw StateError('HouseholdDishWishService.list failed');
    }
    _knownIds[householdId] = {for (final w in wishes) w.id};
    final now = clock.now();
    return HouseholdDishWish.ordered(wishes.where((w) => w.isFresh(now)));
  }

  /// The signed-in user's heart on [recipe]'s wish, on or off; a wish that
  /// does not exist yet is created. Throws [DishWishOfflineException]
  /// offline and [DishWishCapReachedException] when a new wish would go over
  /// the cap; any other failure as [StateError].
  Future<DishWishHeartOutcome> toggleMyHeart(
    String householdId,
    DishWishRecipe recipe,
  ) => _heart(
    householdId,
    recipe,
    () => _repository.toggleMyHeart(householdId, recipe),
    'toggleMyHeart',
  );

  /// "Önska en rätt" for the signed-in user: a new wish, or their heart on
  /// the one that exists. Never takes a heart off. Throws as [toggleMyHeart].
  Future<DishWishHeartOutcome> create(
    String householdId,
    DishWishRecipe recipe,
  ) => _heart(
    householdId,
    recipe,
    () => _repository.addMyHeart(householdId, recipe),
    'create',
  );

  /// "Önska en rätt" by an adult for the child behind [profileId]. Throws as
  /// [toggleMyHeart].
  Future<DishWishHeartOutcome> addChildHeart(
    String householdId,
    DishWishRecipe recipe,
    String profileId,
  ) => _heart(
    householdId,
    recipe,
    () => _repository.addChildHeart(householdId, recipe, profileId),
    'addChildHeart',
  );

  /// The wish ids of the dishes that stand in [householdId]'s saved weeks
  /// from the week of [now] on. Empty when they cannot be read, so a failed
  /// read never costs a suggestion its wishes.
  Future<Set<String>> standingInSavedWeeks(
    String householdId, {
    DateTime? now,
  }) async {
    final weekKey = IsoWeekUtils.weekKeyOf(now ?? clock.now());
    final standing = await executeServiceOperation<Set<String>>(
      () => _repository.dishesInSavedWeeksFrom(householdId, weekKey),
      operationName: 'standingInSavedWeeks',
    );
    return standing ?? const {};
  }

  /// Deletes [wishIds] in one batch. True when the batch went through; a
  /// failure is logged and answered false, never thrown.
  Future<bool> deleteWishes(
    String householdId,
    Iterable<String> wishIds,
  ) async {
    final ids = wishIds.toSet();
    if (ids.isEmpty) return true;
    final done = await executeServiceOperation<bool>(() async {
      await _repository.deleteWishes(householdId, ids);
      return true;
    }, operationName: 'deleteWishes');
    if (done != true) return false;
    _knownIds[householdId]?.removeAll(ids);
    return true;
  }

  /// After [savedWeek], a household week, was saved: deletes the wishes this
  /// session knows of whose dish (recipe owner and recipe id) stands in it,
  /// a hand-placed one included. Returns how many were deleted; a failure
  /// is logged and leaves them for the next suggestion to drop.
  Future<int> deleteStandingIn(WeeklyMenuPlan savedWeek) async {
    final householdId = savedWeek.householdId;
    if (householdId == null) return 0;
    final known = _knownIds[householdId];
    if (known == null || known.isEmpty) return 0;
    final standing = {
      for (final entry in savedWeek.entries)
        if (entry.recipeOwnerId.orEmpty().isNotEmpty &&
            entry.recipeId.isNotEmpty)
          HouseholdDishWish.idFor(entry.recipeOwnerId!, entry.recipeId),
    };
    final ids = known.intersection(standing);
    if (ids.isEmpty) return 0;
    return await deleteWishes(householdId, ids) ? ids.length : 0;
  }

  /// Runs a heart write, letting the two typed exceptions reach the caller
  /// as themselves: the base service would turn them into a plain failure.
  Future<DishWishHeartOutcome> _heart(
    String householdId,
    DishWishRecipe recipe,
    Future<DishWishHeartOutcome> Function() write,
    String operationName,
  ) async {
    Exception? typed;
    final outcome = await executeServiceOperation<DishWishHeartOutcome?>(
      () async {
        try {
          return await write();
        } on DishWishOfflineException catch (e) {
          typed = e;
        } on DishWishCapReachedException catch (e) {
          typed = e;
        }
        return null;
      },
      operationName: operationName,
    );
    final thrown = typed;
    if (thrown != null) throw thrown;
    if (outcome == null) {
      throw StateError('HouseholdDishWishService.$operationName failed');
    }
    final id = HouseholdDishWish.idFor(recipe.ownerId, recipe.recipeId);
    final known = _knownIds.putIfAbsent(householdId, () => <String>{});
    if (outcome == DishWishHeartOutcome.deleted) {
      known.remove(id);
    } else {
      known.add(id);
    }
    return outcome;
  }
}
