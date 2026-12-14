import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/viewmodels/notifications/reminder_settings_viewmodel.dart';

import '../../../helpers/fake_local_reminder_service.dart';

void main() {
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
