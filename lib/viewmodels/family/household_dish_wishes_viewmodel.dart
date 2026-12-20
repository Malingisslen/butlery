import 'package:clock/clock.dart';

import 'package:butlery/core/errors/contextual_error_engine.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form/contextual_error_handler.dart';

/// A recipe the sheet offers and the wish it would make.
typedef DishWishCandidate = ({Recipe recipe, DishWishRecipe wish});

/// How a heart or a new wish ended; the view words it.
enum DishWishResult { done, offline, full, failed }

/// The household's dish wishes (hushållet del 6b): the subpage under ⋮ in the
/// household week and the sheet "Önska en rätt".
///
/// One read when [load] is called, no listeners, nothing when a week opens
/// (read budget H-74). Names come from [roster], which the week has already
/// read.
class HouseholdDishWishesViewModel extends BaseViewModel
    with ErrorHandlingMixin {
  HouseholdDishWishesViewModel({
    required this.householdId,
    required this.currentUserId,
    required this.isAdult,
    this.roster = const [],
    HouseholdDishWishService? service,
  }) : _service = service;

  final String householdId;
  final String currentUserId;

  /// Only an adult wishes for a child and picks from the household's shared
  /// recipes.
  final bool isAdult;
  final List<HouseholdRosterMember> roster;
  final HouseholdDishWishService? _service;

  List<HouseholdDishWish> _wishes = const [];
  bool _loaded = false;
  String? _actionError;

  HouseholdDishWishService get _wishService =>
      _service ?? ServiceLocator.get<HouseholdDishWishService>();

  /// Most hearts first, then the oldest.
  List<HouseholdDishWish> get wishes => _wishes;

  /// A read has finished; [wishes] is what it found.
  bool get loaded => _loaded;

  /// Why the last heart or wish failed for a reason other than offline or a
  /// full household, worded by the contextual error engine.
  String? get actionError => _actionError;

  /// The household's children without an account, who an adult wishes for.
  List<HouseholdRosterMember> get children => [
    for (final m in roster)
      if (m.isProfile && m.displayName.trim().isNotEmpty) m,
  ];

  Future<void> load() async {
    setLoading(true);
    clearError();
    try {
      final read = await _wishService.list(householdId);
      if (isDisposed) return;
      _wishes = read;
      _loaded = true;
      setLoading(false);
    } catch (e) {
      AppLogger.warning('Dish wishes not read (${e.runtimeType})');
      if (isDisposed) return;
      setError(AppLocale.current.dishWishesLoadFailed);
    }
  }

  bool iHeart(HouseholdDishWish wish) => wish.hasHeartFrom(currentUserId);

  /// "Elsa och Erik" for [wish]: whoever hearted it, the person who wished
  /// first leading, the signed-in person as [you]. Null when no name is
  /// known (everyone has left the roster).
  String? namesFor(
    HouseholdDishWish wish, {
    required String you,
    required String and,
  }) {
    final ids = <String>[];
    final first = wish.proposedBy;
    if (first != null) ids.add(first);
    for (final id in [...wish.votedInBy, ...wish.forProfileIds]) {
      if (!ids.contains(id)) ids.add(id);
    }
    final names = <String>[];
    for (final id in ids) {
      if (id == currentUserId) {
        names.add(you);
        continue;
      }
      for (final m in roster) {
        final name = m.displayName.trim();
        if (m.memberId == id && name.isNotEmpty) names.add(name);
      }
    }
    if (names.isEmpty) return null;
    if (names.length == 1) return names.single;
    return '${names.sublist(0, names.length - 1).join(', ')}$and${names.last}';
  }

  /// The signed-in person's heart on [wish], on or off.
  Future<DishWishResult> toggleHeart(HouseholdDishWish wish) {
    final recipe = (
      ownerId: wish.recipeOwnerId,
      recipeId: wish.recipeId,
      title: wish.recipeTitle,
    );
    return _write(
      () => _wishService.toggleMyHeart(householdId, recipe),
      recipe,
      forProfileId: null,
    );
  }

  /// A new wish for [recipe], or a heart on the one that exists, for the
  /// signed-in person or, for an adult, the child [forProfileId].
  Future<DishWishResult> wish(DishWishRecipe recipe, {String? forProfileId}) =>
      _write(
        () => forProfileId == null
            ? _wishService.create(householdId, recipe)
            : _wishService.addChildHeart(householdId, recipe, forProfileId),
        recipe,
        forProfileId: forProfileId,
      );

  Future<DishWishResult> _write(
    Future<DishWishHeartOutcome> Function() write,
    DishWishRecipe recipe, {
    required String? forProfileId,
  }) async {
    _actionError = null;
    try {
      final outcome = await write();
      if (isDisposed) return DishWishResult.done;
      _apply(outcome, recipe, forProfileId);
      return DishWishResult.done;
    } on DishWishOfflineException {
      return DishWishResult.offline;
    } on DishWishCapReachedException {
      return DishWishResult.full;
    } catch (e) {
      AppLogger.warning('Dish wish write failed (${e.runtimeType})');
      _actionError = await ContextualErrorHandler.generateContextualError(
        errorType: classifyError(e),
        actionContext: UserActionContext.dataSync,
      );
      return DishWishResult.failed;
    }
  }

  void _apply(
    DishWishHeartOutcome outcome,
    DishWishRecipe recipe,
    String? forProfileId,
  ) {
    final id = HouseholdDishWish.idFor(recipe.ownerId, recipe.recipeId);
    final existing = _wishes.where((w) => w.id == id).firstOrNull;
    final heart = forProfileId ?? currentUserId;
    HouseholdDishWish? next;
    switch (outcome) {
      case DishWishHeartOutcome.deleted:
        next = null;
      case DishWishHeartOutcome.unchanged:
        next = existing;
      case DishWishHeartOutcome.unhearted:
        next = existing == null ? null : _withHeart(existing, heart, false);
      case DishWishHeartOutcome.hearted:
      case DishWishHeartOutcome.created:
        next = existing == null
            ? HouseholdDishWish(
                id: id,
                recipeId: recipe.recipeId,
                recipeOwnerId: recipe.ownerId,
                recipeTitle: recipe.title,
                proposedBy: currentUserId,
                votedInBy: forProfileId == null ? [currentUserId] : const [],
                forProfileIds: forProfileId == null ? const [] : [forProfileId],
                createdAt: clock.now(),
              )
            : _withHeart(existing, heart, true, profile: forProfileId != null);
    }
    _wishes = HouseholdDishWish.ordered([
      for (final w in _wishes)
        if (w.id != id) w,
      ?next,
    ]);
    notifyListeners();
  }

  HouseholdDishWish _withHeart(
    HouseholdDishWish wish,
    String heart,
    bool on, {
    bool profile = false,
  }) {
    List<String> change(List<String> ids) => on
        ? (ids.contains(heart) ? ids : [...ids, heart])
        : [
            for (final i in ids)
              if (i != heart) i,
          ];
    final isProfileHeart = profile || wish.forProfileIds.contains(heart);
    return HouseholdDishWish(
      id: wish.id,
      recipeId: wish.recipeId,
      recipeOwnerId: wish.recipeOwnerId,
      recipeTitle: wish.recipeTitle,
      proposedBy: wish.proposedBy,
      votedInBy: isProfileHeart ? wish.votedInBy : change(wish.votedInBy),
      forProfileIds: isProfileHeart
          ? change(wish.forProfileIds)
          : wish.forProfileIds,
      contributorUserIds: wish.contributorUserIds,
      createdAt: wish.createdAt,
      updatedAt: wish.updatedAt,
    );
  }

  /// Wish ids (owner and recipe) of the dishes already in [plan], the signed-in
  /// person's own dishes carrying no owner.
  static Set<String> plannedIds(WeeklyMenuPlan? plan, String me) => {
    for (final e in plan?.entries ?? const <WeeklyMenuPlanEntry>[])
      if (e.recipeId.isNotEmpty)
        HouseholdDishWish.idFor(
          (e.recipeOwnerId?.isNotEmpty ?? false) ? e.recipeOwnerId! : me,
          e.recipeId,
        ),
  };

  /// What the sheet offers: the person's own recipes, and for an adult the
  /// household's shared ones, without a dish already in the week ([planned]),
  /// matching [query], by title.
  List<DishWishCandidate> candidates({
    required Iterable<Recipe> own,
    Iterable<Recipe> shared = const [],
    Set<String> planned = const {},
    String query = '',
  }) {
    final seen = <String>{};
    final offered = <Recipe>[];
    final owners = <Recipe, String>{};
    void take(Iterable<Recipe> recipes, {required bool mine}) {
      for (final r in recipes) {
        final owner = mine ? currentUserId : r.ownerUid;
        if (owner == null) continue;
        final id = HouseholdDishWish.idFor(owner, r.id);
        if (planned.contains(id) || !seen.add(id)) continue;
        offered.add(r);
        owners[r] = owner;
      }
    }

    take(own, mine: true);
    if (isAdult) take(shared, mine: false);
    final found = RecipeSearchMatcher.filter(offered, query);
    found.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    return [
      for (final r in found)
        (
          recipe: r,
          wish: (
            ownerId: owners[r]!,
            recipeId: r.id,
            title: HouseholdDishWish.clampTitle(r.title),
          ),
        ),
    ];
  }
}
