// BUT-2218: three recipe-detail controls no a11y-matrix fixture rendered were
// under the 48 dp touch target (tokens.json touchTarget.min): the remove-own-
// rating X, the personal tags' "Visa alla" button and its "+N till" chip. Each
// test renders the control and asserts the size of the tappable itself, and
// that a press in the added space (not on the glyph or label) still reaches it.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/operations/social_recipe_operations.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_metadata.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/services/user_service.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/widgets/common/star_rating_row.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';
import '../../../test_support/semantics_announcement.dart';

// The remove control shows only for a shared recipe the user has rated.
class _RatedSocial extends FakeSocialRecipeOperations {
  @override
  Future<Map<String, dynamic>?> getUserRating(String recipeId) async => {
    'rating': 4.0,
  };
}

class _RatedRecipeService extends MockUnifiedRecipeService {
  final _social = _RatedSocial();

  @override
  SocialRecipeOperations get social => _social;
}

Widget _app(Widget child) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    locale: const Locale('sv', 'SE'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

final _summary = find.descendant(
  of: find.byWidgetPredicate(
    (w) =>
        w is ButleryFactButton &&
        w.semanticLabel == AppLocalizationsSv().recipeRatingSheetTitle,
  ),
  matching: find.byType(ButleryTapTarget),
);

Future<void> _openRatingSheet(WidgetTester tester) async {
  await tester.tap(_summary);
  await tester.pumpAndSettle();
}

void main() {
  const min = AppDimensions.minTouchTarget;
  final sv = AppLocalizationsSv();

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  testWidgets('the remove-own-rating control in the rating sheet is at least '
      '48 x 48 dp and a press beside the label opens the confirmation', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'rated-1',
      rating: 4.0,
      type: RecipeType.shared,
    );
    final service = _RatedRecipeService()
      ..setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    final vm = RecipeDetailViewModel(recipe: recipe, recipeService: service);
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      _app(
        RecipeDetailMetadata(
          viewModel: vm,
          currentPortions: 4,
          isScaled: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await _openRatingSheet(tester);

    final control = find.ancestor(
      of: find.text(sv.a11yRemoveOwnRating),
      matching: find.bySubtype<TextButton>(),
    );
    expect(control, findsOneWidget);
    final size = tester.getSize(control);
    expect(size.width, greaterThanOrEqualTo(min));
    expect(size.height, greaterThanOrEqualTo(min));

    // 2 dp inside the corner: well clear of the label.
    final corner = tester.getTopLeft(control) + const Offset(2, 2);
    expect(
      tester.getRect(find.text(sv.a11yRemoveOwnRating)).contains(corner),
      isFalse,
    );
    await tester.tapAt(corner);
    await tester.pumpAndSettle();
    expect(find.text(sv.ratingRemoveTitle), findsOneWidget);
  });

  testWidgets('each star button in the rating sheet is at least 48 x 48 dp', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'rated-stars',
      rating: 4.0,
      type: RecipeType.shared,
    );
    final service = _RatedRecipeService()
      ..setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    final vm = RecipeDetailViewModel(recipe: recipe, recipeService: service);
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      _app(
        RecipeDetailMetadata(
          viewModel: vm,
          currentPortions: 4,
          isScaled: false,
        ),
      ),
    );
    await tester.pump();
    await _openRatingSheet(tester);

    final stars = find.descendant(
      of: find.byType(StarRatingRow),
      matching: find.byType(InkWell),
    );
    expect(stars, findsNWidgets(5));
    for (var i = 0; i < 5; i++) {
      final size = tester.getSize(stars.at(i));
      expect(size.width, greaterThanOrEqualTo(min), reason: 'star ${i + 1}');
      expect(size.height, greaterThanOrEqualTo(min), reason: 'star ${i + 1}');
    }
  });

  // BUT-2218: on the narrowest phone (Breakpoints.mobileSmall, 320 dp) and at
  // double text size, the metadata row wraps rather than overflowing, the
  // rating summary stays whole on screen.
  for (final (width, scale) in [(320.0, 1.0), (360.0, 2.0)]) {
    testWidgets('the metadata row and rating summary fit at $width dp, '
        'text x$scale', (tester) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final recipe = RecipeFactory.build(
        id: 'rated-narrow',
        rating: 4.5,
        type: RecipeType.shared,
      );
      final service = _RatedRecipeService()
        ..setRecipeState(recipes: [recipe], isInitialized: true);
      TestServiceLocator.registerMock<UnifiedRecipeService>(service);
      TestServiceLocator.registerMock<RecipeCookingService>(
        MockFactory.createRecipeCookingService(),
      );
      final vm = RecipeDetailViewModel(recipe: recipe, recipeService: service);
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: Size(width, 1600),
            textScaler: TextScaler.linear(scale),
          ),
          child: _app(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: RecipeDetailMetadata(
                viewModel: vm,
                currentPortions: 4,
                isScaled: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(_summary, findsOneWidget);
      final summary = tester.getRect(_summary);
      expect(summary.left, greaterThanOrEqualTo(16));
      expect(summary.right, lessThanOrEqualTo(width - 16));
      expect(summary.height, lessThan(min));
      final row = tester.getRect(find.byType(Wrap).first);
      expect(row.right, lessThanOrEqualTo(width - 16));
    });
  }

  group('tight facts keep their reach', () {
    final cookLink = find.byKey(
      const ValueKey('test-recipe-detail-mark-cooked'),
    );
    final portions = find.byWidgetPredicate(
      (w) => w is ButleryFactButton && w.semanticLabel == sv.nutritionButton,
    );

    Future<void> pumpMetadata(
      WidgetTester tester, {
      required bool cooked,
    }) async {
      var recipe = RecipeFactory.build(
        id: 'tight-1',
        rating: 4.0,
        type: RecipeType.shared,
      );
      if (cooked) {
        recipe = recipe.copyWith(
          cookCount: 3,
          lastCookedAt: DateTime.now().subtract(const Duration(days: 5)),
        );
      }
      final service = _RatedRecipeService()
        ..setRecipeState(recipes: [recipe], isInitialized: true);
      TestServiceLocator.registerMock<UnifiedRecipeService>(service);
      TestServiceLocator.registerMock<RecipeCookingService>(
        MockFactory.createRecipeCookingService(),
      );
      final vm = RecipeDetailViewModel(recipe: recipe, recipeService: service);
      addTearDown(vm.dispose);
      await tester.pumpWidget(
        _app(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: ButleryExpandedHitArea(
              reach: RecipeDetailSharedWidgets.metadataReach,
              child: RecipeDetailMetadata(
                viewModel: vm,
                currentPortions: 4,
                isScaled: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    bool reaches(WidgetTester tester, Offset at, Finder target) {
      final result = HitTestResult();
      tester.binding.hitTestInView(result, at, tester.view.viewId);
      final box = target.evaluate().first.renderObject!;
      return result.path.any((e) => identical(e.target, box));
    }

    // Distance below the link's drawn box at which a touch still reaches it.
    double linkReachBelow(WidgetTester tester) {
      final rect = tester.getRect(
        find.descendant(
          of: cookLink,
          matching: find.byType(ButleryTapTarget),
        ),
      );
      var d = 0.0;
      while (d < 60 &&
          reaches(
            tester,
            Offset(rect.center.dx, rect.bottom + d + 0.5),
            cookLink,
          )) {
        d += 0.5;
      }
      return d;
    }

    double linkReachAbove(WidgetTester tester) {
      final rect = tester.getRect(
        find.descendant(
          of: cookLink,
          matching: find.byType(ButleryTapTarget),
        ),
      );
      var d = 0.0;
      while (d < 60 &&
          reaches(
            tester,
            Offset(rect.center.dx, rect.top - d - 0.5),
            cookLink,
          )) {
        d += 0.5;
      }
      return d;
    }

    testWidgets(
      'a press 6 dp above the rating summary opens the rating sheet',
      (tester) async {
        await pumpMetadata(tester, cooked: false);
        final rect = tester.getRect(_summary);
        await tester.tapAt(Offset(rect.center.dx, rect.top - 6));
        await tester.pumpAndSettle();
        expect(find.byType(StarRatingRow), findsOneWidget);
      },
    );

    testWidgets(
      'a press just below the portion fact reaches it, one past its reach does not',
      (
        tester,
      ) async {
        await pumpMetadata(tester, cooked: false);
        final rect = tester.getRect(
          find.descendant(
            of: portions,
            matching: find.byType(ButleryTapTarget),
          ),
        );
        expect(
          reaches(tester, Offset(rect.center.dx, rect.bottom + 10), portions),
          isFalse,
          reason: 'beyond the 4 dp half-gap the touch is not the fact\'s',
        );
        expect(
          reaches(tester, Offset(rect.center.dx, rect.bottom + 3), portions),
          isTrue,
        );
      },
    );

    testWidgets('the cook link reaches 29.5 dp or more, not cooked before', (
      tester,
    ) async {
      await pumpMetadata(tester, cooked: false);
      final rect = tester.getRect(
        find.descendant(
          of: cookLink,
          matching: find.byType(ButleryTapTarget),
        ),
      );
      final above = linkReachAbove(tester);
      final below = linkReachBelow(tester);
      // The reach is 8 dp; the probe steps in 0.5 dp, so 7.5 is the 8 dp edge.
      expect(rect.height + above + below, greaterThanOrEqualTo(29.5));
    });

    testWidgets('the cook link reaches 29.5 dp or more, cooked before', (
      tester,
    ) async {
      await pumpMetadata(tester, cooked: true);
      final rect = tester.getRect(
        find.descendant(
          of: cookLink,
          matching: find.byType(ButleryTapTarget),
        ),
      );
      final above = linkReachAbove(tester);
      final below = linkReachBelow(tester);
      // The reach is 8 dp; the probe steps in 0.5 dp, so 7.5 is the 8 dp edge.
      expect(rect.height + above + below, greaterThanOrEqualTo(29.5));
    });
  });

  group('the production title section wraps the facts in the shared reach', () {
    testWidgets('a press 6 dp above the facts opens the rating sheet', (
      tester,
    ) async {
      final recipe = RecipeFactory.build(
        id: 'title-1',
        rating: 4.0,
        type: RecipeType.shared,
      );
      final service = _RatedRecipeService()
        ..setRecipeState(recipes: [recipe], isInitialized: true);
      TestServiceLocator.registerMock<UnifiedRecipeService>(service);
      TestServiceLocator.registerMock<RecipeCookingService>(
        MockFactory.createRecipeCookingService(),
      );
      final vm = RecipeDetailViewModel(recipe: recipe, recipeService: service);
      addTearDown(vm.dispose);
      final userService = MockFactory.createUserService();
      when(() => userService.allergenPreferences).thenReturn(
        const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {},
        ),
      );
      final actions = RecipeDetailActions()..initializeScaling(recipe);
      await tester.pumpWidget(
        ChangeNotifierProvider<UserService>.value(
          value: userService,
          child: _app(
            Builder(
              builder: (context) => RecipeDetailSharedWidgets.buildTitleSection(
                context: context,
                recipe: recipe,
                viewModel: vm,
                actions: actions,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final wrapper = find.ancestor(
        of: find.byType(RecipeDetailMetadata),
        matching: find.byType(ButleryExpandedHitArea),
      );
      expect(wrapper, findsOneWidget);
      expect(
        tester.widget<ButleryExpandedHitArea>(wrapper).reach,
        RecipeDetailSharedWidgets.metadataReach,
      );
      final rect = tester.getRect(_summary);
      await tester.tapAt(Offset(rect.center.dx, rect.top - 6));
      await tester.pumpAndSettle();
      expect(find.byType(StarRatingRow), findsOneWidget);
    });
  });

  group('personal tags overflow', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final recipe = RecipeFactory.build(
        id: 'tags-1',
        ingredients: ['500 g köttfärs'],
        instructions: ['Stek.'],
        personalTagIds: ['a', 'b', 'c', 'd'],
      );
      final service = MockUnifiedRecipeService()
        ..setRecipeState(recipes: [recipe], isInitialized: true);
      TestServiceLocator.registerMock<UnifiedRecipeService>(service);
      final cooking = MockFactory.createRecipeCookingService();
      TestServiceLocator.registerMock<RecipeCookingService>(cooking);
      final vm = RecipeDetailViewModel(
        recipe: recipe,
        recipeService: service,
        cookingService: cooking,
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        _app(
          RecipeDetailContent(
            viewModel: vm,
            scaledIngredients: recipe.ingredients,
            currentPortions: 4,
            onPortionChanged: (_, _) {},
            onImageTap: (_, _) {},
            personalTagNames: const {
              'a': 'Favorit',
              'b': 'Vardag',
              'c': 'Fest',
              'd': 'Helg',
            },
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('the "Visa alla" button is at least 48 dp tall', (
      tester,
    ) async {
      await pump(tester);

      final button = find.ancestor(
        of: find.text(sv.commonShowAllCount(4)),
        matching: find.bySubtype<TextButton>(),
      );
      expect(button, findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(min));
    });

    testWidgets('the "+1 till" chip hit area is at least 48 x 48 dp and a '
        'press beside the chip expands the tags', (tester) async {
      await pump(tester);

      final chip = find.text(sv.commonMoreCount(1));
      final control = find
          .ancestor(of: chip, matching: find.byType(GestureDetector))
          .first;
      final size = tester.getSize(control);
      expect(size.width, greaterThanOrEqualTo(min));
      expect(size.height, greaterThanOrEqualTo(min));

      // 2 dp inside the corner of the 48 dp area is outside the visual chip.
      final chipBox = tester.getRect(
        find.ancestor(of: chip, matching: find.byType(Container)).first,
      );
      final corner = tester.getTopLeft(control) + const Offset(2, 2);
      expect(chipBox.contains(corner), isFalse);
      await tester.tapAt(corner);
      await tester.pump();
      expect(find.text(sv.commonMoreCount(1)), findsNothing);
      expect(find.text('Helg'), findsOneWidget);
    });

    testWidgets('the "+1 till" chip is a shared tap target', (
      tester,
    ) async {
      await pump(tester);

      expect(
        find.ancestor(
          of: find.text(sv.commonMoreCount(1)),
          matching: find.byType(ButleryTapTarget),
        ),
        findsOneWidget,
      );
    });

    testWidgets('rows name their action once and leave the content to their '
        'text', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      final more = find.bySemanticsLabel(RegExp('^Visa fler'));
      expect(more, findsOneWidget);
      expect(announcedLines(tester, more), contains(sv.commonMoreCount(1)));

      final ingredient = find.bySemanticsLabel(RegExp('^Bocka av'));
      expect(ingredient, findsOneWidget);
      expect(announcedLines(tester, ingredient), contains('köttfärs'));

      final substitutions = find.bySemanticsLabel(RegExp('^Visa substitut'));
      expect(substitutions, findsOneWidget);

      for (final row in [more, ingredient, substitutions]) {
        expectNothingAnnouncedTwice(tester, row);
        expectActivatable(tester, row);
      }

      await tester.tap(find.text('Instruktioner'));
      await tester.pumpAndSettle();
      final step = find.bySemanticsLabel(RegExp('^Markera som klart'));
      expect(step, findsOneWidget);
      expect(announcedLines(tester, step), contains('Stek.'));
      expectNothingAnnouncedTwice(tester, step);
      expectActivatable(tester, step);
      handle.dispose();
    });
  });
}
