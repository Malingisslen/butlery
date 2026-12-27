// BUT-2764: the extra line in the confirmations that can leave a household
// without an adult. The leave and handover questions are in
// leave_household_row_test.dart, account deletion in
// account_deletion_flow06_test.dart.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/views/social/group_detail/group_detail_actions.dart';
import 'package:butlery/widgets/social/groups/group_dialogs.dart';

import '../../../infrastructure/di/test_service_locator.dart'
    hide ServiceLocator;
import '../../../infrastructure/factories/social_factory.dart';
import '../../../infrastructure/helpers/child_warning_fixture.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockConnectivity extends Mock implements ConnectivityMonitoringService {}

final _household = FriendCategory(
  id: 'g1',
  name: 'Familjen',
  ownerId: 'erik',
  friendUserIds: const ['me', 'erik'],
  isHousehold: true,
);

void main() {
  final sv = AppLocalizationsSv();
  final erik = SocialFactory.createUserProfile(
    uid: 'erik',
    displayName: 'Erik',
  );

  setUpAll(() => ServiceLocator.initialize(DIContainer()));
  tearDown(TestServiceLocator.reset);

  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext) show,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  for (final child in [true, false]) {
    final shows = child ? findsOneWidget : findsNothing;
    final name = child ? 'shows the line' : 'has no line';

    testWidgets('a minor removing a member $name', (tester) async {
      ChildWarningFixture(adult: false, child: child).register();
      await open(
        tester,
        (context) => GroupDetailActions.removeMember(context, erik, _household),
      );
      expect(find.text(sv.groupRemoveMember), findsOneWidget);
      expect(
        find.textContaining(sv.memberChildProfilesDeletedIfLastAdult('Erik')),
        shows,
      );
    });

    testWidgets('a minor removing several members $name', (tester) async {
      ChildWarningFixture(adult: false, child: child).register();
      await open(
        tester,
        (context) => GroupDetailActions.removeMultipleMembers(
          context,
          [erik],
          _household,
        ),
      );
      expect(find.text(sv.groupRemoveMember), findsOneWidget);
      expect(
        find.textContaining(sv.childProfilesDeletedIfNoAdultLeft),
        shows,
      );
    });

    testWidgets('a minor deleting the household group $name', (tester) async {
      ChildWarningFixture(adult: false, child: child).register();
      await open(
        tester,
        (context) =>
            GroupDialogs.showDeleteGroupDialog(context, group: _household),
      );
      expect(find.text(sv.groupDeleteConfirmTitle), findsOneWidget);
      expect(
        find.textContaining(sv.childProfilesDeletedIfNoAdultLeft),
        shows,
      );
    });
  }

  final guarded = <(String, void Function(BuildContext))>[
    (
      'deleting the group',
      (context) =>
          GroupDialogs.showDeleteGroupDialog(context, group: _household),
    ),
    (
      'removing a member',
      (context) => GroupDetailActions.removeMember(context, erik, _household),
    ),
    (
      'removing several members',
      (context) => GroupDetailActions.removeMultipleMembers(
        context,
        [erik],
        _household,
      ),
    ),
  ];
  for (final (name, show) in guarded) {
    // The read is held open, so both taps fall inside it.
    testWidgets('a second tap while $name is checked opens one dialog', (
      tester,
    ) async {
      final fixture = ChildWarningFixture(adult: false)..register();
      final read = Completer<List<Household>>();
      when(
        () => fixture.households.getForUser(any()),
      ).thenAnswer((_) => read.future);
      await open(tester, show);
      await tester.tap(find.text('open'));
      read.complete([warningHousehold()]);
      await tester.pumpAndSettle();
      expect(find.text(sv.commonCancel), findsOneWidget);
    });

    testWidgets('after Avbryt, $name asks again', (tester) async {
      ChildWarningFixture(adult: false).register();
      await open(tester, show);
      await tester.tap(find.text(sv.commonCancel));
      await tester.pumpAndSettle();
      expect(find.text(sv.commonCancel), findsNothing);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(sv.commonCancel), findsOneWidget);
    });
  }

  testWidgets('offline warns although no child profile is cached', (
    tester,
  ) async {
    ChildWarningFixture(adult: false, child: false).register();
    final connectivity = _MockConnectivity();
    when(() => connectivity.isConnectedToInternet).thenReturn(false);
    TestServiceLocator.registerMock<ConnectivityMonitoringService>(
      connectivity,
    );
    await open(
      tester,
      (context) => GroupDetailActions.removeMember(context, erik, _household),
    );
    expect(
      find.textContaining(sv.memberChildProfilesDeletedIfLastAdult('Erik')),
      findsOneWidget,
    );
  });

  testWidgets('an adult removing or deleting has no line', (tester) async {
    ChildWarningFixture().register();
    await open(
      tester,
      (context) => GroupDetailActions.removeMember(context, erik, _household),
    );
    expect(find.textContaining('barnens matprofiler'), findsNothing);
    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();
    await open(
      tester,
      (context) =>
          GroupDialogs.showDeleteGroupDialog(context, group: _household),
    );
    expect(find.textContaining('barnens matprofiler'), findsNothing);
  });
}
