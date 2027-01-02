/// The household allergy row says how many of the switches in its sheet are
/// on: the filter always, the per-meal choice only while the filter is on,
/// sharing only where its row is shown. The sharing answer is injected so each
/// case names the state it stands for.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/family/household_allergen_sharing_state.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/social/household_allergens_row.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

class _MockUserService extends Mock implements UserService {}

class _MockHouseholdService extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

/// A joined household with no group marked: known only once it has been read.
class _JoinedHousehold extends Fake implements HouseholdService {
  bool _found = false;

  @override
  bool get hasHousehold => _found;

  @override
  Future<bool?> checkHousehold() async => _found = true;
}

UserProfile _profile({bool filter = true, bool scope = false}) => UserProfile(
  uid: 'u1',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2024, 1, 1),
  lastActiveAt: DateTime(2024, 1, 1),
  useHouseholdAllergens: filter,
  useMealAllergenScope: scope,
);

HouseholdAllergenSharingState _sharing({required bool on}) =>
    HouseholdAllergenSharingState(
      householdId: 'hh-1',
      isSharing: on,
      needsRenewal: false,
    );

void main() {
  final sv = AppLocalizationsSv();

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pumpRow(
    WidgetTester tester, {
    required UserProfile profile,
    required HouseholdAllergenSharingState? sharing,
    bool hasHousehold = true,
  }) async {
    final users = _MockUserService();
    when(() => users.addListener(any())).thenReturn(null);
    when(() => users.removeListener(any())).thenReturn(null);
    when(() => users.currentUserProfile).thenReturn(profile);
    final household = _MockHouseholdService();
    when(() => household.hasHousehold).thenReturn(hasHousehold);
    final container = DIContainer();
    container.container
      ..registerSingleton<OwnProfileReader>(users)
      ..registerSingleton<HouseholdService>(household);
    ServiceLocator.initialize(container);

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: HouseholdAllergensRow(resolveSharing: () async => sharing),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a member who shares counts all three switches, sharing on', (
    tester,
  ) async {
    await pumpRow(tester, profile: _profile(), sharing: _sharing(on: true));

    expect(find.text(sv.familyAllergiesCount(2, 3)), findsOneWidget);
  });

  testWidgets('a member who does not share counts the sharing switch as off', (
    tester,
  ) async {
    await pumpRow(tester, profile: _profile(), sharing: _sharing(on: false));

    expect(find.text(sv.familyAllergiesCount(1, 3)), findsOneWidget);
  });

  testWidgets('where the sharing row is hidden only two switches count', (
    tester,
  ) async {
    await pumpRow(
      tester,
      profile: _profile(scope: true),
      sharing: null,
    );

    expect(find.text(sv.familyAllergiesCount(2, 2)), findsOneWidget);
  });

  testWidgets('with the filter off only the filter counts, and it is off', (
    tester,
  ) async {
    await pumpRow(
      tester,
      profile: _profile(filter: false, scope: true),
      sharing: _sharing(on: true),
    );

    expect(find.text(sv.familyAllergiesCount(1, 2)), findsOneWidget);
  });

  testWidgets('no count while the sharing answer is still on its way', (
    tester,
  ) async {
    final users = _MockUserService();
    when(() => users.addListener(any())).thenReturn(null);
    when(() => users.removeListener(any())).thenReturn(null);
    when(() => users.currentUserProfile).thenReturn(_profile());
    final household = _MockHouseholdService();
    when(() => household.hasHousehold).thenReturn(true);
    final container = DIContainer();
    container.container
      ..registerSingleton<OwnProfileReader>(users)
      ..registerSingleton<HouseholdService>(household);
    ServiceLocator.initialize(container);
    final never = Future<HouseholdAllergenSharingState?>.delayed(
      const Duration(days: 1),
    );

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: HouseholdAllergensRow(resolveSharing: () => never),
        ),
      ),
    );
    await tester.pump();

    expect(find.text(sv.familyAllergiesSection), findsOneWidget);
    expect(find.textContaining(' på'), findsNothing);
    await tester.pump(const Duration(days: 1));
  });

  testWidgets('the row appears for a joined household with no group marked '
      '(BUT-2858)', (tester) async {
    final users = _MockUserService();
    when(() => users.addListener(any())).thenReturn(null);
    when(() => users.removeListener(any())).thenReturn(null);
    when(() => users.currentUserProfile).thenReturn(_profile());
    final container = DIContainer();
    container.container
      ..registerSingleton<OwnProfileReader>(users)
      ..registerSingleton<HouseholdService>(_JoinedHousehold());
    ServiceLocator.initialize(container);

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: HouseholdAllergensRow(resolveSharing: () async => null),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(sv.familyAllergiesSection), findsOneWidget);
  });

  testWidgets('no row at all without a household', (tester) async {
    await pumpRow(
      tester,
      profile: _profile(),
      sharing: null,
      hasHousehold: false,
    );

    expect(find.text(sv.familyAllergiesSection), findsNothing);
  });
}
