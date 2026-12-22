// BUT-2569: the Samtycken row for the user's own allergies and diets.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/views/account/consent_management/own_allergen_consent_row.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  final sv = AppLocalizationsSv();
  late MockUserService userService;
  late List<RouteSettings> pushed;

  setUp(() async {
    await GetIt.instance.reset();
    pushed = [];
    userService = MockUserService();
    when(userService.withdrawAllergenConsent).thenAnswer((_) async => true);
    when(userService.retryLoadProfile).thenAnswer((_) async {});
    GetIt.instance.registerSingleton<UserService>(userService);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pump(
    WidgetTester tester,
    UserAllergenPreferences? preferences, {
    bool settingsMerged = true,
  }) async {
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 'test@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
        allergenPreferences: preferences,
        settingsMerged: settingsMerged,
      ),
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const OwnAllergenConsentRow(),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Text('allergens page'),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapRow(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('consent-own-allergies')));
    await tester.pumpAndSettle();
  }

  final stored = const UserAllergenPreferences(
    trackedAllergens: {'gluten'},
    trackedDietary: {},
  ).withOwnConsent(DateTime.utc(2026, 10, 1));

  testWidgets('a stored list is removed only after a confirmation', (
    tester,
  ) async {
    await pump(tester, stored);
    expect(find.text(sv.ownAllergenRowStored), findsOneWidget);

    await tapRow(tester);
    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();
    verifyNever(userService.withdrawAllergenConsent);

    await tapRow(tester);
    await tester.tap(find.text(sv.commonDelete));
    await tester.pumpAndSettle();

    verify(userService.withdrawAllergenConsent).called(1);
    expect(find.text(sv.ownAllergenRemoved), findsOneWidget);
    expect(pushed, isEmpty);
  });

  testWidgets('an emptied list whose consent still stands can be withdrawn', (
    tester,
  ) async {
    await pump(
      tester,
      UserAllergenPreferences.none.withOwnConsent(DateTime.utc(2026, 10, 1)),
    );
    expect(find.text(sv.ownAllergenRowStored), findsOneWidget);

    await tapRow(tester);
    await tester.tap(find.text(sv.commonDelete));
    await tester.pumpAndSettle();

    verify(userService.withdrawAllergenConsent).called(1);
    expect(pushed, isEmpty);
  });

  testWidgets('a failed removal says so', (tester) async {
    when(userService.withdrawAllergenConsent).thenAnswer((_) async => false);
    await pump(tester, stored);

    await tapRow(tester);
    await tester.tap(find.text(sv.commonDelete));
    await tester.pumpAndSettle();

    expect(find.text(sv.ownAllergenRemoved), findsNothing);
    expect(
      find.textContaining(sv.errorCouldNotUpdateAllergenSettings),
      findsOneWidget,
    );
  });

  testWidgets('with nothing stored it opens Allergener & kost', (tester) async {
    await pump(tester, null);
    expect(find.text(sv.ownAllergenRowNone), findsOneWidget);

    await tapRow(tester);

    expect(pushed.single.name, Routes.settingsAllergens);
    expect(pushed.single.arguments, sv.settingsConsents);
    verifyNever(userService.withdrawAllergenConsent);
  });

  testWidgets('unread settings are not shown as nothing stored', (
    tester,
  ) async {
    await pump(tester, null, settingsMerged: false);
    expect(find.text(sv.ownAllergenUnread), findsOneWidget);
    expect(find.text(sv.ownAllergenRowNone), findsNothing);

    await tapRow(tester);

    verify(userService.retryLoadProfile).called(1);
    verifyNever(userService.withdrawAllergenConsent);
    expect(pushed, isEmpty);
  });
}
