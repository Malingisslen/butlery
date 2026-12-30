/// BUT-2311 / R-58: a recipe page without a photo has a dark head with a camera for whoever can edit it; a recipe with a photo
/// keeps the ring behind the header icons, as does one without.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_about_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_hero_buttons.dart';
import 'package:butlery/widgets/recipe/recipe_hero_header.dart';
import 'package:butlery/widgets/tagging/tag_result_display/status_rows.dart';
import 'package:butlery/widgets/tagging/tag_status_badge.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _FakeCookSnapService extends Fake implements CookSnapService {
  int watchCount = 0;

  /// Streams handed out in order; once used up, an empty gallery.
  final List<Stream<List<CookSnap>>> queued = [];

  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) {
    watchCount++;
    return queued.isEmpty
        ? Stream.value(const <CookSnap>[])
        : queued.removeAt(0);
  }
}

class _PopsTrue extends StatefulWidget {
  const _PopsTrue();

  @override
  State<_PopsTrue> createState() => _PopsTrueState();
}

class _PopsTrueState extends State<_PopsTrue> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

const _me = 'test-user-123';
const _other = 'friend-user-456';

final heroCamera = find.byWidgetPredicate(
  (w) => w is RecipeHeroButton && w.icon == ButleryIcons.camera,
);

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late _FakeCookSnapService cookSnaps;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    recipeService = MockUnifiedRecipeService();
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
    cookSnaps = _FakeCookSnapService();
    TestServiceLocator.registerMock<CookSnapService>(cookSnaps);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  String? pushedRoute;

  Future<void> pump(
    WidgetTester tester,
    Recipe recipe, {
    Size size = const Size(420, 900),
    bool readOnly = false,
    Recipe? savedAs,
  }) async {
    pushedRoute = null;
    recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);
    tester.view.physicalSize = size;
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
        home: RecipeDetailView(recipe: recipe, readOnly: readOnly),
        onGenerateRoute: (settings) {
          pushedRoute = settings.name;
          if (savedAs != null && settings.name == Routes.editRecipe) {
            // The editor saved: the service holds the new recipe, the route
            // pops `true` as EditRecipeView does after a successful save.
            recipeService.setRecipeState(
              recipes: [savedAs],
              isInitialized: true,
            );
            return MaterialPageRoute<bool>(
              settings: settings,
              builder: (_) => const _PopsTrue(),
            );
          }
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const SizedBox(),
          );
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Color? ringColor(WidgetTester tester) {
    return tester
        .widget<ButleryDisc>(
          find.byKey(const ValueKey('recipe-detail-paper-ring')).first,
        )
        .color;
  }

  testWidgets('no photo, own recipe: the dark head and the camera', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r1',
      title: 'Krämig svamppasta',
      createdBy: _me,
      mealType: 'Middag',
      imageUrls: [],
    );
    await pump(tester, recipe);

    expect(find.byKey(RecipeHeroHeader.areaKey), findsOneWidget);
    final head = find.byType(RecipeHeroHeader);
    expect(
      find.descendant(of: head, matching: find.text('MIDDAG')),
      findsOneWidget,
    );
    final title = tester.widget<Text>(
      find.descendant(of: head, matching: find.text('Krämig svamppasta')),
    );
    expect(title.style!.color, AppTheme.lightTheme.colorScheme.onPrimary);
    expect(heroCamera, findsOneWidget);
    expect(
      find.byTooltip(AppLocalizationsSv().recipeAddPhoto),
      findsOneWidget,
    );
    expect(ringColor(tester), isNot(Colors.transparent));

    // The camera stands on the green area itself.
    final camera = tester.getRect(heroCamera);
    final area = tester.getRect(find.byKey(RecipeHeroHeader.areaKey));
    expect(area.contains(camera.center), isTrue);

    // The camera opens the photo source sheet (cover photo flow), not the editor.
    expect(pushedRoute, isNull);
    await tester.tap(heroCamera);
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizationsSv().commonTakePhoto),
      findsOneWidget,
    );
    expect(pushedRoute, isNull);
  });

  testWidgets('an owner copy shows the Min kopia label under the title', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r-copy',
      title: 'Krämig svamppasta',
      createdBy: _me,
      imageUrls: [],
    ).copyWith(isOwnerCopy: true);
    await pump(tester, recipe);

    expect(find.text('Krämig svamppasta'), findsOneWidget);
    expect(find.text('MIN KOPIA'), findsOneWidget);
  });

  testWidgets('an ordinary recipe shows no Min kopia label', (tester) async {
    final recipe = RecipeFactory.build(
      id: 'r-plain',
      title: 'Krämig svamppasta',
      createdBy: _me,
      imageUrls: [],
    );
    await pump(tester, recipe);

    expect(find.text('MIN KOPIA'), findsNothing);
  });

  testWidgets('no photo, own recipe on a tablet: the camera', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r4',
      title: 'Krämig svamppasta',
      createdBy: _me,
      imageUrls: [],
    );
    await pump(tester, recipe, size: const Size(1100, 900));

    expect(find.byKey(RecipeHeroHeader.areaKey), findsOneWidget);
    expect(heroCamera, findsOneWidget);
  });

  testWidgets('no photo, own recipe opened read-only: no camera', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r5',
      title: 'Krämig svamppasta',
      createdBy: _me,
      imageUrls: [],
    );
    await pump(tester, recipe, readOnly: true);

    expect(find.byKey(RecipeHeroHeader.areaKey), findsOneWidget);
    expect(heroCamera, findsNothing);
  });

  testWidgets('no photo, someone else\'s recipe: no camera', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r2',
      title: 'Vännens pasta',
      createdBy: _other,
      imageUrls: [],
    );
    await pump(tester, recipe);

    expect(find.byKey(RecipeHeroHeader.areaKey), findsOneWidget);
    expect(heroCamera, findsNothing);
  });

  testWidgets('with a photo: no dark area, a camera, visible rings', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r3',
      title: 'Med bild',
      createdBy: _me,
      imageUrls: ['https://example.com/a.jpg'],
    );
    await pump(tester, recipe);

    expect(find.byKey(RecipeHeroHeader.areaKey), findsNothing);
    expect(heroCamera, findsOneWidget);
    expect(ringColor(tester), isNot(Colors.transparent));
  });

  // BUT-643: the nutrition button is on every recipe, own or not, and the
  // section is handed the scaler's portion count.
  testWidgets('the nutrition section is on the recipe and follows the scaler', (
    tester,
  ) async {
    final recipe = RecipeFactory.build(
      id: 'r6',
      title: 'Vännens soppa',
      createdBy: _other,
      portions: 4,
      imageUrls: [],
    );
    await pump(tester, recipe);

    final section = find.byType(RecipeNutritionSection);
    expect(section, findsOneWidget);
    expect(tester.widget<RecipeNutritionSection>(section).portions, 4);

    final plus = find.byWidgetPredicate(
      (w) => w is ButleryIcon && w.icon == ButleryIcons.plus,
    );
    // Mid-screen: the bottom edge sits under the bottom navigation.
    await Scrollable.ensureVisible(
      tester.element(plus.first),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(plus.first);
    await tester.pump();
    expect(tester.widget<RecipeNutritionSection>(section).portions, 5);
  });

  testWidgets('after a saved edit the ingredient list shows the new recipe', (
    tester,
  ) async {
    final original = RecipeFactory.build(
      id: 'r7',
      title: 'Gröt',
      createdBy: _me,
      portions: 4,
      ingredients: ['4 dl mjöl'],
      imageUrls: [],
    );
    final edited = RecipeFactory.build(
      id: 'r7',
      title: 'Gröt',
      createdBy: _me,
      portions: 4,
      ingredients: ['4 dl havregryn'],
      imageUrls: [],
    );
    await pump(tester, original, savedAs: edited);
    // "mjöl" and not "mjölk": the head's unchecked row names mjölk.
    final flour = RegExp('mjöl(?!k)');
    expect(find.textContaining(flour, skipOffstage: false), findsWidgets);

    await tester.tap(
      find.byTooltip(AppLocalizationsSv().a11yRecipeMoreActions),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('test-recipe-detail-edit')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('havregryn', skipOffstage: false), findsWidgets);
    expect(find.textContaining(flour, skipOffstage: false), findsNothing);
  });

  group('allergen status on a recipe that was never tagged', () {
    final untagged = RecipeFactory.build(
      id: 'r8',
      title: 'Otaggad',
      createdBy: _me,
      imageUrls: [],
    );
    final sv = AppLocalizationsSv();

    testWidgets('says it is unchecked when the user shows allergens', (
      tester,
    ) async {
      expect(untagged.tagResult, isNull);
      await pump(tester, untagged);
      // The head of the page names each tracked allergen nobody has checked
      // (Malin's standing rule, restated 2026-12-21); nothing is contained.
      final tags = tester.widgetList<TagStatusBadge>(
        find.descendant(
          of: find.byType(RecipeAllergenRow),
          matching: find.byType(TagStatusBadge),
        ),
      );
      expect(tags.map((t) => t.label), [
        for (final name in ['Gluten', 'Mjölk', 'Nötter', 'Jordnötter'])
          sv.allergenTagUnchecked(name),
      ]);
      expect(tags.map((t) => t.tone).toSet(), {TagStatusTone.neutral});
      // The sheet the Om receptet row opens says it too.
      await Scrollable.ensureVisible(
        tester.element(find.text(sv.recipeAboutTitle)),
        alignment: 0.3,
      );
      await tester.pump();
      await tester.tap(find.text(sv.recipeAboutTitle));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final mark = find.descendant(
        of: find.byType(RecipeAboutSheet),
        matching: find.byKey(StatusRows.uncheckedKey),
      );
      expect(mark, findsOneWidget);
      expect(find.text(sv.allergenUncheckedDetail), findsOneWidget);
    });

    testWidgets('says nothing when the user hides allergens on detail', (
      tester,
    ) async {
      when(() => userService.allergenPreferences).thenReturn(
        UserAllergenPreferences.defaults.copyWith(showOnDetail: false),
      );
      await pump(tester, untagged);
      // The sheet still holds the factory's description; open it so the
      // absence below is measured where the assessment would be.
      await Scrollable.ensureVisible(
        tester.element(find.text(sv.recipeAboutTitle)),
        alignment: 0.3,
      );
      await tester.pump();
      await tester.tap(find.text(sv.recipeAboutTitle));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The head's title and the collapsed bar's both carry it.
      expect(find.text('Otaggad'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(RecipeAllergenRow),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      expect(find.text(sv.allergenUncheckedLabel), findsNothing);
      expect(find.text(sv.allergenUncheckedDetail), findsNothing);
    });
  });

  testWidgets('a failed cook-snap load offers Försök igen, which reloads', (
    tester,
  ) async {
    final failing = StreamController<List<CookSnap>>();
    cookSnaps.queued.add(failing.stream);
    final recipe = RecipeFactory.build(
      id: 'r9',
      title: 'Snaps',
      isPublic: true,
      createdBy: _me,
      imageUrls: [],
    );
    await pump(tester, recipe);
    expect(cookSnaps.watchCount, 1);

    failing.addError(StateError('offline'));
    await tester.pump();
    final fold = find.text(AppLocalizationsSv().cookSnapSectionTitle);
    await tester.ensureVisible(fold);
    expect(
      find.text(AppLocalizationsSv().cookSnapEmptyTitle),
      findsNothing,
      reason: 'a failed load must not claim that nobody has cooked it',
    );
    await tester.pump();
    await tester.tap(fold);
    await tester.pump();
    final retry = find.text(AppLocalizationsSv().commonRetry);
    await tester.ensureVisible(retry);
    await tester.pump();

    await tester.tap(retry);
    await tester.pump();

    expect(cookSnaps.watchCount, 2);
    expect(retry, findsNothing);
  });

  testWidgets('without figures the nutrition link stands in the fact row '
      '(R-53)', (tester) async {
    await pump(
      tester,
      RecipeFactory.build(
        id: 'r53',
        title: 'Krämig svamppasta',
        createdBy: _me,
        imageUrls: [],
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.ancestor(
        of: find.text('Näringsvärden'),
        matching: find.byType(ButleryFactLine),
      ),
      findsOneWidget,
    );
  });
}
