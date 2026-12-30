/// First view-level scaffolding for [RecipeDetailView] (BUT-1225) + the
/// favorite-toggle announce coverage that closes BUT-1212 site 3/3 (BUT-905)
/// + the cook-snap visibility dialog wiring (BUT-1214/BUT-1231): the "Bara
/// jag" choice must reach `CookSnapService.addCookSnap` as
/// `CookSnapVisibility.onlyMe` — every layer in that chain defaults to
/// `sameAsRecipe`, so a dropped forward compiles clean and silently shares
/// author-only photos.
///
/// The view is the 1100-line self-providing shell: its State resolves
/// SocialRecipeViewModel/UserService from the production ServiceLocator in
/// initState/build, and its `build()` creates the RecipeDetailViewModel inside
/// a `ChangeNotifierProvider(create:)` — exactly the wiring class that hid the
/// CollaborativeShoppingView ProviderNotFoundException until the first
/// full-shell tap (BUT-1212). These tests pump the REAL view over the
/// prod↔test locator bridge; the favorite announce is asserted on the REAL
/// `flutter/accessibility` channel against live l10n.
///
/// Mocked at the locator (the view's seams, not its subject):
///   UnifiedRecipeService, RecipeCookingService, AnalyticsService (default),
///   PermissionService (default, user `test-user-123`), UserService,
///   SocialRecipeViewModel, OfflineService, CookSnapService,
///   UnifiedFriendsService (default).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_compare_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_compare_view.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/factories/mock_factory.dart';
import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/helpers/announce_channel.dart';
import '../infrastructure/mocks/production_mocks.dart';
import '../infrastructure/mocks/widget_mocks.dart';
import '../test_support/semantics_announcement.dart';
import 'helpers/view_test_helpers.dart';

/// CookSnapService is a concrete class with repository deps; the gallery only
/// needs its stream, so a Fake emitting an empty list keeps the cook-snap
/// section in its (settled, snapless) state without Firebase.
///
/// `addCookSnap` is a recording override (BUT-1231): the view creates its
/// CookSnapViewModel internally via `ChangeNotifierProvider(create:)`, so the
/// service is the practical capture seam for "which visibility did the dialog
/// choice actually produce" — consistent with the BUT-1214 service-level pin.
class _FakeCookSnapService extends Fake implements CookSnapService {
  int addCalls = 0;
  int watchCalls = 0;

  /// What the gallery loads.
  List<CookSnap> snaps = const <CookSnap>[];

  /// What the next add answers with; null keeps the default created snap.
  CookSnapAddResult? nextResult;
  String? lastRecipeId;
  ImageSource? lastSource;
  CookSnapVisibility? lastVisibility;

  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) {
    watchCalls++;
    return Stream.value(snaps);
  }

  @override
  Future<CookSnapAddResult?> addCookSnap({
    required String recipeId,
    required String recipeAuthorId,
    required String recipeName,
    required ImageSource source,
    String? caption,
    File? pickedFile,
    CookSnapVisibility visibility = CookSnapVisibility.sameAsRecipe,
    bool allowMultiple = false,
  }) async {
    addCalls++;
    lastRecipeId = recipeId;
    lastSource = source;
    lastVisibility = visibility;
    if (nextResult != null) return nextResult;
    return CookSnapAddResult.created(
      CookSnap.create(
        recipeId: recipeId,
        userId: _testUserId,
        userDisplayName: 'Test User',
        photoUrl: 'https://example.com/snap.jpg',
      ),
    );
  }
}

