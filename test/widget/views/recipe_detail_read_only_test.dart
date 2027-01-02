// test/widget/views/recipe_detail_read_only_test.dart
//
// Task 4 (2026-06-21): readOnly mode on RecipeDetailView.
// When readOnly:true, owner actions (favorite toggle, Edit, Edit-tags, Delete)
// are hidden; the Save-a-copy (fork) action and comments/ratings remain.
//
// Harness mirrors test/views/recipe_detail_view_test.dart:
//   production.ServiceLocator.initialize(DIContainer()) + ViewTestHelpers
//   bridge + MockUnifiedRecipeService/MockUserService/MockSocialRecipeViewModel/
//   MockOfflineService/FakeCookSnapService registered in the shared GetIt.
//
// Scope note: the overflow menu is not opened — tapping PopupMenuButton in
// widget tests requires the route/overlay infrastructure present in
// recipe_detail_view_test.dart. The favorite-toggle key assertion is the
// highest-value behavioral check: it is visible without scrolling and directly
// verifies the readOnly contract. The save-copy check verifies the retained
// action. Both are in the hero button column, no overlay interaction needed.

library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/viewmodels/shared_content/shared_recipe_viewmodel.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/tagging/tag_editor_sheet.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_comments.dart';
import 'package:butlery/widgets/recipe/recipe_hero_header.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:butlery/widgets/common/illustrations/vegetable_illustration.dart';
import 'package:butlery/widgets/common/navigation/butlery_bottom_navigation.dart';
import 'package:butlery/widgets/common/navigation/butlery_navigation_rail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/invited_recipes.dart';
import '../../test_support/sent_recipe_copy.dart';
import '../../views/helpers/view_test_helpers.dart';

// Minimal CookSnapService fake — gallery only needs its stream.
class _MockAuthService extends Mock implements AuthService {}

class _MockFirebaseUser extends Mock implements User {}

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

const _testUserId = 'test-user-123';
const _friendUserId = 'friend-user-456';

class _MockPantryService extends Mock implements PantryService {}

class _MockAuthRepository extends Mock implements AuthRepository {}

