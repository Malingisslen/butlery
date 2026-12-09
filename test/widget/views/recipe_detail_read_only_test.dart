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

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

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
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail_view.dart';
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

  Widget localize(Widget home, {ThemeData? theme}) {
    return MaterialApp(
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

      // Banner text: "{name} vill se det här receptet" → "Anna vill se det här receptet"
      expect(
        find.textContaining('Anna'),
        findsWidgets,
        reason: 'Banner must mention the requester name',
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
      // Proves: removing the `recipe.createdBy == currentUserId` guard in
      // production would cause this test to fail — the banner must only render
      // when the logged-in user owns the recipe.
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

      // Banner text must not appear when current user doesn't own the recipe.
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
  group('RecipeDetailView — media hero and action bar (P4-U05)', () {
    List<String> heroLabels(WidgetTester tester, Brightness b) => tester
        .widgetList<FilledButton>(find.byType(FilledButton))
        .where(
          (button) =>
              button.style?.backgroundColor?.resolve(const {}) ==
              AppModeColors.actionPrimary(b),
        )
        .map((button) => (button.child! as Text).data!)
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
          find.widgetWithText(FilledButton, 'Lägg i inköpslistan'),
          findsOneWidget,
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

      testWidgets("a friend's recipe: Spara till mitt kök is the one "
          'saffron action ($mode)', (tester) async {
        await pumpView(
          tester,
          RecipeDetailView(recipe: friendRecipe, readOnly: true),
          theme: theme,
        );

        expect(tester.takeException(), isNull);
        expect(heroLabels(tester, theme.brightness), ['Spara till mitt kök']);
        expect(
          find.widgetWithText(FilledButton, 'Börja laga'),
          findsOneWidget,
        );
      });
    }

    // Q4-02 = A (produktbeslut 2026-09-24): on a friend's recipe "Börja
    // laga" is the ink button. Dark: no fill, a 1.5 px paper outline, as
    // the own recipe's ink button ('Receptdetalj — mörkt läge'), since ink
    // on #17251D does not read as a button. The shopping list is a
    // paper-ring button on the photo.
    testWidgets("a friend's recipe: Börja laga is ink in light mode", (
      tester,
    ) async {
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      final material = tester.widget<Material>(
        find.descendant(
          of: find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
          matching: find.byType(Material),
        ),
      );
      expect(material.color, AppTheme.lightTheme.colorScheme.primary);
      expect(find.byTooltip('Lägg i inköpslistan'), findsOneWidget);
    });

    testWidgets("a friend's recipe: Börja laga is a paper outline in dark "
        'mode', (tester) async {
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
        theme: AppTheme.darkTheme,
      );
      final paper = AppTheme.darkTheme.colorScheme.onSurface;
      final material = tester.widget<Material>(
        find.descendant(
          of: find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
          matching: find.byType(Material),
        ),
      );
      expect(material.color, Colors.transparent);
      final shape = material.shape! as OutlinedBorder;
      expect(shape.side.color, paper);
      expect(shape.side.width, 1.5);
    });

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
      final pantry = _MockPantryService();
      final auth = _MockAuthRepository();
      when(() => auth.currentUserId).thenReturn(_testUserId);
      when(() => pantry.watchAll(_testUserId)).thenAnswer(
        (_) => Stream.value([
          PantryItem(
            id: 'p-agg',
            ingredientName: 'ägg',
            quantity: 10,
            unit: '',
            location: PantryLocation.fridge,
            addedAt: DateTime(2026, 1, 1),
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
        find.widgetWithText(FilledButton, 'Lägg 2 varor i inköpslistan'),
        findsOneWidget,
      );
    });

    // Q6-09 = C (produktbeslut 2026-09-27b): when the pantry covers every
    // ingredient, the button is replaced by the text "Allt finns hemma".
    void pantryCovering(List<(String, String)> rows) {
      final pantry = _MockPantryService();
      final auth = _MockAuthRepository();
      when(() => auth.currentUserId).thenReturn(_testUserId);
      when(() => pantry.watchAll(_testUserId)).thenAnswer(
        (_) => Stream.value([
          for (final (name, unit) in rows)
            PantryItem(
              id: 'p-$name',
              ingredientName: name,
              quantity: 10,
              unit: unit,
              location: PantryLocation.pantry,
              addedAt: DateTime(2026, 1, 1),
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
        expect(tester.widget<Text>(note).data, 'Allt finns hemma');
        // text.secondary in both modes (tokens.json:62-65).
        expect(
          tester.widget<Text>(note).style?.color,
          theme.colorScheme.onSurfaceVariant,
        );
        expect(
          find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          findsNothing,
        );
        expect(
          find.ancestor(of: note, matching: find.byType(ButtonStyleButton)),
          findsNothing,
        );
        expect(
          tester.getSemantics(note).flagsCollection.isButton,
          isFalse,
          reason: 'not focusable as a button',
        );
        semantics.dispose();
      });
    }

    testWidgets("Q6-09: on a friend's recipe the photo's shopping button is "
        'left out', (tester) async {
      pantryCovering([('mjöl', 'dl'), ('mjölk', 'dl'), ('ägg', '')]);
      await pumpView(
        tester,
        RecipeDetailView(
          recipe: statedAmounts(
            id: 'recipe-stated-friend',
            createdBy: _friendUserId,
          ),
          readOnly: true,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
        findsNothing,
        reason: 'no live button named as a status',
      );
      expect(find.byTooltip('Allt finns hemma'), findsNothing);
      expect(find.byTooltip('Lägg i inköpslistan'), findsNothing);
    });

    testWidgets('the shopping-list action is ink in light mode', (
      tester,
    ) async {
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));
      final button = tester.widget<FilledButton>(
        find.descendant(
          of: find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.style, isNull, reason: 'the theme ink fill');
      final material = tester.widget<Material>(
        find.descendant(
          of: find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          matching: find.byType(Material),
        ),
      );
      expect(material.color, AppTheme.lightTheme.colorScheme.primary);
    });

    testWidgets('the shopping-list action is a paper outline in dark mode', (
      tester,
    ) async {
      await pumpView(
        tester,
        RecipeDetailView(recipe: ownedRecipe),
        theme: AppTheme.darkTheme,
      );
      final paper = AppTheme.darkTheme.colorScheme.onSurface;
      expect(paper, const Color(0xFFF5F4ED));
      final material = tester.widget<Material>(
        find.descendant(
          of: find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
          matching: find.byType(Material),
        ),
      );
      expect(material.color, Colors.transparent);
      final shape = material.shape! as OutlinedBorder;
      expect(shape.side.color, paper);
      expect(shape.side.width, 1.5);
      final label = tester.widget<DefaultTextStyle>(
        find
            .ancestor(
              of: find.text('Lägg i inköpslistan'),
              matching: find.byType(DefaultTextStyle),
            )
            .first,
      );
      expect(label.style.color, paper);
    });

    testWidgets('the title stands under the hero, never on the image', (
      tester,
    ) async {
      await pumpView(tester, RecipeDetailView(recipe: ownedRecipe));

      final bar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      expect(bar.title, isA<SizedBox>());
      expect(
        find.descendant(
          of: find.byType(SliverAppBar),
          matching: find.text('Ägda Pannkakor'),
        ),
        findsNothing,
      );
      expect(find.text('Ägda Pannkakor'), findsWidgets);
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

    testWidgets('a recipe without a photo has no hero and no vegetable', (
      tester,
    ) async {
      await pumpAt(tester, const Size(400, 800), ownedRecipe);

      expect(ownedRecipe.imageUrls, isEmpty);
      expect(find.byType(FlexibleSpaceBar), findsNothing);
      expect(find.byType(VegetableIllustration), findsNothing);
    });

    testWidgets('a recipe with a photo has the collapsing hero', (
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

      expect(find.byType(FlexibleSpaceBar), findsOneWidget);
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
      const share = ValueKey('test-recipe-detail-share-friends');
      await pumpView(
        tester,
        RecipeDetailView(recipe: friendRecipe, readOnly: true),
      );
      expect(find.byKey(share), findsOneWidget);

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
      expect(find.byKey(share), findsNothing);
    });
  });
}
