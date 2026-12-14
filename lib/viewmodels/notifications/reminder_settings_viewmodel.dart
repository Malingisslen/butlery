import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// The planning reminder's choices for the signed-in account: the section in
/// notification settings and the one-time offer after the first menu share it.
class ReminderSettingsViewModel extends BaseViewModel {
  ReminderSettingsViewModel({
    required LocalReminderService service,
    required String? Function() userId,
    required bool Function() flagOn,
  }) : _service = service,
       _userId = userId,
       _flagOn = flagOn;

  /// Over the app's own services; null when they are not registered.
  static ReminderSettingsViewModel? tryFromLocator() {
    final service = ServiceLocator.tryGet<LocalReminderService>();
    final users = ServiceLocator.tryGet<OwnProfileReader>();
    if (service == null || users == null) return null;
    return ReminderSettingsViewModel(
      service: service,
      userId: () => users.currentUserProfile?.uid,
      flagOn: () =>
          ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
            FeatureFlags.enablePlanningReminder,
          ) ??
          false,
    );
  }

  final LocalReminderService _service;
  final String? Function() _userId;
  final bool Function() _flagOn;

  ReminderSettings _settings = const ReminderSettings();
  ReminderSettings get settings => _settings;

  bool _loaded = false;
  bool get loaded => _loaded;

  /// The phone refused the notification question during this session.
  bool _permissionRefused = false;
  bool get permissionRefused => _permissionRefused;

  /// Off on web, behind the Remote Config switch, and with nobody signed in.
  bool get available => _service.isSupported && _flagOn() && _userId() != null;

  Future<void> load() async {
    final uid = _userId();
    if (uid == null || isDisposed) return;
    final read = await _service.settingsFor(uid);
    if (isDisposed) return;
    _settings = read;
    _loaded = true;
    notifyListeners();
  }

  /// Turning on asks the phone first; a refusal leaves the reminder off.
  /// Returns whether it ended up on.
  Future<bool> setEnabled(bool on) async {
    if (!on) {
      await _save(_settings.copyWith(planningEnabled: false));
      return false;
    }
    final granted = await _service.requestPermission();
    if (isDisposed) return false;
    _permissionRefused = !granted;
    await _save(_settings.copyWith(planningEnabled: granted));
    return granted;
  }

  Future<void> setWeekday(int weekday) =>
      _save(_settings.copyWith(weekday: weekday));

  Future<void> setTime(int hour, int minute) =>
      _save(_settings.copyWith(hour: hour, minute: minute));

  /// The offer is shown once per account on this device, never when the
  /// reminder is already on.
  bool get offerDue => available && _loaded && !_settings.offerShown;

  /// "Slå på" in the offer: [offered] holds the weekday and hour the sheet
  /// showed. Either answer closes the offer for good.
  Future<bool> acceptOffer(ReminderSettings offered) async {
    final granted = await _service.requestPermission();
    if (isDisposed) return false;
    _permissionRefused = !granted;
    await _save(
      offered.copyWith(planningEnabled: granted, offerShown: true),
    );
    return granted;
  }

  Future<void> declineOffer() => _save(_settings.copyWith(offerShown: true));

  Future<void> _save(ReminderSettings next) async {
    final uid = _userId();
    if (uid == null || isDisposed) return;
    final previous = _settings;
    _settings = next;
    notifyListeners();
    final ok = await executeAsyncVoid(
      () => _service.saveSettings(uid, next),
      errorPrefix: AppLocale.current.notificationSaveError,
    );
    if (!ok && !isDisposed) {
      _settings = previous;
      notifyListeners();
    }
  }
}
