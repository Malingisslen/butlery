import 'package:butlery/models/household_dish_wish.dart';

/// The recipe a wish is for: its owner, its id and the title kept on the wish.
typedef DishWishRecipe = ({String ownerId, String recipeId, String title});

/// What a heart write did to the wish.
enum DishWishHeartOutcome {
  /// No wish for the recipe existed; one was created with this heart.
  created,

  /// The heart was added to an existing wish.
  hearted,

  /// The heart was taken off; other hearts keep the wish.
  unhearted,

  /// The heart taken off was the last one, so the wish was deleted.
  deleted,

  /// The heart was already there.
  unchanged,
}

/// A wished dish as it stands in a saved household week.
typedef StandingDish = ({
  /// The wish id its recipe has (`{recipeOwnerId}_{recipeId}`).
  String wishId,
  DateTime weekStart,

  /// Whose wish the entry was placed from; null when placed by hand.
  String? proposedBy,

  /// When the entry last changed. Null once that is two days old, or never
  /// known.
  DateTime? changedAt,
});

/// A heart or a new wish needs the server: the write runs in a transaction,
/// which Firestore does not queue offline.
class DishWishOfflineException implements Exception {
  const DishWishOfflineException();

  @override
  String toString() => 'DishWishOfflineException';
}

/// The household already holds [HouseholdDishWish.cap] wishes, so no new one
/// is created.
class DishWishCapReachedException implements Exception {
  const DishWishCapReachedException();

  @override
  String toString() => 'DishWishCapReachedException';
}

/// A household's dish wishes (hushållet del 6), at
/// `households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`.
abstract class HouseholdDishWishRepository {
  /// The household's wishes, one query of at most [HouseholdDishWish.cap]
  /// documents, unordered and unfiltered.
  Future<List<HouseholdDishWish>> list(String householdId);

  /// The signed-in user's heart on [recipe]'s wish, on or off, creating the
  /// wish when there is none. One transaction on the stored wish, so two
  /// people wishing for the same dish at once end on one wish. Throws
  /// [DishWishOfflineException] offline and [DishWishCapReachedException]
  /// when a new wish would go over the cap.
  Future<DishWishHeartOutcome> toggleMyHeart(
    String householdId,
    DishWishRecipe recipe,
  );

  /// The signed-in user's heart on [recipe]'s wish, creating the wish when
  /// there is none; a heart already there is left as it is
  /// ([DishWishHeartOutcome.unchanged]). Throws as [toggleMyHeart].
  Future<DishWishHeartOutcome> addMyHeart(
    String householdId,
    DishWishRecipe recipe,
  );

  /// The signed-in user's heart off the wish for [recipe], deleting the wish
  /// when it was the last one. Never adds a heart: a wish without theirs, or
  /// none at all, is [DishWishHeartOutcome.unchanged]. Throws
  /// [DishWishOfflineException] offline.
  Future<DishWishHeartOutcome> removeMyHeart(
    String householdId,
    DishWishRecipe recipe,
  );

  /// The household's wish for the recipe [recipeId] of [recipeOwnerId], or
  /// null when there is none. One document read.
  Future<HouseholdDishWish?> wishFor(
    String householdId, {
    required String recipeOwnerId,
    required String recipeId,
  });

  /// An adult's heart for the child behind diner profile [profileId] on
  /// [recipe]'s wish, creating the wish when there is none. The rules refuse
  /// it for anyone who is not an adult. Throws as [toggleMyHeart].
  Future<DishWishHeartOutcome> addChildHeart(
    String householdId,
    DishWishRecipe recipe,
    String profileId,
  );

  /// Deletes the wishes [wishIds] in one batch. The rules let an adult delete
  /// any wish.
  Future<void> deleteWishes(String householdId, Iterable<String> wishIds);

  /// The dishes that stand in [householdId]'s saved weeks from week key [fromWeekKey] on, at most
  /// [maxWeeks] weeks. A dish saved without a recipe owner is not matched.
  Future<List<StandingDish>> dishesInSavedWeeksFrom(
    String householdId,
    String fromWeekKey, {
    int maxWeeks,
  });
}
