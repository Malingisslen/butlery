import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';

/// "När någon inte äter samma" on Mitt hushåll (BUT-2488 del 5).
class MealFitViewModel extends BaseViewModel {
  MealFitViewModel({
    required this.householdId,
    HouseholdRepository? households,
    OwnProfileReader? profile,
    FeatureFlagService? flags,
    PortionHouseholdReader? reader,
  }) : _households = households ?? ServiceLocator.tryGet<HouseholdRepository>(),
       _profile = profile ?? ServiceLocator.tryGet<OwnProfileReader>(),
       _flags = flags ?? ServiceLocator.tryGet<FeatureFlagService>(),
       _reader = reader ?? ServiceLocator.tryGet<PortionHouseholdReader>();

  final String householdId;
  final HouseholdRepository? _households;
  final OwnProfileReader? _profile;
  final FeatureFlagService? _flags;
  final PortionHouseholdReader? _reader;

  MealFit? _fit;
  bool _saving = false;

  /// The household's choice; null draws nothing (flag off or not read).
  MealFit? get fit => _fit;
  bool get isSaving => _saving;
  bool get mayChange => _profile?.currentUserProfile?.isAccountAdult ?? false;

  Future<void> load() async {
    final households = _households;
    final on = _flags?.isEnabled(FeatureFlags.enablePortionSwaps) ?? false;
    if (households == null || !on) return;
    try {
      final household = await households.read(householdId);
      if (household == null || isDisposed) return;
      _fit = household.mealFit;
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Meal fit row not loaded (${e.runtimeType})');
    }
  }

  /// False when it could not be saved; the stored choice is then shown again.
  Future<bool> choose(MealFit next) async {
    final households = _households;
    final before = _fit;
    if (households == null || before == null || _saving || !mayChange) {
      return true;
    }
    if (next == before) return true;
    _fit = next;
    _saving = true;
    notifyListeners();
    var saved = true;
    try {
      await households.setMealFit(householdId, next);
      _reader?.invalidate();
    } catch (e) {
      AppLogger.warning('Meal fit change failed (${e.runtimeType})');
      saved = false;
      _fit = before;
    }
    if (isDisposed) return saved;
    _saving = false;
    notifyListeners();
    return saved;
  }
}
