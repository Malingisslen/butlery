import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart'
    show SavedHouseholdWeek;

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

  StreamSubscription<SavedHouseholdWeek>? _savedSub;

  @override
  String get serviceName => 'HouseholdDishWishService';

  /// Long enough to outlast the Ångra of a suggestion. A deleted wish cannot
  /// be put back: only the people behind the hearts may write them.
  static const Duration fulfilledDelay = Duration(seconds: 30);

  /// The latest saved copy of each household week with a wish waiting out
  /// [fulfilledDelay], and the timers.
  final Map<String, WeeklyMenuPlan> _latest = {};
  final Set<Timer> _waiting = {};

  /// Deletes the wishes this session knows of that a household week on
  /// [savedWeeks] (`WeeklyMenuPlanService.savedHouseholdWeeks`) put in the
  /// week, a hand-placed dish included, [fulfilledDelay] after the save and
  /// only if the dish still stands there. A dish that already stood in the
  /// week leaves its wish alone (BUT-2541). A failure is only logged; that
  /// wish, and one whose delay the app did not live through, is dropped by
  /// the next suggestion ([fulfilledIn]).
  void followSavedWeeks(Stream<SavedHouseholdWeek> savedWeeks) {
    unawaited(_savedSub?.cancel());
    _savedSub = savedWeeks.listen(_onSaved);
  }

  void _onSaved(SavedHouseholdWeek saved) {
    final week = saved.week;
    final householdId = week.householdId;
    if (householdId == null) return;
    if (_latest.containsKey(week.id)) _latest[week.id] = week;
    final known = _knownIds[householdId] ?? const <String>{};
    final ids = known.intersection(_wishIdsOf(saved.added));
    if (ids.isEmpty) return;
    _latest[week.id] = week;
    late final Timer timer;
    timer = Timer(fulfilledDelay, () {
      _waiting.remove(timer);
      final latest = _latest[week.id] ?? week;
      if (_waiting.isEmpty) _latest.clear();
      unawaited(
        deleteWishes(
          householdId,
          ids.intersection(_wishIdsOf(latest.entries)),
        ),
      );
    });
    _waiting.add(timer);
  }

  static Set<String> _wishIdsOf(Iterable<WeeklyMenuPlanEntry> entries) => {
    for (final entry in entries)
      if (entry.recipeOwnerId.orEmpty().isNotEmpty && entry.recipeId.isNotEmpty)
        HouseholdDishWish.idFor(entry.recipeOwnerId!, entry.recipeId),
  };

  @override
  Future<void> onDispose() async {
    for (final timer in _waiting) {
      timer.cancel();
    }
    _waiting.clear();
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

  /// The signed-in user's heart off [recipe]'s wish, for undoing [create].
  /// Never adds one. Throws as [toggleMyHeart].
  Future<DishWishHeartOutcome> removeMyHeart(
    String householdId,
    DishWishRecipe recipe,
  ) => _heart(
    householdId,
    recipe,
    () => _repository.removeMyHeart(householdId, recipe),
    'removeMyHeart',
    unchangedMeansThere: false,
  );

  /// The wish for one recipe, one document read; null when there is none,
  /// it is older than [HouseholdDishWish.maxAge] or it cannot be read.
  Future<HouseholdDishWish?> wishFor(
    String householdId, {
    required String recipeOwnerId,
    required String recipeId,
  }) async {
    final wish = await executeServiceOperation<HouseholdDishWish?>(
      () => _repository.wishFor(
        householdId,
        recipeOwnerId: recipeOwnerId,
        recipeId: recipeId,
      ),
      operationName: 'wishFor',
    );
    if (wish == null || !wish.isFresh(clock.now())) return null;
    (_knownIds[householdId] ??= <String>{}).add(wish.id);
    return wish;
  }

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

  /// The ids of those of [wishes] that a saved week of [householdId], from
  /// the week of [now] on, has taken: the save that took them did not get to
  /// delete them. Empty when the weeks cannot be read, so a failed read never
  /// costs a suggestion its wishes.
  ///
  /// A dish that already stood in the week when it was wished for is not
  /// taken: tonight's dinner can be wished for again (BUT-2541).
  Future<Set<String>> fulfilledIn(
    String householdId,
    Iterable<HouseholdDishWish> wishes, {
    DateTime? now,
  }) async {
    final weekKey = IsoWeekUtils.weekKeyOf(now ?? clock.now());
    final standing = await executeServiceOperation<List<StandingDish>>(
      () => _repository.dishesInSavedWeeksFrom(householdId, weekKey),
      operationName: 'fulfilledIn',
    );
    return {
      for (final wish in wishes)
        if ((standing ?? const <StandingDish>[]).any((d) => _took(d, wish)))
          wish.id,
    };
  }

  static bool _took(StandingDish dish, HouseholdDishWish wish) {
    if (dish.wishId != wish.id) return false;
    // The latest heart: someone may ask for the dish again after it was
    // planned. Null is a write the server has not stamped yet.
    final wishedAt = wish.updatedAt ?? wish.createdAt;
    if (wishedAt == null) return false;
    final changedAt = dish.changedAt;
    if (changedAt != null && !changedAt.isAfter(wishedAt)) return false;
    final week = IsoWeekUtils.weekKeyOf(dish.weekStart);
    if (week.compareTo(IsoWeekUtils.weekKeyOf(wishedAt)) > 0) return true;
    // In the week it was wished in, a later change can be a move of the dish
    // that stood there; only a suggestion stamps it with the wish's person.
    return changedAt != null &&
        dish.proposedBy != null &&
        dish.proposedBy == wish.proposedBy;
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

  /// Runs a heart write, letting the two typed exceptions reach the caller
  /// as themselves: the base service would turn them into a plain failure.
  Future<DishWishHeartOutcome> _heart(
    String householdId,
    DishWishRecipe recipe,
    Future<DishWishHeartOutcome> Function() write,
    String operationName, {
    bool unchangedMeansThere = true,
  }) async {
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
    } else if (outcome != DishWishHeartOutcome.unchanged ||
        unchangedMeansThere) {
      known.add(id);
    }
    return outcome;
  }
}
