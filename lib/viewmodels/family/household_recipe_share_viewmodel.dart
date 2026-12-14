import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';

/// "Dela mina recept med hushållet" in Mitt hushåll (BUT-2561 del 3b).
///
/// Shown only to an adult who plans in a household week: the week scope
/// answers null with the feature flag off, so nothing is read then. The
/// household it changes is the week's household, the one suggestions read.
class HouseholdRecipeShareViewModel extends BaseViewModel {
  HouseholdRecipeShareViewModel({
    HouseholdWeekScope? scope,
    HouseholdRepository? households,
    HouseholdRecipeIndexRepository? index,
    HouseholdRecipePoolService? pool,
    OwnProfileReader? profile,
  }) : _scope = scope ?? ServiceLocator.tryGet<HouseholdWeekScope>(),
       _households = households ?? ServiceLocator.tryGet<HouseholdRepository>(),
       _index =
           index ?? ServiceLocator.tryGet<HouseholdRecipeIndexRepository>(),
       _pool = pool ?? ServiceLocator.tryGet<HouseholdRecipePoolService>(),
       _profile = profile ?? ServiceLocator.tryGet<OwnProfileReader>();

  final HouseholdWeekScope? _scope;
  final HouseholdRepository? _households;
  final HouseholdRecipeIndexRepository? _index;
  final HouseholdRecipePoolService? _pool;
  final OwnProfileReader? _profile;

  String? _householdId;
  bool _sharing = false;
  bool _saving = false;
  bool _saveFailed = false;
  bool _indexPending = false;
  int? _sharedWithMeCount;

  /// Whether the row is shown at all.
  bool get isVisible => _householdId != null;

  /// Whether the person shares their recipes with the household.
  bool get isSharing => _sharing;

  /// A change is on its way to the server; the switch is disabled.
  bool get isSaving => _saving;

  /// The last change did not go through; the switch shows what is stored.
  bool get saveFailed => _saveFailed;

  /// Sharing is on but the server had not finished the first pass; the
  /// recipes reach the others' suggestions within a few minutes.
  bool get indexPending => _indexPending;

  /// How many recipes the other adults share that pass the whole
  /// household's allergens and diets, i.e. can come up in this person's
  /// suggestions. Null when nobody else shares.
  int? get sharedWithMeCount => _sharedWithMeCount;

  Future<void> load() async {
    final scope = _scope;
    final households = _households;
    final user = _profile?.currentUserProfile;
    if (scope == null || households == null || user == null) return;
    if (!user.isAccountAdult) return;
    try {
      final householdId = await scope.householdIdFor(user.uid);
      if (householdId == null || isDisposed) return;
      final household = await households.read(householdId);
      if (household == null || isDisposed) return;
      _householdId = householdId;
      _sharing = household.recipeSharerIds.contains(user.uid);
      final othersShare = household.recipeSharerIds.any(
        (id) => id != user.uid && household.isMember(id),
      );
      notifyListeners();
      // With the household filter off, shared recipes are not suggested.
      if (othersShare && user.useHouseholdAllergens) {
        await _countSharedWithMe(user.uid);
      }
    } catch (e) {
      // The row stays hidden; Mitt hushåll works as before.
      AppLogger.warning('Recipe share row not loaded (${e.runtimeType})');
    }
  }

  Future<void> _countSharedWithMe(String userId) async {
    final pool = _pool;
    final profile = _profile;
    if (pool == null || profile == null) return;
    final shared = await pool.sharedRecipesFor(userId);
    final (prefs, _) = await MenuPoolPrefs.resolveHousehold(profile);
    if (isDisposed) return;
    _sharedWithMeCount = SharedHouseholdPool.admit(
      shared,
      prefs,
      ownIds: const {},
    ).length;
    notifyListeners();
  }

  Future<void> setSharing(bool on) async {
    final householdId = _householdId;
    final index = _index;
    if (householdId == null || index == null || _saving) return;
    final before = _sharing;
    _sharing = on;
    _saving = true;
    _saveFailed = false;
    notifyListeners();
    try {
      final result = await index.setShare(householdId: householdId, on: on);
      if (isDisposed) return;
      _sharing = result.on;
      _indexPending = result.on && !result.indexReady;
      _pool?.invalidate();
    } catch (e) {
      AppLogger.warning('Recipe share change failed (${e.runtimeType})');
      if (isDisposed) return;
      _sharing = before;
      _saveFailed = true;
    }
    _saving = false;
    notifyListeners();
  }
}
