import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';

/// A [LocalReminderService] with no plugin: keeps settings in memory and
/// records what the viewmodels asked of it.
class FakeLocalReminderService extends LocalReminderService {
  FakeLocalReminderService({
    this.supported = true,
    this.grantsPermission = true,
    ReminderSettings initial = const ReminderSettings(),
  }) : stored = initial;

  final bool supported;
  bool grantsPermission;
  ReminderSettings stored;
  int permissionRequests = 0;
  final List<ReminderSettings> saves = [];

  @override
  bool get isSupported => supported;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return grantsPermission;
  }

  @override
  Future<ReminderSettings> settingsFor(String userId) async => stored;

  @override
  Future<void> saveSettings(String userId, ReminderSettings settings) async {
    stored = settings;
    saves.add(settings);
  }
}
