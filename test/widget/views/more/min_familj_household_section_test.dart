/// "Familj & hushåll" carries the household settings that used to sit in
/// Inställningar: the default-portions row always, and the allergen switches
/// only for a user who has a household. Drives the real view; the roster,
/// the diner repository and the household service are stubbed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/social/household_allergens_sheet.dart';
import 'package:butlery/views/family/family_member_form_view.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/user_profile_viewmodel.dart';
import 'package:butlery/views/family/household_portions_sheet.dart';
import 'package:butlery/views/family/min_familj_view.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

import '../../../infrastructure/mocks/fake_own_profile.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _MockRoster extends Mock implements HouseholdRosterService {}

class _MockHouseholdService extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

class _FakeImagePickerService extends Fake implements ImagePickerService {}

class _FakeImageUploadService extends Fake implements ImageUploadService {}

class _MockFriendsActions extends Mock implements FriendsActions {}

class _MockCategoriesOperations extends Mock
    implements FriendsCategoriesOperations {}

class _MockPermissionService extends Mock implements PermissionService {}

class _MockFeatureFlags extends Mock implements FeatureFlagService {}

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockDinerProfileRepository extends Mock
    implements DinerProfileRepository {}

class _MockShareRepository extends Mock
    implements HouseholdAllergenShareRepository {}

