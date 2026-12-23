// "Påminnelser" in notification settings: hidden when it should be, the
// switch asks the phone, day and time reschedule at once, and a phone that
// blocks notifications gets a way to its settings instead of the switch.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';
import 'package:butlery/viewmodels/notifications/reminder_settings_viewmodel.dart';
import 'package:butlery/views/settings/reminder_settings_section.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

import '../../../helpers/fake_local_reminder_service.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

final _sv = AppLocalizationsSv();

void main() {
  late FakeLocalReminderService service;
  late ReminderSettingsViewModel vm;

  ReminderSettingsViewModel build({bool flag = true, String? uid = 'u1'}) =>
      ReminderSettingsViewModel(
        service: service,
        userId: () => uid,
        flagOn: () => flag,
      );

  setUp(() {
    service = FakeLocalReminderService();
    vm = build();
  });

  tearDown(() => vm.dispose());

  Future<void> pump(
    WidgetTester tester, {
    ReminderSettingsViewModel? using,
    bool blocked = false,
  }) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: SingleChildScrollView(
          child: ReminderSettingsSection(
            viewModel: using ?? vm,
            phoneBlocked: blocked,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('draws nothing with the Remote Config switch off', (
    tester,
  ) async {
    final off = build(flag: false);
    addTearDown(off.dispose);

    await pump(tester, using: off);

    expect(find.byType(ButleryListSection), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('the thaw switch shows with the planning switch off', (
    tester,
  ) async {
    final thawOnly = ReminderSettingsViewModel(
      service: service,
      userId: () => 'u1',
      flagOn: () => false,
      thawFlagOn: () => true,
      thawSync: ThawReminderSync(
        reminders: service,
        flagOn: () => true,
        planner: ThawReminderPlanner(
          freezerItems: () async => null,
          readWeek: (_) async => throw UnimplementedError(),
          ingredientNames: (_) => null,
        ),
      ),
    );
    addTearDown(thawOnly.dispose);

    await pump(tester, using: thawOnly);

    expect(find.text(_sv.reminderThawRow), findsOneWidget);
    expect(find.text(_sv.reminderPlanWeekRow), findsNothing);
  });

  testWidgets('draws nothing where reminders are not supported (web)', (
    tester,
  ) async {
    service = FakeLocalReminderService(supported: false);
    final web = build();
    addTearDown(web.dispose);

    await pump(tester, using: web);

    expect(find.byType(ButleryListSection), findsNothing);
  });

  testWidgets('draws nothing with nobody signed in', (tester) async {
    final none = build(uid: null);
    addTearDown(none.dispose);

    await pump(tester, using: none);

    expect(find.byType(ButleryListSection), findsNothing);
  });

  testWidgets('off: only the switch shows, no day or time', (tester) async {
    await pump(tester);

    expect(
      find.text(_sv.reminderSectionTitle.toUpperCase()),
      findsOneWidget,
    );
    expect(find.byType(ButleryListSection), findsOneWidget);
    expect(find.text(_sv.reminderPlanWeekRow), findsOneWidget);
    expect(find.text(_sv.reminderDayRow), findsNothing);
    expect(find.text(_sv.reminderTimeRow), findsNothing);
  });

  testWidgets('turning it on asks the phone, saves, and shows day and time', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(service.permissionRequests, 1);
    expect(service.saves.single.planningEnabled, isTrue);
    expect(find.text(_sv.reminderDayRow), findsOneWidget);
    expect(find.text('söndag'), findsOneWidget);
    expect(find.text('18.00'), findsOneWidget);
  });

  testWidgets('a refusal leaves it off and points to the phone\'s settings', (
    tester,
  ) async {
    service.grantsPermission = false;
    await pump(tester);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(service.saves.single.planningEnabled, isFalse);
    expect(find.byType(Switch), findsNothing);
    expect(find.text(_sv.reminderSystemOffRow), findsOneWidget);
    expect(find.text(_sv.permOpenSettings), findsOneWidget);
  });

  testWidgets('phone blocked (page warns): switch unusable, no second notice', (
    tester,
  ) async {
    await pump(tester, blocked: true);

    final sw = tester.widget<Switch>(find.byType(Switch));
    expect(sw.onChanged, isNull);
    expect(find.text(_sv.reminderSystemOffRow), findsNothing);
    expect(find.text(_sv.permOpenSettings), findsNothing);
  });

  testWidgets('a refusal with the page not blocked keeps its own notice', (
    tester,
  ) async {
    service.grantsPermission = false;
    await pump(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.text(_sv.reminderSystemOffRow), findsOneWidget);
    expect(find.text(_sv.permOpenSettings), findsOneWidget);
  });

  testWidgets('a refusal already shown goes away once the page blocks', (
    tester,
  ) async {
    service.grantsPermission = false;
    await pump(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(vm.permissionRefused, isTrue);
    expect(find.text(_sv.reminderSystemOffRow), findsOneWidget);

    await pump(tester, blocked: true);

    expect(vm.permissionRefused, isTrue);
    expect(find.text(_sv.reminderSystemOffRow), findsNothing);
    expect(find.text(_sv.permOpenSettings), findsNothing);
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
  });

  testWidgets('day and time hide while the phone blocks, show otherwise', (
    tester,
  ) async {
    service = FakeLocalReminderService(
      initial: const ReminderSettings(planningEnabled: true),
    );
    final on = build();
    addTearDown(on.dispose);

    await pump(tester, using: on);
    expect(find.text(_sv.reminderDayRow), findsOneWidget);
    expect(find.text(_sv.reminderTimeRow), findsOneWidget);

    await pump(tester, using: on, blocked: true);
    expect(find.text(_sv.reminderDayRow), findsNothing);
    expect(find.text(_sv.reminderTimeRow), findsNothing);
  });

  testWidgets('neither blocked nor refused: the normal switch', (tester) async {
    await pump(tester);

    final sw = tester.widget<Switch>(find.byType(Switch));
    expect(sw.onChanged, isNotNull);
    expect(find.text(_sv.reminderSystemOffRow), findsNothing);
    expect(find.text(_sv.permOpenSettings), findsNothing);
  });

  testWidgets('turning it off saves and hides day and time', (tester) async {
    service = FakeLocalReminderService(
      initial: const ReminderSettings(planningEnabled: true),
    );
    final on = build();
    addTearDown(on.dispose);
    await pump(tester, using: on);
    expect(find.text(_sv.reminderDayRow), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(service.saves.single.planningEnabled, isFalse);
    expect(find.text(_sv.reminderDayRow), findsNothing);
  });

  testWidgets('picking another weekday saves it at once', (tester) async {
    service = FakeLocalReminderService(
      initial: const ReminderSettings(planningEnabled: true),
    );
    final on = build();
    addTearDown(on.dispose);
    await pump(tester, using: on);

    await tester.tap(find.text(_sv.reminderDayRow));
    await tester.pumpAndSettle();
    expect(find.text(_sv.reminderDayPickerTitle), findsOneWidget);
    await tester.tap(find.text('fredag'));
    await tester.pumpAndSettle();

    expect(service.saves.single.weekday, DateTime.friday);
    expect(service.saves.single.planningEnabled, isTrue);
    expect(find.text('fredag'), findsOneWidget);
  });

  testWidgets('the time row opens the phone\'s time picker and saves the '
      'pick', (tester) async {
    service = FakeLocalReminderService(
      initial: const ReminderSettings(
        planningEnabled: true,
        hour: 9,
        minute: 15,
      ),
    );
    final on = build();
    addTearDown(on.dispose);
    await pump(tester, using: on);

    await tester.tap(find.text(_sv.reminderTimeRow));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('Välj'));
    await tester.pumpAndSettle();

    expect(service.saves.single.hour, 9);
    expect(service.saves.single.minute, 15);
  });
}
