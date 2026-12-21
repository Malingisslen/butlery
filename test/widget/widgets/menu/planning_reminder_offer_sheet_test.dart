// The one-time offer after the first menu: "Slå på" asks the phone and turns
// the reminder on, "Inte nu" does not, and either answer ends the offer.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/notifications/notification_permission_service.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';
import 'package:butlery/viewmodels/notifications/reminder_settings_viewmodel.dart';
import 'package:butlery/widgets/menu/planning_reminder_offer_sheet.dart';

import '../../../helpers/fake_local_reminder_service.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

final _sv = AppLocalizationsSv();

class _MockPermissions extends Mock implements NotificationPermissionService {}

class _NoopThawSync extends ThawReminderSync {
  _NoopThawSync(LocalReminderService service)
    : super(
        reminders: service,
        flagOn: () => true,
        planner: ThawReminderPlanner(
          freezerItems: () async => null,
          readWeek: (_) async => throw UnimplementedError(),
          ingredientNames: (_) => null,
        ),
      );

  @override
  Future<void> sync(String userId, {bool force = false}) async {}
}

void main() {
  // Sunday 2026-12-20, 17:50: offered as Sundays at 18.00.
  final sundayEvening = DateTime(2026, 12, 20, 17, 50);

  late FakeLocalReminderService service;
  late ReminderSettingsViewModel vm;

  ReminderSettingsViewModel build({bool flag = true, String? uid = 'u1'}) =>
      ReminderSettingsViewModel(
        service: service,
        userId: () => uid,
        flagOn: () => flag,
      );

  setUpAll(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() {
    resetPlanningReminderOfferGuard();
    service = FakeLocalReminderService();
    vm = build();
  });

  tearDown(() => vm.dispose());

  Future<void> open(
    WidgetTester tester, {
    ReminderSettingsViewModel? using,
  }) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => offerPlanningReminderIfDue(
              context,
              viewModel: using ?? vm,
              now: sundayEvening,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  FakeLocalReminderService fake() => service;

  testWidgets('shows the question and the weekday and hour the user planned', (
    tester,
  ) async {
    await open(tester);

    expect(find.text(_sv.reminderOfferTitle), findsOneWidget);
    expect(
      find.text(_sv.reminderOfferPlanRow('söndagar', '18.00')),
      findsOneWidget,
    );
    expect(find.text(_sv.reminderOfferEnable), findsOneWidget);
    expect(find.text(_sv.permNotNow), findsOneWidget);
  });

  testWidgets(
    'Slå på asks the phone, turns the reminder on and ends the offer',
    (tester) async {
      await open(tester);

      await tester.tap(find.byKey(const ValueKey('reminder-offer-enable')));
      await tester.pumpAndSettle();

      expect(fake().permissionRequests, 1);
      expect(fake().saves, hasLength(1));
      expect(
        fake().saves.single,
        const ReminderSettings(
          planningEnabled: true,
          weekday: DateTime.sunday,
          hour: 18,
          offerShown: true,
        ),
      );
      expect(find.text(_sv.reminderOfferTitle), findsNothing);
    },
  );

  group('with the thaw reminder available', () {
    late FakeLocalReminderService thawService;
    late ReminderSettingsViewModel thawVm;

    setUp(() {
      thawService = FakeLocalReminderService();
      thawVm = ReminderSettingsViewModel(
        service: thawService,
        userId: () => 'u1',
        flagOn: () => true,
        thawFlagOn: () => true,
        thawSync: _NoopThawSync(thawService),
      );
    });

    tearDown(() => thawVm.dispose());

    testWidgets('shows a second switch for thaw at 20', (tester) async {
      await open(tester, using: thawVm);

      expect(find.text(_sv.reminderOfferThawRow('20')), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));
    });

    testWidgets('Slå på turns both on after one phone question', (
      tester,
    ) async {
      await open(tester, using: thawVm);

      await tester.tap(find.byKey(const ValueKey('reminder-offer-enable')));
      await tester.pumpAndSettle();

      expect(thawService.permissionRequests, 1);
      expect(thawService.stored.planningEnabled, isTrue);
      expect(thawService.stored.thawEnabled, isTrue);
      expect(thawService.stored.offerShown, isTrue);
    });

    testWidgets('the thaw switch off leaves thaw off and the week on', (
      tester,
    ) async {
      await open(tester, using: thawVm);

      await tester.tap(find.text(_sv.reminderOfferThawRow('20')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reminder-offer-enable')));
      await tester.pumpAndSettle();

      expect(thawService.stored.planningEnabled, isTrue);
      expect(thawService.stored.thawEnabled, isFalse);
    });
  });

  testWidgets('without the thaw reminder the sheet has the week switch only', (
    tester,
  ) async {
    await open(tester);

    expect(find.byType(Switch), findsOneWidget);
  });

  testWidgets('Inte nu asks nothing and leaves the reminder off', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('reminder-offer-decline')));
    await tester.pumpAndSettle();

    expect(fake().permissionRequests, 0);
    expect(fake().saves.single.planningEnabled, isFalse);
    expect(fake().saves.single.offerShown, isTrue);
    expect(find.text(_sv.reminderOfferTitle), findsNothing);
  });

  testWidgets('a refusal by the phone leaves it off and still ends the offer', (
    tester,
  ) async {
    fake().grantsPermission = false;
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('reminder-offer-enable')));
    await tester.pumpAndSettle();

    expect(fake().saves.single.planningEnabled, isFalse);
    expect(fake().saves.single.offerShown, isTrue);
    expect(vm.permissionRefused, isTrue);
  });

  testWidgets('a refusal keeps the sheet with the way to the phone settings', (
    tester,
  ) async {
    final permissions = _MockPermissions();
    when(permissions.openSystemSettings).thenAnswer((_) async => true);
    TestServiceLocator.registerSingleton<NotificationPermissionService>(
      permissions,
    );
    fake().grantsPermission = false;
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('reminder-offer-enable')));
    await tester.pumpAndSettle();

    expect(find.text(_sv.reminderSystemOffRow), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.byKey(const ValueKey('reminder-offer-enable')), findsNothing);

    await tester.tap(find.text(_sv.permOpenSettings));
    await tester.pump();
    verify(permissions.openSystemSettings).called(1);

    await tester.tap(find.byKey(const ValueKey('reminder-offer-close')));
    await tester.pumpAndSettle();

    expect(find.text(_sv.reminderOfferTitle), findsNothing);
    expect(fake().saves.single.offerShown, isTrue);
  });

  testWidgets('Slå på with the row switched off turns nothing on and asks '
      'nothing', (tester) async {
    await open(tester);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reminder-offer-enable')));
    await tester.pumpAndSettle();

    expect(fake().permissionRequests, 0);
    expect(fake().saves.single.planningEnabled, isFalse);
    expect(fake().saves.single.offerShown, isTrue);
  });

  testWidgets('swiping the sheet away counts as Inte nu', (tester) async {
    await open(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.text(_sv.reminderOfferTitle), findsNothing);
    expect(fake().saves.single.offerShown, isTrue);
    expect(fake().saves.single.planningEnabled, isFalse);
  });

  testWidgets('two offers asked for at once show one sheet', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              offerPlanningReminderIfDue(
                context,
                viewModel: vm,
                now: sundayEvening,
              );
              offerPlanningReminderIfDue(
                context,
                viewModel: vm,
                now: sundayEvening,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(_sv.reminderOfferTitle), findsOneWidget);
  });

  testWidgets('is never shown a second time', (tester) async {
    service = FakeLocalReminderService(
      initial: const ReminderSettings(offerShown: true),
    );
    final second = build();
    addTearDown(second.dispose);

    await open(tester, using: second);

    expect(find.text(_sv.reminderOfferTitle), findsNothing);
    expect(fake().saves, isEmpty);
  });

  for (final (name, make) in <(String, ReminderSettingsViewModel Function())>[
    ('the Remote Config switch is off', () => build(flag: false)),
    ('nobody is signed in', () => build(uid: null)),
  ]) {
    testWidgets('is not shown when $name', (tester) async {
      final other = make();
      addTearDown(other.dispose);

      await open(tester, using: other);

      expect(find.text(_sv.reminderOfferTitle), findsNothing);
      expect(fake().saves, isEmpty);
    });
  }

  testWidgets('is not shown where reminders are not supported (web)', (
    tester,
  ) async {
    service = FakeLocalReminderService(supported: false);
    final web = build();
    addTearDown(web.dispose);

    await open(tester, using: web);

    expect(find.text(_sv.reminderOfferTitle), findsNothing);
    expect(fake().saves, isEmpty);
  });
}
