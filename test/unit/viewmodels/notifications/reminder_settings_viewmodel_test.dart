import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';
import 'package:butlery/viewmodels/notifications/reminder_settings_viewmodel.dart';

import '../../../helpers/fake_local_reminder_service.dart';

class _RecordingThawSync extends ThawReminderSync {
  _RecordingThawSync(LocalReminderService service)
    : super(
        reminders: service,
        flagOn: () => true,
        planner: ThawReminderPlanner(
          freezerItems: () async => null,
          readWeek: (_) async => throw UnimplementedError(),
          ingredientNames: (_) => null,
        ),
      );

  final List<bool> forced = [];

  @override
  Future<void> sync(String userId, {bool force = false}) async =>
      forced.add(force);
}

void main() {
  test(
    'thaw: turning on asks the phone, saves, and works the plan out at once',
    () async {
      final service = FakeLocalReminderService();
      final sync = _RecordingThawSync(service);
      final vm = ReminderSettingsViewModel(
        service: service,
        userId: () => 'u1',
        flagOn: () => true,
        thawFlagOn: () => true,
        thawSync: sync,
      );
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.thawAvailable, isTrue);

      expect(await vm.setThawEnabled(true), isTrue);

      expect(service.permissionRequests, 1);
      expect(service.stored.thawEnabled, isTrue);
      expect(service.stored.planningEnabled, isFalse);
      expect(sync.forced, [true]);
    },
  );

  test('thaw: a refusal by the phone leaves it off', () async {
    final service = FakeLocalReminderService(grantsPermission: false);
    final vm = ReminderSettingsViewModel(
      service: service,
      userId: () => 'u1',
      flagOn: () => true,
      thawFlagOn: () => true,
      thawSync: _RecordingThawSync(service),
    );
    addTearDown(vm.dispose);
    await vm.load();

    expect(await vm.setThawEnabled(true), isFalse);

    expect(service.stored.thawEnabled, isFalse);
    expect(vm.permissionRefused, isTrue);
  });

  test(
    'thaw: the row is hidden while its own Remote Config switch is off',
    () async {
      final service = FakeLocalReminderService();
      final vm = ReminderSettingsViewModel(
        service: service,
        userId: () => 'u1',
        flagOn: () => true,
        thawSync: _RecordingThawSync(service),
      );
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.thawAvailable, isFalse);
    },
  );

  test(
    'turning on without the phone\'s permission stays off and says so',
    () async {
      final service = FakeLocalReminderService(grantsPermission: false);
      final vm = ReminderSettingsViewModel(
        service: service,
        userId: () => 'u1',
        flagOn: () => true,
      );
      addTearDown(vm.dispose);
      await vm.load();

      final on = await vm.setEnabled(true);

      expect(on, isFalse);
      expect(vm.settings.planningEnabled, isFalse);
      expect(vm.permissionRefused, isTrue);
    },
  );

  test('turning off never asks the phone', () async {
    final service = FakeLocalReminderService(
      initial: const ReminderSettings(planningEnabled: true),
    );
    final vm = ReminderSettingsViewModel(
      service: service,
      userId: () => 'u1',
      flagOn: () => true,
    );
    addTearDown(vm.dispose);
    await vm.load();

    await vm.setEnabled(false);

    expect(service.permissionRequests, 0);
    expect(service.stored.planningEnabled, isFalse);
  });

  test('a failed save puts the earlier choice back', () async {
    final service = _FailingService();
    final vm = ReminderSettingsViewModel(
      service: service,
      userId: () => 'u1',
      flagOn: () => true,
    );
    addTearDown(vm.dispose);
    await vm.load();

    await vm.setWeekday(DateTime.friday);

    expect(vm.settings.weekday, DateTime.sunday);
    expect(vm.hasError, isTrue);
  });

  test('the offer is due only once, only when available and loaded', () async {
    final service = FakeLocalReminderService();
    final vm = ReminderSettingsViewModel(
      service: service,
      userId: () => 'u1',
      flagOn: () => true,
    );
    addTearDown(vm.dispose);
    expect(vm.offerDue, isFalse, reason: 'not loaded yet');
    await vm.load();
    expect(vm.offerDue, isTrue);

    await vm.declineOffer();

    expect(vm.offerDue, isFalse);
  });
}

class _FailingService extends FakeLocalReminderService {
  @override
  Future<void> saveSettings(String userId, ReminderSettings settings) async =>
      throw StateError('disk full');
}