// Minimal mock for RecipeShareRequestModule: only acceptRecipeShareRequest needed.
class _MockRecipeShareRequestModule extends Mock
    implements RecipeShareRequestModule {}

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late MockSocialRecipeViewModel socialVm;
  late Recipe ownedRecipe;
  late Recipe friendRecipe;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
    // Mocktail requires a fallback value for any() matchers on SocialRequest.
    registerFallbackValue(
      SocialRequest(
        id: 'fallback',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: 'from',
        toUserId: 'to',
      ),
    );
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();

    // An owned recipe: favorite toggle is visible (readOnly defaults to false).
    ownedRecipe = RecipeFactory.build(
      id: 'recipe-owned-1',
      title: 'Ägda Pannkakor',
      createdBy: _testUserId,
      ingredients: ['mjöl', 'mjölk', 'ägg'],
      instructions: ['Blanda.', 'Stek.'],
    );

    // A friend's recipe: createdBy differs from test user → showForkInAppBar
    // returns true so test-recipe-detail-save-copy appears; readOnly:true hides
    // the favorite toggle.
    friendRecipe = RecipeFactory.build(
      id: 'recipe-friend-1',
      title: 'Vännens Pasta',
      createdBy: _friendUserId,
      ingredients: ['pasta', 'tomatsås', 'ost'],
      instructions: ['Koka pasta.', 'Häll på sås.'],
    );

    recipeService = MockUnifiedRecipeService();
    when(
      () => recipeService.watchSentInvitations(any()),
    ).thenAnswer((_) => Stream.value(const SentRecipeInvitations()));
    recipeService.setRecipeState(
      recipes: [ownedRecipe, friendRecipe],
      isInitialized: true,
    );
    when(
      () => recipeService.toggleFavorite(any(), any()),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );

    userService = MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);

    socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);

    final offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offlineService);

    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  final pushedRoutes = <RouteSettings>[];

  Widget localize(Widget home, {ThemeData? theme}) {
    pushedRoutes.clear();
    return MaterialApp(
      onGenerateRoute: (settings) {
        pushedRoutes.add(settings);
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(),
        );
      },
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: theme ?? AppTheme.lightTheme,
      home: home,
    );
  }

  Future<void> pumpView(
    WidgetTester tester,
    Widget view, {
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(localize(view, theme: theme));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> openWaitingSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(RecipeWaitingRow.rowKey));
    await tester.pumpAndSettle();
  }

  group('RecipeDetailView — share-request banner (Task 8)', () {
    testWidgets('banner and share action render when shareRequest is provided', (
      tester,
    ) async {
      // Proves: when the owner opens their own recipe via a share-request
      // notification, a banner with the requester's name is shown together with
      // a one-tap share action button.
      final shareRequestModule = _MockRecipeShareRequestModule();
      when(
        () => shareRequestModule.acceptRecipeShareRequest(any()),
      ).thenAnswer((_) async => true);
      TestServiceLocator.registerMock<RecipeShareRequestModule>(
        shareRequestModule,
      );

      final shareRequest = SocialRequest(
        id: 'req-001',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: _friendUserId,
        toUserId: _testUserId,
        fromUserName: 'Anna',
        recipeId: 'recipe-owned-1',
      );

      // ownedRecipe.createdBy == _testUserId == PermissionService.currentUserId
      // so the owner-guard passes and the banner renders.
      await pumpView(
        tester,
        RecipeDetailView(recipe: ownedRecipe, shareRequest: shareRequest),
      );

      expect(tester.takeException(), isNull);

      // The request waits in the "Väntar på dig" row; its sheet names the
      // requester and carries the one-tap share action.
      await openWaitingSheet(tester);
      expect(
        find.textContaining('Anna'),
        findsWidgets,
        reason: 'Sheet must mention the requester name',
      );

      // Share action button renders.
      expect(
        find.textContaining('Dela med Anna'),
        findsOneWidget,
        reason: 'Share-action button must be visible',
      );

      // Tap the share action.
      await tester.tap(find.textContaining('Dela med Anna'));
      await tester.pumpAndSettle();

      verify(
        () => shareRequestModule.acceptRecipeShareRequest(any()),
      ).called(1);
    });

    testWidgets('a failed share names the requester and offers Försök igen', (
      tester,
    ) async {
      final shareRequestModule = _MockRecipeShareRequestModule();
      var answer = false;
      when(
        () => shareRequestModule.acceptRecipeShareRequest(any()),
      ).thenAnswer((_) async => answer);
      TestServiceLocator.registerMock<RecipeShareRequestModule>(
        shareRequestModule,
      );

      final shareRequest = SocialRequest(
        id: 'req-002',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: _friendUserId,
        toUserId: _testUserId,
        fromUserName: 'Anna',
        recipeId: 'recipe-owned-1',
      );
      await pumpView(
        tester,
        RecipeDetailView(recipe: ownedRecipe, shareRequest: shareRequest),
      );

      await openWaitingSheet(tester);
      await tester.tap(find.textContaining('Dela med Anna'));
      await tester.pumpAndSettle();

      expect(
        find.text('Receptet kunde inte delas med Anna.'),
        findsOneWidget,
      );
      expect(find.text('Försök igen'), findsOneWidget);

      answer = true;
      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      verify(
        () => shareRequestModule.acceptRecipeShareRequest(any()),
      ).called(2);
      expect(find.text('Receptet kunde inte delas med Anna.'), findsNothing);
    });

    // BUT-920: sharing needs an account, so a guest who owns the recipe is
    // offered one and the share request is not answered.
    testWidgets('a guest pressing the banner\'s share is offered an account '
        'and nothing is shared', (tester) async {
      final shareRequestModule = _MockRecipeShareRequestModule();
      TestServiceLocator.registerMock<RecipeShareRequestModule>(
        shareRequestModule,
      );
      final guest = _MockFirebaseUser();
      when(() => guest.isAnonymous).thenReturn(true);
      final auth = _MockAuthService();
      when(() => auth.currentUser).thenReturn(guest);
      TestServiceLocator.registerMock<AuthService>(auth);

      final shareRequest = SocialRequest(
        id: 'req-guest',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: _friendUserId,
        toUserId: _testUserId,
        fromUserName: 'Anna',
        recipeId: 'recipe-owned-1',
      );
      await pumpView(
        tester,
        RecipeDetailView(recipe: ownedRecipe, shareRequest: shareRequest),
      );

      await openWaitingSheet(tester);
      await tester.tap(find.textContaining('Dela med Anna'));
      await tester.pumpAndSettle();

      expect(
        find.text(AppLocalizationsSv().guestSheetShareTitle),
        findsOneWidget,
      );
      verifyNever(() => shareRequestModule.acceptRecipeShareRequest(any()));
    });

    testWidgets('banner is suppressed when current user is NOT the recipe owner', (
      tester,
    ) async {
      // Proves: the share request only reaches the waiting row when the
      // logged-in user owns the recipe.
      final shareRequestModule = _MockRecipeShareRequestModule();
      when(
        () => shareRequestModule.acceptRecipeShareRequest(any()),
      ).thenAnswer((_) async => true);
      TestServiceLocator.registerMock<RecipeShareRequestModule>(
        shareRequestModule,
      );

      // shareRequest targets the friend's recipe (createdBy == _friendUserId),
      // but the current test user is _testUserId — so the owner guard must fail.
      final shareRequest = SocialRequest(
        id: 'req-002',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: 'another-user-789',
        toUserId: _testUserId,
        fromUserName: 'Björn',
        recipeId: 'recipe-friend-1',
      );

      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, shareRequest: shareRequest),
      );

      expect(tester.takeException(), isNull);

      expect(
        find.byKey(RecipeWaitingRow.rowKey),
        findsNothing,
        reason:
            'Waiting row must not draw for a share request on a recipe '
            'the current user does not own',
      );
      expect(
        find.textContaining('Björn vill se'),
        findsNothing,
        reason: 'Banner must be suppressed when current user is not the owner',
      );
      expect(
        find.textContaining('Dela med Björn'),
        findsNothing,
        reason:
            'Share action must be suppressed when current user is not the owner',
      );

      verifyNever(() => shareRequestModule.acceptRecipeShareRequest(any()));
    });
  });

  group('RecipeDetailView — readOnly mode (Task 4)', () {
    testWidgets('readOnly:true hides the favorite toggle and shows save-copy', (
      tester,
    ) async {
      // Proves: when a friend's recipe is shown with readOnly:true, the
      // favorite toggle (owner action) is absent and the save-a-copy fork
      // button (non-owner action) is present.
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );

      expect(tester.takeException(), isNull);
      // Owner action hidden:
      expect(
        find.byKey(const ValueKey('test-recipe-detail-favorite')),
        findsNothing,
        reason: 'Favorite toggle must be hidden when readOnly:true',
      );
      // Non-owner/retained action present:
      expect(
        find.byKey(const ValueKey('test-recipe-detail-save-copy')),
        findsOneWidget,
        reason: 'Save-a-copy must remain visible when readOnly:true',
      );
    });

    testWidgets('readOnly:false (default) keeps the favorite toggle visible', (
      tester,
    ) async {
      // Proves: the default behavior (owned recipe, readOnly omitted) still
      // shows the favorite toggle — the flag does not regress the normal path.
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-favorite')),
        findsOneWidget,
        reason: 'Favorite toggle must be visible when readOnly:false',
      );
    });
  });

  // P4-U05: the media hero and the view's one
  // saffron action
  testWidgets('a recipe a food may be missing from leads to Hantera taggar '
      '(BUT-2842)', (tester) async {
    final sv = AppLocalizationsSv();
    ownedRecipe.core.embeddedParts = const [EmbeddedPart.unreadFood];
    await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
    expect(find.text(sv.unreadFoodViewBand), findsOneWidget);

    final action = find.byKey(const ValueKey('missing_part_view_action'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TagEditorSheet), findsOneWidget);
  });

  group('RecipeDetailView — media hero and action bar (P4-U05)', () {
    List<String> heroLabels(WidgetTester tester, Brightness b) => tester
        .widgetList<FilledButton>(find.byType(FilledButton))
        .where(
          (button) =>
              button.style?.backgroundColor?.resolve(const {}) ==
              AppModeColors.actionPrimary(b),
        )
        .map(
          (button) => tester
              .widget<Text>(
                find.descendant(
                  of: find.byWidget(button),
                  matching: find.byType(Text),
                ),
              )
              .data!,
        )
        .toList();

    for (final (mode, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      testWidgets('own recipe: Börja laga is the one saffron action ($mode)', (
        tester,
      ) async {
        await pumpView(
          tester,
          RecipeDetailView(recipe: ownedRecipe),
          theme: theme,
        );

        expect(tester.takeException(), isNull);
        expect(heroLabels(tester, theme.brightness), ['Börja laga']);
        expect(
          find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('test-recipe-detail-save-copy')),
          findsNothing,
        );
        expect(find.byType(FloatingActionButton), findsNothing);
        // Icon buttons stand in paper rings on the photo.
        expect(
          find.byKey(const ValueKey('recipe-detail-paper-ring')),
          findsWidgets,
        );
        // No spinner anywhere on the page.
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });

      testWidgets("a friend's recipe: Börja laga is the one saffron action "
          'and Spara sits at the top ($mode)', (tester) async {
        await pumpView(
          tester,
          RecipeDetailView(recipe: friendRecipe, readOnly: true),
          theme: theme,
        );

        expect(tester.takeException(), isNull);
        expect(heroLabels(tester, theme.brightness), ['Börja laga']);
        final save = find.byKey(const ValueKey('test-recipe-detail-save-copy'));
        expect(save, findsOneWidget);
        expect(
          tester
              .getSize(
                find
                    .descendant(of: save, matching: find.byType(Material))
                    .first,
              )
              .height,
          AppDimensions.buttonVisualHeight,
        );
        expect(
          find.descendant(of: save, matching: find.text('Spara')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(SliverAppBar),
            matching: find.byKey(
              const ValueKey('test-recipe-detail-save-copy'),
            ),
          ),
          findsOneWidget,
          reason: 'Spara sits in the top bar, where the heart sits on your own',
        );
        expect(
          find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          findsOneWidget,
        );
      });
    }

    testWidgets(
      "a friend's recipe: Spara saves a clean copy without the editor",
      (
        tester,
      ) async {
        final personal = MockPersonalRecipeOperations();
        when(
          () => personal.addUnifiedRecipe(any()),
        ).thenAnswer((_) async => RecipeOperationResult.success());
        recipeService.setRecipeState(
          recipes: [ownedRecipe, friendRecipe],
          isInitialized: true,
          personalOperations: personal,
        );
        when(
          () => recipeService.fetchFriendRecipe(
            ownerId: any(named: 'ownerId'),
            recipeId: any(named: 'recipeId'),
          ),
        ).thenAnswer((_) async => ownedRecipe);
        await pumpView(
          tester,
          RecipeDetailView(recipe: friendRecipe, readOnly: true),
        );

        await tester.tap(
          find.byKey(const ValueKey('test-recipe-detail-save-copy')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final copy =
            verify(
                  () => personal.addUnifiedRecipe(captureAny()),
                ).captured.single
                as Recipe;
        expect(copy.id, isNot(friendRecipe.id));
        expect(copy.createdBy, _testUserId);
        expect(copy.title, contains(friendRecipe.title));
        expect(copy.personalTagIds, anyOf(isNull, isEmpty));
        expect(copy.rating, isNull);
        expect(
          pushedRoutes.map((r) => r.name),
          isNot(contains(Routes.manualEntry)),
        );
        expect(pushedRoutes.single.name, Routes.recipeDetail);
        expect(pushedRoutes.single.arguments, same(ownedRecipe));
        expect(
          find.text(AppLocalizationsSv().recipeReceivedCopySaved),
          findsOneWidget,
        );
        await tester.pumpAndSettle(const Duration(seconds: 5));
      },
    );

    testWidgets('a copy names who it came from, but not from a menu dish', (
      tester,
    ) async {
      final personal = MockPersonalRecipeOperations();
      when(
        () => personal.addUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success());
      recipeService.setRecipeState(
        recipes: [ownedRecipe, friendRecipe],
        isInitialized: true,
        personalOperations: personal,
      );
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenAnswer((_) async => null);

      Future<Recipe> save(Recipe source, {bool household = false}) async {
        await pumpView(
          tester,
          RecipeDetailView(
            key: UniqueKey(),
            recipe: source,
            readOnly: true,
            householdRecipe: household,
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey('test-recipe-detail-save-copy')),
        );
        await tester.pump();
        await tester.pumpAndSettle(const Duration(seconds: 10));
        return verify(
              () => personal.addUnifiedRecipe(captureAny()),
            ).captured.single
            as Recipe;
      }

      final fromRecipe = await save(friendRecipe);
      expect(fromRecipe.core.origin?.copiedFromUserId, _friendUserId);
      // Not saved from the profile, so nobody's count includes it.
      expect(fromRecipe.core.origin?.copiedFromRecipeId, isNull);

      // A household week's recipe is drawn as a profile copy is, but is none.
      final fromWeek = await save(friendRecipe, household: true);
      expect(fromWeek.core.origin?.copiedFromUserId, _friendUserId);
      expect(fromWeek.core.origin?.copiedFromRecipeId, isNull);

      // The dish names a creator who may not have agreed to be shown.
      final fromDish = await save(
        friendRecipe.copyWith(rev: Recipe.menuDishRev),
      );
      expect(fromDish.core.origin?.copiedFromUserId, isNull);
    });

    for (final succeeds in [true, false]) {
      testWidgets(
        succeeds
            ? 'saving a public copy leaves the owner\'s photos behind'
            : 'a refused save says so and stays on the page',
        (tester) async {
          final personal = MockPersonalRecipeOperations();
          when(() => personal.addUnifiedRecipe(any())).thenAnswer(
            (_) async => succeeds
                ? RecipeOperationResult.success()
                : RecipeOperationResult.failure('no'),
          );
          recipeService.setRecipeState(
            recipes: [ownedRecipe, friendRecipe],
            isInitialized: true,
            personalOperations: personal,
          );
          when(
            () => recipeService.fetchFriendRecipe(
              ownerId: any(named: 'ownerId'),
              recipeId: any(named: 'recipeId'),
            ),
          ).thenAnswer((_) async => null);
          final published = RecipeFactory.build(
            id: 'public-1',
            title: 'Gulaschsoppa',
            createdBy: _friendUserId,
            imageUrls: ['https://example.com/owner.jpg'],
          );
          await pumpView(
            tester,
            RecipeDetailView(recipe: published, publicCopy: true),
          );

          await tester.tap(
            find.byKey(const ValueKey('test-recipe-detail-save-copy')),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          final copy =
              verify(
                    () => personal.addUnifiedRecipe(captureAny()),
                  ).captured.single
                  as Recipe;
          expect(copy.imageUrls, isEmpty);
          expect(copy.core.thumbnailUrl, isNull);
          // BUT-2525: both ids, so the owner's count includes this copy.
          expect(copy.core.origin?.copiedFromUserId, _friendUserId);
          expect(copy.core.origin?.copiedFromRecipeId, 'public-1');
          expect(pushedRoutes, isEmpty);
          expect(
            find.text(AppLocalizationsSv().recipeReceivedCopySaved),
            succeeds ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(AppLocalizationsSv().sharedImportFailed),
            succeeds ? findsNothing : findsOneWidget,
          );
          await tester.pumpAndSettle(const Duration(seconds: 10));
        },
      );
    }

    // A line that states no amount is only "maybe at home" against the
    // pantry, so the pantry tests use lines that state one.
    Recipe statedAmounts({required String id, required String createdBy}) =>
        RecipeFactory.build(
          id: id,
          title: 'Pannkakor med mängder',
          createdBy: createdBy,
          ingredients: ['3 dl mjöl', '6 dl mjölk', '3 ägg'],
          instructions: ['Blanda.', 'Stek.'],
        );

    // Q4-03 = A (produktbeslut 2026-09-24): the button counts what the
    // pantry does not cover (content-style-guide.md:76).
    testWidgets('the shopping-list action counts against the pantry', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final pantry = _MockPantryService();
      final auth = _MockAuthRepository();
      when(() => auth.currentUserId).thenReturn(_testUserId);
      when(() => pantry.watchForRecipe(_testUserId)).thenAnswer(
        (_) => Stream.value([
          PantryItem(
            id: 'p-agg',
            ingredientName: 'ägg',
            quantity: 10,
            unit: '',
            location: PantryLocation.fridge,
            // Bought yesterday, so fresh food still counts (BUT-2491).
            addedAt: clock.now().subtract(const Duration(days: 1)),
          ),
        ]),
      );
      TestServiceLocator.registerMock<PantryService>(pantry);
      TestServiceLocator.registerMock<AuthRepository>(auth);

      await pumpView(
        tester,
        RecipeDetailView(
          recipe: statedAmounts(id: 'recipe-stated-1', createdBy: _testUserId),
        ),
      );
      await tester.pump();

      expect(
        find.bySemanticsLabel('Lägg 2 varor i inköpslistan'),
        findsOne,
      );
      semantics.dispose();
    });

    // Q6-09 = C (produktbeslut 2026-09-27b): when the pantry covers every
    // ingredient, the button is replaced by the text "Allt finns hemma".
    void pantryCovering(List<(String, String)> rows) {
      final pantry = _MockPantryService();
      final auth = _MockAuthRepository();
      when(() => auth.currentUserId).thenReturn(_testUserId);
      when(() => pantry.watchForRecipe(_testUserId)).thenAnswer(
        (_) => Stream.value([
          for (final (name, unit) in rows)
            PantryItem(
              id: 'p-$name',
              ingredientName: name,
              quantity: 10,
              unit: unit,
              location: PantryLocation.pantry,
              // Bought yesterday, so fresh food still counts (BUT-2491).
              addedAt: clock.now().subtract(const Duration(days: 1)),
            ),
        ]),
      );
      TestServiceLocator.registerMock<PantryService>(pantry);
      TestServiceLocator.registerMock<AuthRepository>(auth);
    }

    for (final (mode, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      testWidgets('Q6-09: everything at home replaces the button with text '
          '($mode)', (tester) async {
        pantryCovering([('mjöl', 'dl'), ('mjölk', 'dl'), ('ägg', '')]);
        final semantics = tester.ensureSemantics();

        await pumpView(
          tester,
          RecipeDetailView(
            recipe: statedAmounts(
              id: 'recipe-stated-1',
              createdBy: _testUserId,
            ),
          ),
          theme: theme,
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final note = find.byKey(
          const ValueKey('test-recipe-detail-all-at-home'),
        );
        expect(note, findsOneWidget);
        expect(find.bySemanticsLabel('Allt finns hemma'), findsOne);
        expect(
          find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          findsNothing,
        );
        expect(
          tester.widget<ButleryCartFab>(note).onPressed,
          isNull,
          reason: 'inert: a button here would promise to add nothing',
        );
        semantics.dispose();
      });
    }

    for (final (mode, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      testWidgets('the cart button is the dark action fill ($mode)', (
        tester,
      ) async {
        await pumpView(
          tester,
          RecipeDetailView(recipe: ownedRecipe),
          theme: theme,
        );
        final material = tester.widget<Material>(
          find
              .descendant(
                of: find.byKey(
                  const ValueKey('test-recipe-detail-add-to-list'),
                ),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(material.color, AppModeColors.actionFill(theme.brightness));
      });
    }

    testWidgets('the title stands on the head, not in the open bar', (
      tester,
    ) async {
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));

      expect(
        find.descendant(
          of: find.byType(RecipeHeroHeader),
          matching: find.text('Ägda Pannkakor'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(RecipeCollapsedTitle),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
    });

    testWidgets('the back button is named after where it goes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpView(
        tester,
        RecipeDetailView(recipe: ownedRecipe, backTo: 'Mina recept'),
      );

      expect(
        find.bySemanticsLabel(RegExp('Tillbaka till Mina recept')),
        findsWidgets,
      );
      handle.dispose();
    });
  });
  group('RecipeDetailView — navigation and media area', () {
    Future<void> pumpAt(WidgetTester tester, Size size, Recipe recipe) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(localize(RecipeDetailView(recipe: recipe)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('a wide window draws the navigation rail, not the bottom row', (
      tester,
    ) async {
      await pumpAt(tester, const Size(1024, 800), ownedRecipe);

      expect(find.byType(ButleryNavigationRail), findsOneWidget);
      expect(find.byType(ButleryBottomNavigation), findsNothing);
    });

    testWidgets('a phone window draws the bottom row, not the rail', (
      tester,
    ) async {
      await pumpAt(tester, const Size(400, 800), ownedRecipe);

      expect(find.byType(ButleryBottomNavigation), findsOneWidget);
      expect(find.byType(ButleryNavigationRail), findsNothing);
    });

    testWidgets('a recipe without a photo has the dark head, no vegetable', (
      tester,
    ) async {
      await pumpAt(tester, const Size(400, 800), ownedRecipe);

      expect(ownedRecipe.imageUrls, isEmpty);
      expect(find.byKey(RecipeHeroHeader.areaKey), findsOneWidget);
      expect(find.byType(CachedNetworkImage), findsNothing);
      expect(find.byType(VegetableIllustration), findsNothing);
    });

    testWidgets('a recipe with a photo has the photo in the head', (
      tester,
    ) async {
      await pumpAt(
        tester,
        const Size(400, 800),
        RecipeFactory.build(
          id: 'recipe-with-photo',
          title: 'Med bild',
          createdBy: _testUserId,
          imageUrls: ['https://example.com/photo.jpg'],
        ),
      );

      expect(
        find.descendant(
          of: find.byType(RecipeHeroHeader),
          matching: find.byType(CachedNetworkImage),
        ),
        findsOneWidget,
      );
      expect(find.byKey(RecipeHeroHeader.areaKey), findsNothing);
    });
  });

  group('RecipeDetailView — another member\'s household recipe', () {
    final note = AppLocalizationsSv().householdRecipeOwnerNote('Malin');

    testWidgets('names the owner as the one who can change it', (
      tester,
    ) async {
      await pumpView(
        tester,
        RecipeDetailView(
          recipe: friendRecipe,
          readOnly: true,
          householdRecipe: true,
          householdOwnerName: 'Malin',
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text(note), findsOneWidget);
    });

    testWidgets('an ordinary read-only recipe shows no such note', (
      tester,
    ) async {
      await pumpView(
        tester,
        RecipeDetailView(
          recipe: friendRecipe,
          readOnly: true,
          householdOwnerName: 'Malin',
        ),
      );

      expect(find.text(note), findsNothing);
      expect(find.textContaining('kan ändra receptet'), findsNothing);
    });

    testWidgets('hides the owner\'s sharing, which the reader cannot use', (
      tester,
    ) async {
      Future<AppLocalizations> openShare(Widget view) async {
        await pumpView(tester, view);
        await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('test-recipe-detail-share-recipe')),
        );
        await tester.pumpAndSettle();
        return AppLocalizations.of(
          tester.element(find.byType(RecipeDetailView)),
        );
      }

      var l10n = await openShare(
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      expect(find.text(l10n.recipeShareWithFriends), findsOneWidget);
      Navigator.of(tester.element(find.byType(RecipeDetailView))).pop();
      await tester.pumpAndSettle();

      l10n = await openShare(
        RecipeDetailView(
          recipe: friendRecipe,
          readOnly: true,
          householdRecipe: true,
          householdOwnerName: 'Malin',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(l10n.recipeShareExternal), findsOneWidget);
      expect(find.text(l10n.recipeShareWithFriends), findsNothing);
    });
  });

  // BUT-2660: a recipe the user is invited to belongs to its owner.
  group('RecipeDetailView — an invited recipe', () {
    testWidgets('names the owner, keeps the heart and offers a copy and Lämna, '
        'never edit, share or delete', (tester) async {
      final invited = invitedRecipe('r1', title: 'Annas lasagne');
      await pumpView(tester, RecipeDetailView(recipe: invited));

      expect(tester.takeException(), isNull);
      final l10n = AppLocalizationsSv();
      expect(
        find.text(l10n.recipeInvitedOwner('Annas', 'Anna')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('test-recipe-detail-favorite')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('test-recipe-detail-save-copy')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('test-recipe-detail-leave')),
        findsOneWidget,
      );
      expect(find.text(l10n.commonEdit), findsNothing);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-share-recipe')),
        findsNothing,
      );
      expect(find.text(l10n.recipeDeleteAction), findsNothing);
    });

    testWidgets('an own recipe has no Lämna', (tester) async {
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      expect(
        find.byType(RecipeDetailComments, skipOffstage: false),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('test-recipe-detail-leave')),
        findsNothing,
      );
    });
  });

  // BUT-2660: "Dela en kopia", seen by the one it was sent to.
  group('RecipeDetailView — a copy somebody sent', () {
    final l10n = AppLocalizationsSv();
    const saveKey = ValueKey('test-recipe-detail-save-copy');
    late _SavesCopies saver;

    setUp(() {
      TestServiceLocator.registerMock<RecipeInvitationsGate>(
        invitationsGate(() => true),
      );
      saver = _SavesCopies();
      TestServiceLocator.registerMock<SharedRecipeViewModel>(saver);
    });

    RecipeDetailView page() {
      final shared = sentCopy(message: 'Prova den här');
      return RecipeDetailView(recipe: shared.sentCopy!, receivedCopy: shared);
    }

    testWidgets('shows the message and Spara, and nothing that would reach '
        'the sender\'s recipe', (tester) async {
      await pumpView(tester, page());

      expect(tester.takeException(), isNull);
      expect(find.byKey(saveKey), findsOneWidget);
      expect(find.text('”Prova den här”'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-favorite')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('test-recipe-detail-add-to-menu')),
        findsNothing,
      );
      expect(find.text(l10n.recipeSuggestChange), findsNothing);
      expect(find.text(l10n.recipeCollaborationEnable), findsNothing);
      expect(find.text(l10n.commonEdit), findsNothing);
    });

    testWidgets('Spara saves without the editor and opens the own recipe', (
      tester,
    ) async {
      saver.recipe = ownedRecipe;
      await pumpView(tester, page());
      await tester.tap(find.byKey(saveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(saver.saved, ['rc_1']);
      expect(pushedRoutes.single.name, Routes.recipeDetail);
      expect(pushedRoutes.single.arguments, same(ownedRecipe));
      expect(find.text(l10n.recipeReceivedCopySaved), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('a copy that could not be saved stays open and says so', (
      tester,
    ) async {
      await pumpView(tester, page());
      await tester.tap(find.byKey(saveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(pushedRoutes, isEmpty);
      expect(find.text(l10n.sharedImportFailed), findsOneWidget);
      expect(find.byKey(saveKey), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  });

  group('RecipeDetailView — live collaboration on an own recipe', () {
    final l10n = AppLocalizationsSv();

    Future<void> openMenu(
      WidgetTester tester, {
      required bool invitations,
      bool collaborative = false,
    }) async {
      TestServiceLocator.registerMock<RecipeInvitationsGate>(
        invitationsGate(() => invitations),
      );
      await pumpView(
        tester,
        RecipeDetailView(
          recipe: collaborative
              ? ownedRecipe.copyWith(type: RecipeType.collaborative)
              : ownedRecipe,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();
    }

    testWidgets('can be turned on as before while invitations are off', (
      tester,
    ) async {
      await openMenu(tester, invitations: false);
      expect(find.text(l10n.recipeCollaborationEnable), findsOneWidget);
    });

    testWidgets('cannot be turned on with invitations on', (tester) async {
      await openMenu(tester, invitations: true);
      expect(find.text(l10n.recipeCollaborationEnable), findsNothing);
    });

    testWidgets('one that is already on can still be turned off', (
      tester,
    ) async {
      await openMenu(tester, invitations: true, collaborative: true);
      expect(find.text(l10n.recipeCollaborationDisable), findsOneWidget);
    });
  });
}

class _SavesCopies extends Fake implements SharedRecipeViewModel {
  final saved = <String>[];
  Recipe? recipe;

  @override
  String? get error => null;

  @override
  Future<({bool saved, Recipe? recipe})> saveSentCopy(
    SharedRecipe shared,
  ) async {
    saved.add(shared.id);
    return (saved: recipe != null, recipe: recipe);
  }

  @override
  void dispose() {}
}
