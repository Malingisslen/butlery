// Blockerade personer under Integritet & data: a subpage named as its row,
// Back leads to Integritet & data, and the list of blocked people is on it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/more/blocked_users_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  final sv = AppLocalizationsSv();

  late MockFriendsManagementOperations management;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    final friends =
        prod_locator.ServiceLocator.get<UnifiedFriendsService>()
            as MockUnifiedFriendsService;
    management = MockFriendsManagementOperations()
      ..setManagementState(blockedUsers: {'u1'});
    friends.setFriendsState(management: management);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    prod_locator.ServiceLocator.reset();
  });

  testWidgets('is titled Blockerade personer and an unresolved profile reads '
      'Okänd användare, never the id', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const BlockedUsersView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(sv.settingsBlockedPeople), findsOneWidget);
    expect(find.text(sv.displayUnknownUser), findsOneWidget);
    expect(find.text('u1'), findsNothing);
    expect(find.text(sv.blockedUsersUnblock), findsOneWidget);
  });

  testWidgets('a row shows name, the date of the block and an Avblockera '
      'button, also at 200% text on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final users =
        prod_locator.ServiceLocator.get<ProfileDirectory>() as MockUserService;
    users.setUserState(
      users: {
        'u1': UserProfile(
          uid: 'u1',
          displayName: 'Lovisa Lagar',
          email: 'l@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
        ),
      },
    );
    management.blockedAt = {'u1': DateTime(2026, 3, 14)};

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: const BlockedUsersView(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lovisa Lagar'), findsOneWidget);
    expect(find.text('Blockerad 14 mars 2026'), findsOneWidget);
    expect(find.text('Avblockera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back is named after Integritet & data', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const BlockedUsersView()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      find.byTooltip(sv.commonBackTo(sv.settingsPrivacyAreaTitle)),
      findsOneWidget,
    );
  });
}
