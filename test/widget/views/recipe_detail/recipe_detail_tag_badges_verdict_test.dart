/// BUT-2550: the recipe page's allergen and diet badges show the shared
/// verdict, so a FREE the tagger gave on a partly read recipe is not shown as
/// free.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_metadata.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';
import 'package:butlery/widgets/tagging/tag_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

class _MockTaggingService extends Mock implements TaggingService {}

void main() {
  late MockUnifiedRecipeService recipeService;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    recipeService = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    final userService = MockUserService();
    when(() => userService.allergenPreferences).thenReturn(
      const UserAllergenPreferences(
        trackedAllergens: {'gluten'},
        trackedDietary: {'vegetarisk'},
      ),
    );
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);
    final socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);
    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(true);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offline);
    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  final sv = AppLocalizationsSv();

  /// Spår B 3c: the badges sit in the sheet the Om receptet row opens.
  Future<void> openAbout(WidgetTester tester) async {
    await Scrollable.ensureVisible(
      tester.element(find.text(sv.recipeAboutTitle)),
      alignment: 0.3,
    );
    await tester.pump();
    await tester.tap(find.text(sv.recipeAboutTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pump(
    WidgetTester tester, {
    required double coverage,
    TriState gluten = TriState.free,
    bool open = true,
  }) async {
    final recipe =
        RecipeFactory.build(
          id: 'badges-1',
          title: 'Pannkakor',
          ingredients: ['3 dl mjöl', '6 dl mjölk', '3 ägg'],
          imageUrls: [],
        ).copyWith(
          tagResult: TagResult(
            tags: const {},
            allergenStatus: {'gluten': gluten},
            dietaryStatus: const {'vegetarisk': TriState.free},
            coverage: coverage,
            generatedAt: DateTime(2026, 1, 1),
            generatorVersion: kTagGeneratorVersion,
          ),
        );
    recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: RecipeDetailView(recipe: recipe),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    if (open) await openAbout(tester);
  }

  List<TriState> rowStatus(
    WidgetTester tester,
    ChoiceKeyKind kind,
    String key,
  ) => [
    for (final row in tester.widgetList<StatusRow>(find.byType(StatusRow)))
      if (row.kind == kind && row.keyName == key) row.status,
  ];
  List<TriState> dietRows(WidgetTester tester) =>
      rowStatus(tester, ChoiceKeyKind.diet, 'vegetarisk');
  List<TriState> glutenRows(WidgetTester tester) =>
      rowStatus(tester, ChoiceKeyKind.allergen, 'gluten');

  testWidgets('a fully read recipe shows its free diet and allergen as free', (
    tester,
  ) async {
    await pump(tester, coverage: 1.0);

    expect(dietRows(tester), [TriState.free]);
    expect(glutenRows(tester), [TriState.free]);
  });

  testWidgets('a partly read recipe shows neither as free', (tester) async {
    await pump(tester, coverage: 0.5);

    expect(dietRows(tester), [TriState.unknown]);
    expect(glutenRows(tester), isNot(contains(TriState.free)));
  });

  testWidgets('a contained allergen: the red tag under the facts with the '
      'short note in it, and the full disclaimer once, in the sheet the row '
      'opens', (tester) async {
    await pump(tester, coverage: 1.0, gluten: TriState.contains, open: false);

    final row = find.byType(RecipeAllergenRow);
    expect(row, findsOneWidget);
    expect(
      tester.widget<TagStatusBadge>(find.byType(TagStatusBadge)).tone,
      TagStatusTone.danger,
    );
    // Below the facts and the nutrition line, in the head card (R-61).
    final rowRect = tester.getRect(row);
    expect(
      rowRect.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byType(RecipeDetailMetadata)).bottom,
      ),
    );
    expect(
      rowRect.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byType(RecipeNutritionSection)).bottom,
      ),
    );
    // The head carries the short note, and neither the full disclaimer nor
    // the assessment.
    expect(find.byType(TagResultDisplay, skipOffstage: false), findsNothing);
    final disclaimer = find.byType(AllergenDisclaimer, skipOffstage: false);
    expect(disclaimer, findsNothing);
    expect(
      find.descendant(of: row, matching: find.text(sv.recipeAllergenRowNote)),
      findsOneWidget,
    );

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(glutenRows(tester), [TriState.contains]);
    expect(
      find.descendant(of: find.byType(RecipeAboutSheet), matching: disclaimer),
      findsOneWidget,
    );
    expect(disclaimer, findsOneWidget);
  });

  Finder rowTexts() => find.descendant(
    of: find.byType(RecipeAllergenRow),
    matching: find.byType(Text),
  );

  testWidgets('a partly read recipe: the neutral tag under the fact row '
      'names gluten and carries the short note; tapped, the sheet says "Ej '
      'kontrollerat" and carries the full disclaimer', (
    tester,
  ) async {
    await pump(tester, coverage: 0.5, open: false);

    final row = find.byType(RecipeAllergenRow);
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text(sv.allergenTagUnchecked('Gluten')),
      ),
      findsOneWidget,
    );
    final rowRect = tester.getRect(row);
    expect(
      rowRect.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byType(RecipeDetailMetadata)).bottom,
      ),
    );
    final disclaimer = find.byType(AllergenDisclaimer, skipOffstage: false);
    expect(disclaimer, findsNothing);
    expect(
      find.descendant(of: row, matching: find.text(sv.recipeAllergenRowNote)),
      findsOneWidget,
    );

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final mark = find.descendant(
      of: find.byType(RecipeAboutSheet),
      matching: find.byKey(StatusRows.uncheckedKey),
    );
    expect(mark, findsOneWidget);
    expect(disclaimer, findsOneWidget);
    expect(
      find.descendant(of: find.byType(RecipeAboutSheet), matching: disclaimer),
      findsOneWidget,
    );
  });

  testWidgets('a degraded tagger on a fully read FREE recipe: nothing at the '
      'top; opened, the Om receptet sheet says it', (tester) async {
    final tagging = _MockTaggingService();
    when(() => tagging.isInDegradedMode).thenReturn(true);
    TestServiceLocator.registerMock<TaggingService>(tagging);
    await pump(tester, coverage: 1.0, open: false);

    expect(rowTexts(), findsNothing);
    expect(find.text(sv.taggingDegradedWarning), findsNothing);

    await openAbout(tester);

    expect(
      find.descendant(
        of: find.byType(RecipeAboutSheet),
        matching: find.text(sv.taggingDegradedWarning),
      ),
      findsOneWidget,
    );
  });
}