const _testUserId = 'test-user-123';

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late MockSocialRecipeViewModel socialVm;
  late _FakeCookSnapService cookSnapService;
  late Recipe recipe;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();

    // Owned by the test user so the app bar shows the owner action set and the
    // sharing-status section short-circuits (personal recipe, no audience).
    // No imageUrls → the hero renders the VegetableIllustration branch instead
    // of CachedNetworkImage (no network in widget tests).
    // ≥3 ingredients + ≥2 instructions keep completenessScore above the
    // incomplete threshold, so the "improve this recipe" banner (whose narrow-
    // width Row overflows at 420px — unrelated to this suite's subject) does
    // not enter the tree.
    recipe = RecipeFactory.build(
      id: 'recipe-fav-1',
      title: 'Köttbullar med Gräddsås',
      createdBy: _testUserId,
      ingredients: ['500 g köttfärs', '1 dl grädde', '1 gul lök'],
      instructions: ['Rulla köttbullarna.', 'Stek och servera med sås.'],
    );

    // RecipeDetailViewModel resolves UnifiedRecipeService from the locator and
    // subscribes to its stateStream in the ctor.
    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    when(
      () => recipeService.toggleFavorite(
        any(),
        any(),
        fallbackRecipe: any(named: 'fallbackRecipe'),
      ),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    // RecipeDetailViewModel's third ctor dep — not in the default registry.
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );

    // The view exposes UserService via ChangeNotifierProvider.value and two
    // Selectors read `allergenPreferences` during build.
    userService = MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);

    // The view's State resolves SocialRecipeViewModel in initState (and owns
    // its dispose). RecipeDetailComments drives initialize/refreshComments
    // from a post-frame callback and reads the collapsed-header getters.
    socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);

    // Top sliver is LayoutComponents.offlineIndicator() — needs an online
    // OfflineService so it builds collapsed.
    final offlineService = MockOfflineService();
    when(() => offlineService.isOnline).thenReturn(true);
    when(() => offlineService.addListener(any())).thenReturn(null);
    when(() => offlineService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offlineService);

    // Cook-snap gallery resolves CookSnapService from the locator.
    cookSnapService = _FakeCookSnapService();
    TestServiceLocator.registerMock<CookSnapService>(cookSnapService);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Widget localize(Widget home) {
    return MaterialApp(
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.lightTheme,
      home: home,
    );
  }

  /// Pumps the WHOLE production view at a mobile width (Breakpoints.isMobile →
  /// single-column path) and drains the post-frame init chain (portion init,
  /// comments initialize/refresh, cook-snap stream settling).
  Future<void> pumpDetailView(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(localize(RecipeDetailView(recipe: recipe)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// The favorite hero button's tappable surface inside its keyed wrapper.
  Finder favoriteButton() => find.descendant(
    of: find.byKey(const ValueKey('test-recipe-detail-favorite')),
    matching: find.byType(InkWell),
  );

  /// Tap the favorite toggle and drain its async chain
  /// (toggleFavorite await → service stub → announce).
  Future<void> tapFavorite(WidgetTester tester) async {
    await tester.tap(favoriteButton());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(RecipeDetailView)));

  group('RecipeDetailView — full shell scaffolding (BUT-1225)', () {
    testWidgets(
      'the real view pumps without exception and shows the recipe title',
      (tester) async {
        // Proves: the self-providing shell (MultiProvider + locator-resolved
        // SocialRecipeViewModel/UserService + internally-created
        // RecipeDetailViewModel) wires up end to end — the class of bug that a
        // sub-widget harness can never see (BUT-1212 ProviderNotFoundException).
        await pumpDetailView(tester);

        expect(tester.takeException(), isNull);
        // P4-U05: the title under the hero is shown as written.
        expect(find.text('Köttbullar med Gräddsås'), findsOneWidget);
        expect(favoriteButton(), findsOneWidget);
      },
    );

    testWidgets('each hero button is announced once, as its tooltip, and '
        'can be activated', (tester) async {
      // Proves: the outer Semantics(label:) around the hero buttons is gone,
      // so the node a screen reader lands on carries the tooltip only.
      final handle = tester.ensureSemantics();
      await pumpDetailView(tester);
      final l10n = l10nOf(tester);

      final expected = {
        'test-recipe-detail-favorite': l10n.favoritesAdd,
      };
      for (final entry in expected.entries) {
        final button = find.descendant(
          of: find.byKey(ValueKey(entry.key)),
          matching: find.byType(InkWell),
        );
        expect(button, findsOneWidget, reason: entry.key);
        expect(announcedLines(tester, button), [entry.value]);
        expectNothingAnnouncedTwice(tester, button);
        expectActivatable(tester, button);
        // A labelled wrapper outside the button is not merged into it: it
        // would be a second focus stop with the same name and no action.
        expect(
          find.bySemanticsLabel(entry.value),
          findsOneWidget,
          reason: '${entry.key} must be one focus stop',
        );
      }
      handle.dispose();
    });

    testWidgets('the menu opens as a box with Redigera, Veckomeny, Inköpslista '
        'and Dela on top, and Dela offers both ways to share', (tester) async {
      await pumpDetailView(tester);
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.recipeMenuWeekMenu), findsOneWidget);
      expect(find.text(l10n.recipeMenuShoppingList), findsOneWidget);
      final share = find.byKey(
        const ValueKey('test-recipe-detail-share-recipe'),
      );
      expect(share, findsOneWidget);

      await tester.tap(share);
      await tester.pumpAndSettle();

      expect(find.text(l10n.recipeShareWithFriends), findsOneWidget);
      expect(find.text(l10n.recipeShareExternal), findsOneWidget);
    });

    testWidgets('a featured menu button is announced once and can be '
        'activated', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpDetailView(tester);
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();

      final share = find.descendant(
        of: find.byKey(const ValueKey('test-recipe-detail-share-recipe')),
        matching: find.byType(InkWell),
      );
      expect(announcedLines(tester, share), [l10n.commonShare]);
      expectNothingAnnouncedTwice(tester, share);
      expectActivatable(tester, share);
      handle.dispose();
    });

    testWidgets('at double text size the four featured buttons still fit the '
        'menu without clipping', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpDetailView(tester);
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final word = find.text(l10n.recipeMenuShoppingList);
      expect(word, findsOneWidget);
      final cell = find.ancestor(
        of: word,
        matching: find.byType(ButleryTapTarget),
      );
      final text = tester.widget<Text>(word);
      final natural = TextPainter(
        text: TextSpan(text: l10n.recipeMenuShoppingList, style: text.style),
        textDirection: TextDirection.ltr,
        textScaler: const TextScaler.linear(2.0),
      )..layout();
      final cellRect = tester.getRect(cell.first);
      expect(
        natural.width,
        greaterThan(cellRect.width),
        reason: 'premise: at 2x the word is wider than its cell',
      );
      final drawn = tester.getRect(word);
      expect(drawn.left, greaterThanOrEqualTo(cellRect.left - 0.5));
      expect(drawn.right, lessThanOrEqualTo(cellRect.right + 0.5));
    });
  });

  group(
    'RecipeDetailView — the original is always within reach (BUT-2598)',
    () {
      Future<void> openMenu(WidgetTester tester) async {
        await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
        await tester.pumpAndSettle();
      }

      testWidgets(
        '"Från {sajt}" opens it, and the menu does not say it twice',
        (
          tester,
        ) async {
          recipe = recipe.copyWith(sourceUrl: 'https://www.matbloggen.se/a');
          await pumpDetailView(tester);
          await openMenu(tester);
          expect(find.text(l10nOf(tester).recipeCompareMenu), findsNothing);
          Navigator.of(tester.element(find.byType(RecipeDetailView))).pop();
          await tester.pumpAndSettle();

          final link = find.textContaining('matbloggen.se');
          await tester.ensureVisible(link);
          await tester.tap(link);
          await tester.pumpAndSettle();
          expect(find.byType(RecipeCompareView), findsOneWidget);
        },
      );

      testWidgets('a pasted recipe has no link and gets the menu row', (
        tester,
      ) async {
        recipe = recipe.copyWith(
          sourceArtefact: SourceArtefact(
            type: SourceArtefactType.textPaste,
            payload: 'Klistrat',
            fetchedAt: DateTime(2026, 11, 2),
          ),
        );
        await pumpDetailView(tester);
        await openMenu(tester);
        await tester.tap(find.text(l10nOf(tester).recipeCompareMenu));
        await tester.pumpAndSettle();
        expect(find.byType(RecipeCompareView), findsOneWidget);
      });

      testWidgets('after an update Ångra is offered on the recipe, and says so '
          'when it could not be done', (tester) async {
        recipe = recipe.copyWith(sourceUrl: 'https://www.matbloggen.se/a');
        await pumpDetailView(tester);
        final l10n = l10nOf(tester);
        final link = find.textContaining('matbloggen.se');
        await tester.ensureVisible(link);
        await tester.tap(link);
        await tester.pumpAndSettle();

        var undone = 0;
        Navigator.of(
          tester.element(find.byType(RecipeCompareView)),
        ).pop<OriginalUndo>(() async {
          undone++;
          return false;
        });
        await tester.pumpAndSettle();
        expect(find.text(l10n.recipeDiffSaved), findsOneWidget);
        await tester.tap(find.text(l10n.commonUndo));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(undone, 1);
        expect(find.textContaining(l10n.recipeDiffUndoFailed), findsOneWidget);
      });
    },
  );

  group('RecipeDetailView — favorite-toggle announce (BUT-905/BUT-1212)', () {
    testWidgets('favoriting announces a11yRecipeFavorited to screen readers', (
      tester,
    ) async {
      // Proves: tapping the heart on an unfavorited recipe announces the new
      // favorited state on the real accessibility channel — the icon swap
      // alone conveys nothing to a screen reader.
      final announces = AnnounceChannel.arm(tester);
      await pumpDetailView(tester);

      await tapFavorite(tester);

      final l10n = l10nOf(tester);
      expect(announces.messages, contains(l10n.a11yRecipeFavorited));
      expect(announces.messages, isNot(contains(l10n.a11yRecipeUnfavorited)));
      verify(
        () => recipeService.toggleFavorite(
          recipe.id,
          true,
          fallbackRecipe: any(named: 'fallbackRecipe'),
        ),
      ).called(1);
    });

    testWidgets('unfavoriting announces a11yRecipeUnfavorited', (tester) async {
      // Proves: the announce tracks the toggle both ways — favorited then
      // unfavorited, in order, with no spurious extra announcements.
      final announces = AnnounceChannel.arm(tester);
      await pumpDetailView(tester);

      await tapFavorite(tester);
      await tapFavorite(tester);

      final l10n = l10nOf(tester);
      expect(
        announces.messages,
        [l10n.a11yRecipeFavorited, l10n.a11yRecipeUnfavorited],
        reason: 'each tap must announce exactly the state it produced',
      );
    });

    testWidgets('a failed toggle announces the reverted (true) state, not the '
        'optimistic one', (tester) async {
      // Proves: the announce reads viewModel.recipe.isFavorite AFTER the await
      // — when the service rejects the toggle the VM reverts the optimistic
      // flip, and the screen reader must hear the truth (still unfavorited),
      // matching the heart the sighted user sees revert.
      when(
        () => recipeService.toggleFavorite(
          any(),
          any(),
          fallbackRecipe: any(named: 'fallbackRecipe'),
        ),
      ).thenAnswer((_) async => false);

      final announces = AnnounceChannel.arm(tester);
      await pumpDetailView(tester);

      await tapFavorite(tester);

      final l10n = l10nOf(tester);
      expect(
        announces.messages,
        [l10n.a11yRecipeUnfavorited],
        reason: 'announcement must reflect the reverted state on failure',
      );
    });
  });

  testWidgets('a private recipe reads pictures only when opened', (
    tester,
  ) async {
    await pumpDetailView(tester);
    final l10n = l10nOf(tester);
    final fold = find.text(l10n.cookSnapSectionTitle);
    await tester.ensureVisible(fold);
    await tester.pump();
    expect(cookSnapService.watchCalls, 0);
    verifyNever(() => socialVm.refreshComments(any()));
    await tester.tap(fold);
    await tester.pump();
    await tester.pump();
    expect(cookSnapService.watchCalls, 1);
    expect(find.text(l10n.cookSnapEmptyTitle), findsWidgets);
    verifyNever(() => socialVm.refreshComments(any()));
  });

  group('RecipeDetailView — the folded Lagade detta row', () {
    setUp(() {
      recipe = recipe.copyWith(isPublic: true);
      recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    });
    testWidgets('says how many posts it holds without opening', (tester) async {
      cookSnapService.snaps = [
        for (final id in ['a', 'b'])
          CookSnap(
            id: id,
            recipeId: recipe.id,
            userId: 'u_$id',
            userDisplayName: 'Anna',
            photoUrls: const ['https://example.com/x.jpg'],
          ),
      ];
      await pumpDetailView(tester);
      final l10n = l10nOf(tester);
      final row = find.text(l10n.cookSnapFoldSummary(2));
      await tester.ensureVisible(row);
      expect(row, findsOneWidget);
      expect(find.byTooltip(l10n.cookSnapAddTooltip), findsNothing);
    });

    testWidgets('says nobody has cooked it yet when there are no posts', (
      tester,
    ) async {
      await pumpDetailView(tester);
      final l10n = l10nOf(tester);
      final row = find.text(l10n.cookSnapEmptyTitle);
      await tester.ensureVisible(row);
      expect(row, findsOneWidget);
    });
  });

  group(
    'RecipeDetailView — cook-snap visibility wiring (BUT-1214/BUT-1231)',
    () {
      /// Scrolls the gallery's add affordance into view, taps it, and resolves
      /// the image-source bottom sheet with the gallery option — landing on
      /// whatever the production flow shows next (visibility dialog for
      /// public/shared recipes, direct upload for private ones).
      Future<void> startAddSnapFlow(WidgetTester tester) async {
        await pumpDetailView(tester);

        final fold = find.text(l10nOf(tester).cookSnapSectionTitle);
        await tester.ensureVisible(fold);
        await tester.pump();
        await tester.tap(fold);
        await tester.pump();

        final addButton = find.byTooltip(
          l10nOf(tester).cookSnapAddTooltip,
        );
        await tester.ensureVisible(addButton);
        await tester.pump();
        await tester.tap(addButton);
        // Modal bottom sheet slide-in.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final l10n = l10nOf(tester);
        await tester.tap(find.text(l10n.commonSelectFromGallery));
        // Sheet pops, then (for non-private recipes) the dialog fades in.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      Finder onlyMeRadio() =>
          find.byKey(const ValueKey('cook-snap-visibility-only-me'));

      Finder inDialog(Finder matching) =>
          find.descendant(of: find.byType(AlertDialog), matching: matching);

      group('public recipe (dialog fires)', () {
        setUp(() {
          // The visibility dialog only appears when the snap has an audience
          // beyond the author — a public recipe is the simplest such case.
          // Still owned by the test user; personal type keeps the sharing-
          // status section short-circuited.
          recipe = RecipeFactory.build(
            id: 'recipe-snap-1',
            title: 'Pannkakor',
            createdBy: _testUserId,
            isPublic: true,
            ingredients: ['3 ägg', '6 dl mjölk', '2.5 dl vetemjöl'],
            instructions: ['Vispa smeten.', 'Grädda i stekpanna.'],
          );
          recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
        });

        testWidgets('"Bara jag" choice reaches addCookSnap as '
            'CookSnapVisibility.onlyMe', (tester) async {
          // Proves: the per-snap privacy override survives the whole chain
          // dialog → vm.addSnap → service.addCookSnap. Every link defaults to
          // sameAsRecipe, so dropping any forward compiles clean and silently
          // shares an author-only photo — this is the regression BUT-1214
          // pinned at the service→doc link; this test pins the dialog→service
          // half.
          await startAddSnapFlow(tester);
          expect(
            onlyMeRadio(),
            findsOneWidget,
            reason: 'public recipe must show the visibility dialog',
          );

          await tester.tap(onlyMeRadio());
          await tester.pump();
          final l10n = l10nOf(tester);
          await tester.tap(inDialog(find.text(l10n.cookSnapVisibilityConfirm)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(cookSnapService.addCalls, 1);
          expect(cookSnapService.lastVisibility, CookSnapVisibility.onlyMe);
          expect(cookSnapService.lastRecipeId, recipe.id);
          expect(cookSnapService.lastSource, ImageSource.gallery);
        });

        testWidgets(
          'confirming without changing the radio uploads sameAsRecipe',
          (tester) async {
            // Proves: the dialog's default selection is "Samma som receptet" —
            // a regression preselecting onlyMe (or forwarding garbage) would
            // hide every confirmed-by-default snap from the recipe's audience.
            await startAddSnapFlow(tester);

            final l10n = l10nOf(tester);
            await tester.tap(
              inDialog(find.text(l10n.cookSnapVisibilityConfirm)),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));

            expect(cookSnapService.addCalls, 1);
            expect(
              cookSnapService.lastVisibility,
              CookSnapVisibility.sameAsRecipe,
            );
          },
        );

        testWidgets(
          'tapping "Bara jag" marks it selected (and deselects the default) '
          'before confirm',
          (tester) async {
            // Proves: the tap gives immediate selection feedback. The square
            // restyle replaced RadioListTile (selection rendered for free from
            // groupValue) with a hand-rolled tile whose selected state must be
            // re-rendered via setDialogState and is exposed through
            // Semantics(selected:) per the radio-picker a11y rule. A regression
            // mutating `selected` without setState would still pass the
            // service-level pin above (the pop value is right) while the user
            // sees no selection change and screen readers announce the wrong
            // choice — this is the only test that catches it.
            final handle = tester.ensureSemantics();
            await startAddSnapFlow(tester);

            final sameTile = find.byKey(
              const ValueKey('cook-snap-visibility-same'),
            );
            expect(
              tester.getSemantics(sameTile),
              isSemantics(isSelected: true),
              reason: '"Samma som receptet" must start selected',
            );
            expect(
              tester.getSemantics(onlyMeRadio()),
              isSemantics(isSelected: false),
            );

            await tester.tap(onlyMeRadio());
            await tester.pump();

            expect(
              tester.getSemantics(onlyMeRadio()),
              isSemantics(isSelected: true),
              reason: 'tapping "Bara jag" must visibly select it',
            );
            expect(
              tester.getSemantics(sameTile),
              isSemantics(isSelected: false),
              reason: 'single-choice picker: the default must deselect',
            );

            handle.dispose();
          },
        );

        testWidgets('cancelling the visibility dialog uploads nothing', (
          tester,
        ) async {
          // Proves: cancel means cancel — the dialog is a consent gate, so
          // backing out must not fall through to an upload with the default
          // visibility.
          await startAddSnapFlow(tester);

          final l10n = l10nOf(tester);
          await tester.tap(inDialog(find.text(l10n.commonCancel)));
          // Dialog pop transition (~150ms fade) must finish before asserting
          // it left the tree.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          expect(
            onlyMeRadio(),
            findsNothing,
            reason: 'dialog must be dismissed',
          );
          expect(
            cookSnapService.addCalls,
            0,
            reason: 'cancel must not upload anything',
          );
        });
      });

      testWidgets('a snap queued offline tells the user the photos wait', (
        tester,
      ) async {
        // Proves: the queued result is shown as a message, not as an error or
        // silence; an ordinary add shows no such message.
        cookSnapService.nextResult = const CookSnapAddResult.queued();
        await startAddSnapFlow(tester);
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.text(l10nOf(tester).cookSnapQueuedOffline),
          findsOneWidget,
        );
      });

      testWidgets('a created snap shows no offline message', (tester) async {
        await startAddSnapFlow(tester);
        await tester.pump(const Duration(milliseconds: 100));

        expect(cookSnapService.addCalls, 1);
        expect(find.text(l10nOf(tester).cookSnapQueuedOffline), findsNothing);
      });

      testWidgets(
        'private recipe skips the dialog and uploads with sameAsRecipe',
        (tester) async {
          // Proves: the BUT-1214 "private recipes add no friction" rule — the
          // audience is already author-only, so no dialog appears AND the upload
          // still happens (a regression gating the upload on the never-shown
          // dialog would silently break adding snaps to personal recipes).
          // Uses the outer setUp's private personal recipe unchanged.
          await startAddSnapFlow(tester);

          expect(
            onlyMeRadio(),
            findsNothing,
            reason: 'private recipe must not show the visibility dialog',
          );
          expect(
            cookSnapService.addCalls,
            1,
            reason: 'upload must proceed without the dialog',
          );
          expect(
            cookSnapService.lastVisibility,
            CookSnapVisibility.sameAsRecipe,
          );
          expect(cookSnapService.lastRecipeId, recipe.id);
        },
      );
    },
  );

  group(
    'RecipeDetailView — structured-first portion scaling (BUT-444/BUT-1233)',
    () {
      setUp(() {
        // The last unpinned link in the BUT-444 chain: the call-site named arg
        // in recipe_detail_content.dart (`structuredIngredients:
        // viewModel.recipe.structuredIngredients`). Every layer below it
        // defaults null → legacy string path, so dropping the forward compiles
        // clean while the detail view silently mangles "ca"-style lines.
        // The fixture line defeats the string parser by design.
        const lines = ['ca 2,5 dl vispgrädde', '3 ägg', '4 msk socker'];
        final base = RecipeFactory.build(
          id: 'recipe-scale-1',
          title: 'Pannacotta',
          createdBy: _testUserId,
          portions: 4,
          ingredients: lines,
          instructions: ['Koka upp grädden.', 'Kyl och servera.'],
        );
        // Recipe.structuredIngredients only serves the stored list when EVERY
        // entry is index-aligned (raw == ingredients[i]); any mismatch degrades
        // the whole list to rawOnly entries, which would silently re-route this
        // test through the string path — hence rawOnly companions for the two
        // unstructured lines. RecipeCore.copyWith preserves the id; the test
        // RecipeFactory doesn't expose structuredIngredients.
        recipe = Recipe(
          core: base.core.copyWith(
            structuredIngredients: [
              const RecipeIngredient(
                amount: 2.5,
                unit: 'dl',
                name: 'vispgrädde',
                raw: 'ca 2,5 dl vispgrädde',
              ),
              RecipeIngredient.rawOnly(lines[1]),
              RecipeIngredient.rawOnly(lines[2]),
            ],
          ),
          type: RecipeType.personal,
        );
        recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
      });

      testWidgets(
        'doubling portions renders the persisted-amount scale (5 dl), not '
        'the string-path mangle (2 dl)',
        (tester) async {
          // Proves: the detail view forwards recipe.structuredIngredients into
          // the portion scaler, so a string-unscalable line ("ca 2,5 dl
          // vispgrädde", amount 2.5) scales on its persisted amount when the
          // user doubles portions 4 → 8. If the call-site named arg is dropped,
          // the v1 string parser coerces "ca 2,5" to 1.0 and drops the "ca",
          // rendering 2 dl at factor 2 — the documented-wrong legacy contract
          // pinned in portion_scaler_orchestration_test.dart.
          await pumpDetailView(tester);

          final plusButton = find.descendant(
            of: find.byType(PortionScaler),
            matching: find.byIcon(ButleryIcons.plus),
          );
          await tester.ensureVisible(plusButton);
          await tester.pump();

          // One increment per tap: 4 → 5 → 6 → 7 → 8 (factor 2.0). The short
          // pump between taps drains the setState + bounce animation enough for
          // the next hit test; the harness never uses pumpAndSettle.
          for (var i = 0; i < 4; i++) {
            await tester.tap(plusButton);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
          }

          // The whole line, exact: textContaining('5 dl') would false-pass on
          // an unscaled 'ca 2,5 dl vispgrädde' rendered verbatim.
          expect(
            find.text('5 dl vispgrädde'),
            findsOneWidget,
            reason:
                '2,5 dl at factor 2 must render as 5 dl — its absence means '
                'the structured route never ran for the detail view',
          );
          expect(
            find.text('2 dl vispgrädde'),
            findsNothing,
            reason:
                'the v1 string path mangles "ca 2,5 dl" to 2 dl at factor 2 '
                '— seeing it means the call site dropped the '
                'structuredIngredients forward and fell back to legacy scaling',
          );
        },
      );
    },
  );

  // Q6-08 = A (produktbeslut 2026-09-27): the menu per role
  // A member of someone else's shared recipe sees
  // "Föreslå ändring" where the owner sees Redigera, and no row that
  // writes the recipe (Radera is the owner's alone). The role comes
  // from the recipe's owner id and member map, never from the screen.
  group('RecipeDetailView — the menu follows who you are (Q6-08)', () {
    const owner = 'friend-owner-456';

    void seed(Recipe r) {
      recipe = r;
      recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    }

    Recipe othersRecipe({required bool shareWithMe}) => RecipeFactory.build(
      id: 'recipe-shared-q608',
      title: 'Olles pannkakor',
      createdBy: owner,
      ingredients: ['3 dl mjöl', '6 dl mjölk', '3 ägg'],
      instructions: ['Vispa smeten.', 'Stek tunna pannkakor.'],
      socialData: RecipeSocialData(
        ownerId: owner,
        memberPermissions: shareWithMe
            ? const {_testUserId: ResourcePermission.editor}
            : const {'someone-else': ResourcePermission.editor},
      ),
    );

    Future<void> openMenu(WidgetTester tester) async {
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
          return;
        }
        previousOnError?.call(details);
      };
      try {
        await tester.tap(find.byIcon(ButleryIcons.moreVertical));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      } finally {
        FlutterError.onError = previousOnError;
      }
    }

    testWidgets('the owner edits', (tester) async {
      await pumpDetailView(tester);
      await openMenu(tester);
      final l10n = l10nOf(tester);
      expect(find.text(l10n.recipeEdit), findsOneWidget);
      expect(find.text(l10n.recipeSuggestChange), findsNothing);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-delete')),
        findsOneWidget,
      );
    });

    testWidgets('a member suggests a change instead, and cannot delete', (
      tester,
    ) async {
      seed(othersRecipe(shareWithMe: true));
      await pumpDetailView(tester);
      await openMenu(tester);
      final l10n = l10nOf(tester);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-suggest-change')),
        findsOneWidget,
      );
      expect(find.text(l10n.recipeSuggestChange), findsOneWidget);
      expect(find.text(l10n.recipeEdit), findsNothing);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-edit')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('test-recipe-detail-delete')),
        findsNothing,
      );
      expect(find.text(l10n.recipeUpdateTags), findsNothing);
      expect(find.text(l10n.recipeEditTags), findsNothing);
    });

    testWidgets('someone the recipe is not shared with gets neither', (
      tester,
    ) async {
      seed(othersRecipe(shareWithMe: false));
      await pumpDetailView(tester);
      await openMenu(tester);
      final l10n = l10nOf(tester);
      expect(find.text(l10n.recipeEdit), findsNothing);
      expect(find.text(l10n.recipeSuggestChange), findsNothing);
      expect(
        find.byKey(const ValueKey('test-recipe-detail-delete')),
        findsNothing,
      );
    });
  });
}
