import 'package:clock/clock.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/own_allergen_list_base.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// ViewModel for managing user allergen and dietary preferences.
///
/// Controls which allergens and dietary restrictions are displayed
/// on recipe cards and detail views throughout the app.
class AllergenPreferencesViewModel extends BaseViewModel {
  final UserService _userService;

  late UserAllergenPreferences _preferences;
  late OwnAllergenListBase _builtOn;
  bool _hasChanges = false;
  bool _readWhenTaken = false;

  AllergenPreferencesViewModel({UserService? userService})
    : _userService = userService ?? ServiceLocator.get<UserService>() {
    _takeStored();
    _userService.addListener(_followProfile);
  }

  void _takeStored() {
    _preferences = stored;
    _builtOn = OwnAllergenListBase(stored);
    _readWhenTaken = _settingsRead;
    _hasChanges = false;
  }

  /// The menu can add an allergy, and another page withdraw the consent, while
  /// this one lies open underneath. An unsaved edit stays; its save is refused.
  void _followProfile() {
    if (isDisposed || _hasChanges || stored.isSameListAs(_builtOn.list)) return;
    discardChanges();
  }

  @override
  void dispose() {
    _userService.removeListener(_followProfile);
    super.dispose();
  }

  /// What the user has chosen, or nothing. Not `UserService.allergenPreferences`:
  /// that falls back to general defaults the user never ticked, and a save from
  /// this page would store them as the user's own.
  UserAllergenPreferences get stored =>
      _userService.currentUserProfile?.allergenPreferences ??
      UserAllergenPreferences.none;

  /// The stored choices could not be read, so "nothing chosen" would be a
  /// guess; nothing is saved until [reload] has read them. True also when
  /// [preferences] was taken before the read: a tick on that empty list would
  /// replace the real one.
  bool get settingsUnread => !_readWhenTaken || !_settingsRead;

  bool get _settingsRead =>
      _userService.currentUserProfile?.settingsMerged ?? false;

  /// A list, or a consent left standing after the last box was unticked.
  bool get hasStoredChoices => stored.hasAnyPreferences || stored.hasOwnConsent;

  /// Saving now would store choices the user has not consented to storing.
  bool get needsConsentToSave => _preferences.needsOwnConsent;

  void grantConsent() {
    _preferences = _preferences.withOwnConsent(clock.now());
  }

  Future<void> reload() async {
    await _userService.retryLoadProfile();
    if (isDisposed) return;
    discardChanges();
  }

  // Getters
  UserAllergenPreferences get preferences => _preferences;
  bool get hasChanges => _hasChanges;
  Set<String> get trackedAllergens => _preferences.trackedAllergens;
  Set<String> get trackedDietary => _preferences.trackedDietary;
  bool get showOnDetail => _preferences.showOnDetail;
  bool get showCoverage => _preferences.showCoverage;
  bool get includeUnknownInMenu => _preferences.includeUnknownInMenu;

  /// Checks if an allergen is being tracked.
  bool isAllergenTracked(String key) =>
      _preferences.trackedAllergens.contains(key);

  /// Checks if a dietary preference is being tracked.
  bool isDietaryTracked(String key) =>
      _preferences.trackedDietary.contains(key);

  /// Toggles tracking for a specific allergen.
  void toggleAllergen(String key) {
    if (_preferences.trackedAllergens.contains(key)) {
      _preferences = _preferences.untrackAllergen(key);
    } else {
      _preferences = _preferences.trackAllergen(key);
    }
    _hasChanges = true;
    notifyListeners();
  }

  /// Toggles tracking for a specific dietary preference.
  void toggleDietary(String key) {
    if (_preferences.trackedDietary.contains(key)) {
      _preferences = _preferences.untrackDietary(key);
    } else {
      _preferences = _preferences.trackDietary(key);
    }
    _hasChanges = true;
    notifyListeners();
  }

  /// Updates the show on detail setting.
  void setShowOnDetail(bool value) {
    _preferences = _preferences.copyWith(showOnDetail: value);
    _hasChanges = true;
    notifyListeners();
  }

  /// Updates the show coverage setting.
  void setShowCoverage(bool value) {
    _preferences = _preferences.copyWith(showCoverage: value);
    _hasChanges = true;
    notifyListeners();
  }

  /// Updates whether unknown allergen status is included in menu suggestions.
  void setIncludeUnknownInMenu(bool value) {
    _preferences = _preferences.copyWith(includeUnknownInMenu: value);
    _hasChanges = true;
    notifyListeners();
  }

  /// Saves the current preferences to Firestore.
  Future<bool> save() async {
    return executeAsyncVoid(
      () async {
        final success = await _userService.updateAllergenPreferences(
          _preferences,
          builtOn: _builtOn,
        );
        if (success) {
          _hasChanges = false;
        } else {
          // Refused because the list was changed elsewhere: show what is
          // stored. An ordinary failure keeps the edit for another try.
          if (!isDisposed && !stored.isSameListAs(_builtOn.list)) {
            _takeStored();
          }
          throw Exception(
            AppLocale.current.errorCouldNotUpdate(
              AppLocale.current.nounSettings,
            ),
          );
        }
      },
      errorPrefix: AppLocale.current.errorCouldNotUpdateAllergenSettings,
    );
  }

  /// Removes every choice, the consent behind them and the household shares.
  Future<bool> removeAll() async {
    final removed = await _userService.withdrawAllergenConsent();
    if (!isDisposed) discardChanges();
    return removed;
  }

  /// Discards changes and reloads from service.
  void discardChanges() {
    _takeStored();
    notifyListeners();
  }
}