void main() {
  final sv = AppLocalizationsSv();

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    final roster = _MockRoster();
    when(() => roster.getRoster(any())).thenAnswer((_) async => const []);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(roster);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> pump(WidgetTester tester, {required bool hasHousehold}) async {
    final household = _MockHouseholdService();
    when(() => household.hasHousehold).thenReturn(hasHousehold);
    TestServiceLocator.registerSingleton<HouseholdService>(household);

    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MinFamiljView(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Menyn is folded from the start, says the portions in its '
      'summary and opens on tap', (tester) async {
    await pump(tester, hasHousehold: false);

    expect(find.text(sv.familyMealsSection), findsOneWidget);
    expect(
      find.text(sv.householdPortionsTitle),
      findsNothing,
      reason: 'the portions row is behind the fold',
    );
    expect(
      find.text(sv.householdSizeRecipeDefault),
      findsOneWidget,
      reason: 'the folded row still says the value',
    );

    await tester.tap(find.text(sv.familyMealsSection));
    await tester.pumpAndSettle();

    expect(find.text(sv.householdPortionsTitle), findsOneWidget);
  });

  testWidgets('the portions row sits under Menyn and opens its sheet', (
    tester,
  ) async {
    await pump(tester, hasHousehold: false);

    await tester.tap(find.text(sv.familyMealsSection));
    await tester.pumpAndSettle();
    final row = find.widgetWithText(ButleryListRow, sv.householdPortionsTitle);
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text(sv.householdSizeRecipeDefault),
      ),
      findsOneWidget,
      reason: 'an unset profile reads as the recipe default',
    );

    TestServiceLocator.registerFactory<UserProfileViewModel>(
      () => UserProfileViewModel(
        TestServiceLocator.get<UserService>(),
        _FakeImagePickerService(),
        uploadService: _FakeImageUploadService(),
      ),
    );
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.byType(HouseholdPortionsSheet), findsOneWidget);
  });

  testWidgets('a user with a household sees one allergen row, the switches '
      'sit behind it in a sheet', (tester) async {
    await pump(tester, hasHousehold: true);

    final row = find.byKey(const ValueKey('family-allergens-row'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text(sv.familyAllergiesSection)),
      findsOneWidget,
    );
    expect(find.text(sv.householdAllergenFilterTitle), findsNothing);
    // The filter is on by default and nothing else applies without sharing.
    expect(
      find.descendant(
        of: row,
        matching: find.text(sv.familyAllergiesCount(1, 2)),
      ),
      findsOneWidget,
    );

    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.byType(HouseholdAllergensSheet), findsOneWidget);
    expect(
      find.widgetWithText(ButleryListRow, sv.householdAllergenFilterTitle),
      findsOneWidget,
    );
  });

  testWidgets('the allergen row counts the switches that are on', (
    tester,
  ) async {
    final profile = UserProfile(
      uid: 'u1',
      displayName: 'Test',
      email: 't@example.com',
      joinedAt: DateTime(2024, 1, 1),
      lastActiveAt: DateTime(2024, 1, 1),
      useMealAllergenScope: true,
    );
    when(
      () => TestServiceLocator.get<UserService>().currentUserProfile,
    ).thenReturn(profile);
    await pump(tester, hasHousehold: true);

    expect(find.text(sv.familyAllergiesCount(2, 2)), findsOneWidget);
  });

  testWidgets('with the household filter off only that switch counts', (
    tester,
  ) async {
    final profile = UserProfile(
      uid: 'u1',
      displayName: 'Test',
      email: 't@example.com',
      joinedAt: DateTime(2024, 1, 1),
      lastActiveAt: DateTime(2024, 1, 1),
      useHouseholdAllergens: false,
      useMealAllergenScope: true,
    );
    when(
      () => TestServiceLocator.get<UserService>().currentUserProfile,
    ).thenReturn(profile);
    await pump(tester, hasHousehold: true);

    expect(find.text(sv.familyAllergiesCount(0, 1)), findsOneWidget);
  });

  testWidgets('a user without a household sees no allergen section but keeps '
      'the portions row', (tester) async {
    await pump(tester, hasHousehold: false);

    await tester.tap(find.text(sv.familyMealsSection));
    await tester.pumpAndSettle();
    expect(find.text(sv.householdPortionsTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('family-allergens-row')), findsNothing);
    expect(find.text(sv.householdAllergenFilterTitle), findsNothing);
  });

  // A member who JOINED someone else's household reaches the sharing switch
  // only if `HouseholdService.hasHousehold` is true for them, so the real
  // service runs here over the category list the member stream delivers: the
  // owner's household-marked group with the joiner in it.
  testWidgets('a member who joined someone else\'s household and shares sees '
      'the allergen row and can stop sharing with one tap', (tester) async {
    const me = 'joiner-uid';
    const owner = 'owner-uid';
    const householdId = 'hh-owner';

    final group = FriendCategory(
      id: 'grp-1',
      ownerId: owner,
      name: 'Hemma',
      friendUserIds: const [owner, me],
      isHousehold: true,
    );
    final categories = _MockCategoriesOperations();
    when(() => categories.categoriesList).thenReturn([group]);
    final friends = _MockFriendsActions();
    when(() => friends.categories).thenReturn(categories);

    final permissions = _MockPermissionService();
    when(() => permissions.currentUserId).thenReturn(me);
    final flags = _MockFeatureFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
    ).thenReturn(true);
    final joined = Household(
      id: householdId,
      name: Household.defaultName,
      members: [
        for (final uid in const [owner, me])
          HouseholdMember(
            userId: uid,
            permission: SharedListPermission.edit,
            addedAt: DateTime.utc(2026, 1, 1),
          ),
      ],
      createdBy: owner,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      sourceGroupId: group.id,
      sourceGroupOwnerId: owner,
    );
    final households = _MockHouseholdRepository();
    when(
      () => households.getActiveForUser(me),
    ).thenAnswer((_) async => joined);
    when(() => households.ensureForUser(me)).thenAnswer((_) async => joined);
    final shares = _MockShareRepository();
    when(() => shares.getOwn(householdId)).thenAnswer(
      (_) async => HouseholdAllergenShare(
        householdId: householdId,
        userId: me,
        trackedAllergens: const {'ägg'},
        trackedDietary: const {},
        includeUnknownInMenu: true,
        consentGranted: true,
        consentVersion: 'v2',
        consentGrantedAt: DateTime.utc(2026, 11, 1),
        updatedAt: DateTime.utc(2026, 11, 1),
      ),
    );
    when(() => shares.revoke(householdId)).thenAnswer((_) async {});

    TestServiceLocator.registerSingleton<PermissionService>(permissions);
    TestServiceLocator.registerSingleton<FeatureFlagService>(flags);
    TestServiceLocator.registerSingleton<HouseholdRepository>(households);
    TestServiceLocator.registerSingleton<HouseholdAllergenShareRepository>(
      shares,
    );
    final service = HouseholdService(
      friendsService: friends,
      userService: TestServiceLocator.get<UserService>(),
      links: householdLinksFromLocator(),
    );
    expect(
      service.hasHousehold,
      isTrue,
      reason: 'a group owned by someone else still counts as the household',
    );
    TestServiceLocator.registerSingleton<HouseholdService>(service);

    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MinFamiljView(),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('family-allergens-row'));
    expect(row, findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();

    final toggle = find.widgetWithText(
      ButleryListRow,
      sv.householdAllergenShareTitle,
    );
    expect(toggle, findsOneWidget, reason: 'the withdrawal switch is shown');
    expect(tester.widget<ButleryListRow>(toggle).checked, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    verify(() => shares.revoke(householdId)).called(1);
    expect(
      find.text(sv.householdAllergenShareConfirmTitle),
      findsNothing,
      reason: 'stopping asks nothing',
    );
  });

  group('a diner in the list (BUT-2751)', () {
    Future<void> pumpWithDiner(
      WidgetTester tester,
      OwnProfileReader own, {
      DinerAgeBand band = DinerAgeBand.child,
    }) {
      final households = _MockHouseholdRepository();
      when(
        () => households.ensureForUser(any()),
      ).thenAnswer((_) async => Household.create(creatorId: 'u1'));
      final diners = _MockDinerProfileRepository();
      when(() => diners.getByHousehold(any())).thenAnswer(
        (_) async => [
          DinerProfile.create(
            householdId: 'h',
            name: 'Liam',
            ageBand: band,
            createdBy: 'u1',
          ),
        ],
      );
      TestServiceLocator.registerSingleton<HouseholdRepository>(households);
      TestServiceLocator.registerSingleton<DinerProfileRepository>(diners);
      TestServiceLocator.registerSingleton<OwnProfileReader>(own);
      return pump(tester, hasHousehold: false);
    }

    testWidgets('does not open for a teenager, who is told why', (
      tester,
    ) async {
      await pumpWithDiner(tester, FakeOwnProfile.teen());

      expect(find.textContaining('Bara en vuxen'), findsOneWidget);
      await tester.tap(find.text('Liam'));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyMemberFormView), findsNothing);
    });

    testWidgets('an adult guest opens for a teenager, with no such line', (
      tester,
    ) async {
      await pumpWithDiner(
        tester,
        FakeOwnProfile.teen(),
        band: DinerAgeBand.adult,
      );

      expect(find.textContaining('Bara en vuxen'), findsNothing);
      await tester.tap(find.text('Liam'));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyMemberFormView), findsOneWidget);
    });

    testWidgets('opens for an adult, with no such line', (tester) async {
      await pumpWithDiner(tester, FakeOwnProfile.adult());

      expect(find.textContaining('Bara en vuxen'), findsNothing);
      await tester.tap(find.text('Liam'));
      await tester.pumpAndSettle();
      expect(find.byType(FamilyMemberFormView), findsOneWidget);
    });
  });

  testWidgets('the add row opens the new-member form', (tester) async {
    await pump(tester, hasHousehold: false);

    // Accounts and guests are one list.
    expect(find.text(sv.familyPeopleSection), findsOneWidget);
    final add = find.text(sv.familyAddMemberRow);
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(find.byType(FamilyMemberFormView), findsOneWidget);
  });
}
