/// Real repository stack on a fake store.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_en.dart';
import 'package:butlery/models/family_rating.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/firebase_diner_profile_repository.dart';
import 'package:butlery/repositories/firebase/firebase_family_rating_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/family_rating_service.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/social_recipe_operations.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/family/family_rating_breakdown.dart';
import 'package:butlery/views/family/family_widgets.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import 'package:butlery/models/recipe_unified.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockUnifiedRecipeService extends Mock implements UnifiedRecipeService {}

class _MockSocialRecipeOperations extends Mock
    implements SocialRecipeOperations {}

const _malin = 'user-malin';
const _johan = 'user-johan';
const _hh = 'hh-duo';
const _recipe = 'recipe-1';

void main() {
  late FakeFirebaseFirestore fs;
  late DinerProfileRepository dinerRepo;
  late FamilyRatingService ratingService;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() async {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(
          user: FakeUser(uid: _malin),
          userId: _malin,
          isAuthenticated: true,
        );
    (TestServiceLocator.get<UserService>() as MockUserService).setUserState(
      users: {
        _malin: MockFactory.createUserProfile(
          userId: _malin,
          displayName: 'Malin',
        ),
        _johan: MockFactory.createUserProfile(
          userId: _johan,
          displayName: 'Johan',
        ),
      },
    );
    TestServiceLocator.registerSingleton<PermissionService>(
      MockFactory.createPermissionService(currentUserId: _malin),
    );

    fs = FakeFirebaseFirestore();
    // Two account holders so a proxy entry (Johan, entered by Malin) is real.
    final hh = Household(
      id: _hh,
      name: Household.defaultName,
      members: [
        HouseholdMember(
          userId: _malin,
          permission: SharedListPermission.admin,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
        HouseholdMember(
          userId: _johan,
          permission: SharedListPermission.edit,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
      createdBy: _malin,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    await fs.collection('households').doc(_hh).set(hh.toFirestore());

    final householdRepo = FirebaseHouseholdRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
    );
    dinerRepo = FirebaseDinerProfileRepository(
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
      householdRepository: householdRepo,
    );
    final ratingRepo = FirebaseFamilyRatingRepository(
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
      householdRepository: householdRepo,
    );
    TestServiceLocator.registerSingleton<HouseholdRepository>(householdRepo);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(
      HouseholdRosterService(
        householdRepository: householdRepo,
        dinerProfileRepository: dinerRepo,
        userService: TestServiceLocator.get<UserService>(),
      ),
    );

    final socialOps = _MockSocialRecipeOperations();
    when(
      () => socialOps.rateRecipe(
        recipeId: any(named: 'recipeId'),
        rating: any(named: 'rating'),
        review: any(named: 'review'),
      ),
    ).thenAnswer((_) async => true);
    final recipeService = _MockUnifiedRecipeService();
    when(() => recipeService.social).thenReturn(socialOps);
    ratingService = FamilyRatingService(
      ratings: ratingRepo,
      recipeService: recipeService,
      authRepository: TestServiceLocator.get<AuthRepository>(),
      firestoreRepository: FirestoreRepository(firestore: fs),
    );
    TestServiceLocator.registerSingleton<FamilyRatingService>(ratingService);
  });

  Future<void> rate(
    String memberId,
    HouseholdMemberType type,
    int stars, {
    String enteredBy = _malin,
  }) => ratingService.rateAsFamily(
    recipeId: _recipe,
    householdId: _hh,
    memberId: memberId,
    memberType: type,
    stars: stars,
    enteredByUid: enteredBy,
  );

  Future<void> pumpBreakdown(
    WidgetTester tester, {
    Locale locale = const Locale('sv'),
    Recipe? recipe,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: FamilyRatingBreakdown(
            recipe:
                recipe ?? RecipeFactory.build(id: _recipe, title: 'Svamppasta'),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  testWidgets('an expanded breakdown shows each diner as a star and a number', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await rate(_malin, HouseholdMemberType.user, 5);
      await rate(_johan, HouseholdMemberType.user, 3, enteredBy: _malin);
    });
    await pumpBreakdown(tester);

    await tester.tap(find.text('Hushållets betyg'));
    await tester.pumpAndSettle();

    expect(find.text('Malin'), findsOneWidget);
    expect(find.text('5,0'), findsOneWidget);
    expect(find.text('3,0'), findsOneWidget);
    expect(find.text('Hushåll 4,0'), findsNWidgets(2));
    expect(find.text('· du'), findsOneWidget);
    expect(find.textContaining('Ifylld av Malin'), findsOneWidget);
    final avatars = tester.widgetList<FamilyAvatar>(find.byType(FamilyAvatar));
    expect(avatars, isNotEmpty);
    expect(avatars.every((a) => a.round), isTrue);
  });

  testWidgets('English reads the same ratings with a decimal point', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await rate(_malin, HouseholdMemberType.user, 5);
      await rate(_johan, HouseholdMemberType.user, 3, enteredBy: _malin);
    });
    await pumpBreakdown(tester, locale: const Locale('en'));

    await tester.tap(find.text(AppLocalizationsEn().familyRatingSectionTitle));
    await tester.pumpAndSettle();

    expect(find.text('5.0'), findsOneWidget);
    expect(find.text('3.0'), findsOneWidget);
    expect(find.text('5,0'), findsNothing);
  });

  testWidgets('the household average pill follows the language too', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await rate(_malin, HouseholdMemberType.user, 5);
      await rate(_johan, HouseholdMemberType.user, 3, enteredBy: _malin);
    });
    await pumpBreakdown(tester, locale: const Locale('en'));

    expect(find.textContaining('4.0'), findsOneWidget);
    expect(find.textContaining('4,0'), findsNothing);
  });

  testWidgets('the community average of a shared recipe follows the language', (
    tester,
  ) async {
    final shared = RecipeFactory.build(
      id: _recipe,
      title: 'Svamppasta',
      rating: null,
      type: RecipeType.shared,
    )..core.averageRating = 4.5;
    await tester.runAsync(() => rate(_malin, HouseholdMemberType.user, 5));
    await pumpBreakdown(tester, locale: const Locale('en'), recipe: shared);
    await tester.tap(find.text(AppLocalizationsEn().familyRatingSectionTitle));
    await tester.pumpAndSettle();

    expect(find.text('4.5'), findsOneWidget);
    expect(find.text('4,5'), findsNothing);
  });

  testWidgets('"· du" marks only the signed-in account holder', (tester) async {
    await tester.runAsync(() async {
      await rate(_malin, HouseholdMemberType.user, 5);
      await rate(_johan, HouseholdMemberType.user, 3, enteredBy: _johan);
    });
    await pumpBreakdown(tester);

    await tester.tap(find.text('Hushållets betyg'));
    await tester.pumpAndSettle();

    expect(find.text('· du'), findsOneWidget);
    expect(find.textContaining('Ifylld av'), findsNothing);
  });
}
