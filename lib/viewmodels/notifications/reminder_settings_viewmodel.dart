import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// The planning reminder's choices for the signed-in account: the section in
/// notification settings and the one-time offer after the first menu share it.
class ReminderSettingsViewModel extends BaseViewModel {
  ReminderSettingsViewModel({
    required LocalReminderService service,
    required String? Function() userId,
    required bool Function() flagOn,
    bool Function()? thawFlagOn,
    ThawReminderSync? thawSync,
  }) : _service = service,
       _userId = userId,
       _flagOn = flagOn,
       _thawFlagOn = thawFlagOn ?? (() => false),
       _thawSync = thawSync;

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
      thawFlagOn: () =>
          ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
            FeatureFlags.enableThawReminder,
          ) ??
          false,
      thawSync: ServiceLocator.tryGet<ThawReminderSync>(),
    );
  }

  final LocalReminderService _service;
  final String? Function() _userId;
  final bool Function() _flagOn;
  final bool Function() _thawFlagOn;
  final ThawReminderSync? _thawSync;

  ReminderSettings _settings = const ReminderSettings();
  ReminderSettings get settings => _settings;

  bool _loaded = false;
  bool get loaded => _loaded;

  /// The phone refused the notification question during this session.
  bool _permissionRefused = false;
  bool get permissionRefused => _permissionRefused;

  /// Off on web, behind the Remote Config switch, and with nobody signed in.
  bool get available => _service.isSupported && _flagOn() && _userId() != null;

  /// The thaw row is shown when its own switch is on and the reminders work.
  bool get thawAvailable =>
      _service.isSupported &&
      _userId() != null &&
      _thawSync != null &&
      _thawFlagOn();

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

  /// Turning on asks the phone first, like [setEnabled]; the plan is worked
  /// out at once so the first notification is queued without waiting a day.
  Future<bool> setThawEnabled(bool on) async {
    var granted = false;
    if (on) {
      granted = await _service.requestPermission();
      if (isDisposed) return false;
      _permissionRefused = !granted;
    }
    await _save(_settings.copyWith(thawEnabled: on && granted));
    final uid = _userId();
    if (uid != null && !isDisposed) {
      await _thawSync?.sync(uid, force: true);
    }
    return on && granted;
  }

  Future<void> setWeekday(int weekday) =>
      _save(_settings.copyWith(weekday: weekday));

  Future<void> setTime(int hour, int minute) =>
      _save(_settings.copyWith(hour: hour, minute: minute));

  /// The offer is shown once per account on this device, never when the
  /// reminder is already on.
  bool get offerDue => available && _loaded && !_settings.offerShown;

  /// "Slå på" in the offer: [offered] holds the weekday and hour the sheet
  /// showed. Either answer closes the offer for good. The phone is asked once
  /// for both reminders; [thaw] also turns the thaw reminder on and plans it
  /// at once, like [setThawEnabled].
  Future<bool> acceptOffer(
    ReminderSettings offered, {
    bool planWeek = true,
    bool thaw = false,
  }) async {
    if (!planWeek && !thaw) {
      await declineOffer();
      return false;
    }
    final granted = await _service.requestPermission();
    if (isDisposed) return false;
    _permissionRefused = !granted;
    final thawOn = thaw && granted;
    await _save(
      offered.copyWith(
        planningEnabled: planWeek && granted,
        thawEnabled: thawOn ? true : _settings.thawEnabled,
        offerShown: true,
      ),
    );
    final uid = _userId();
    if (thawOn && uid != null && !isDisposed) {
      await _thawSync?.sync(uid, force: true);
    }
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
