// BUT-681: the page an open recipe link lands on, and the recipe page as it
// is for someone else's recipe behind a link.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/views/linked_recipe_view.dart';
import 'package:butlery/views/recipe_detail/linked_recipe_parts.dart';
import 'package:butlery/widgets/recipe/recipe_hero_header.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/linked_recipe_answer.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../views/design_states/state_harness.dart' show loadButlerySans;
import '../../views/helpers/view_test_helpers.dart';

class _LinkedService extends Mock implements LinkedRecipeService {}

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

class _Launcher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final launched = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return true;
  }
}

final _sv = AppLocalizationsSv();

const _testUserId = 'test-user-123';

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late MockSocialRecipeViewModel socialVm;
  late Recipe ownedRecipe;
  late _LinkedService linked;
  late List<RouteSettings> pushed;
  CookingModeExit? cookingExit;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    ownedRecipe = RecipeFactory.build(
      id: 'recipe-owned-1',
      title: 'Egna Pannkakor',
      createdBy: _testUserId,
    );
    pushed = [];
    cookingExit = null;
    linked = _LinkedService();
    TestServiceLocator.registerMock<LinkedRecipeService>(linked);

    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(
      recipes: [ownedRecipe],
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

  LinkedRecipe answer([Map<String, Object?> changes = const {}]) =>
      LinkedRecipe.fromAnswer(
        linkedRecipeAnswer({'photoUrl': null, ...changes}),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpLink(
    WidgetTester tester, {
    Size size = const Size(420, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (settings) {
          pushed.add(settings);
          if (settings.name == Routes.cookingMode) {
            return MaterialPageRoute<Object?>(
              settings: settings,
              builder: (context) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => Navigator.of(context).pop(cookingExit),
                );
                return const SizedBox();
              },
            );
          }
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
        theme: AppTheme.lightTheme,
        home: const LinkedRecipeView(code: linkedRecipeCode),
      ),
    );
    await settle(tester);
  }

  void opens(LinkedRecipe result) => when(
    () => linked.open(linkedRecipeCode),
  ).thenAnswer((_) async => result);

  void fails(LinkedRecipeFailure failure) => when(
    () => linked.open(linkedRecipeCode),
  ).thenAnswer((_) async => throw LinkedRecipeException(failure));

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
    await tester.pumpAndSettle();
  }

  testWidgets('shows that it is fetching until the answer is in', (
    tester,
  ) async {
    final answered = Completer<LinkedRecipe>();
    when(
      () => linked.open(linkedRecipeCode),
    ).thenAnswer((_) => answered.future);

    await pumpLink(tester);
    expect(find.text(_sv.linkedRecipeLoading), findsOneWidget);

    answered.complete(answer());
    await settle(tester);
    expect(find.text(_sv.linkedRecipeLoading), findsNothing);
  });

  testWidgets('a link with nothing behind it says so, with no retry', (
    tester,
  ) async {
    fails(LinkedRecipeFailure.gone);
    await pumpLink(tester);

    expect(find.text('Här finns inget recept'), findsOneWidget);
    expect(find.text('Länken kan ha stängts av.'), findsOneWidget);
    expect(find.text(_sv.commonRetry), findsNothing);
  });

  for (final (failure, title) in [
    (LinkedRecipeFailure.offline, _sv.linkedRecipeOfflineTitle),
    (LinkedRecipeFailure.rateLimited, _sv.linkedRecipeRateTitle),
    (LinkedRecipeFailure.other, _sv.linkedRecipeErrorTitle),
  ]) {
    testWidgets('${failure.name} says so and can be tried again', (
      tester,
    ) async {
      fails(failure);
      await pumpLink(tester);
      expect(find.text(title), findsOneWidget);

      opens(answer());
      await tester.tap(find.text(_sv.commonRetry));
      await settle(tester);
      expect(find.text('Dillkött'), findsWidgets);
      expect(find.text(title), findsNothing);
    });
  }

  testWidgets('someone else\'s recipe: Spara, cooking and the shopping list', (
    tester,
  ) async {
    opens(answer());
    await pumpLink(tester);

    expect(
      find.byKey(const ValueKey('test-recipe-detail-save-copy')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('test-recipe-detail-add-to-list')),
      findsOneWidget,
    );
    expect(find.textContaining('recept.example'), findsOneWidget);
    for (final key in [
      'test-recipe-detail-favorite',
      'test-recipe-detail-mark-cooked',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    expect(find.text(_sv.recipeImproveTitle), findsNothing);
    expect(
      tester.widget<RecipeHeroHeader>(find.byType(RecipeHeroHeader)).category,
      isEmpty,
    );
    expect(find.text(_sv.recipeRatingUnrated), findsNothing);
  });

  testWidgets('at 200 % text "Spara" shows whole, over the head and in the '
      'collapsed bar', (tester) async {
    await loadButlerySans();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    opens(answer());
    await pumpLink(tester, size: const Size(360, 800));

    final save = find.byKey(const ValueKey('test-recipe-detail-save-copy'));
    void expectWhole() {
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(of: save, matching: find.byType(RichText)),
      );
      expect(
        label.size.height,
        greaterThanOrEqualTo(label.getMaxIntrinsicHeight(label.size.width)),
      );
      final button = tester.getRect(save);
      final more = tester.getRect(
        find.byKey(const ValueKey('test-recipe-detail-more')),
      );
      expect(button.right, lessThanOrEqualTo(more.left));
      expect(more.right, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    }

    expectWhole();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    final title = tester.getRect(
      find.descendant(
        of: find.byType(RecipeCollapsedTitle),
        matching: find.text('Dillkött'),
      ),
    );
    expect(title.right, lessThanOrEqualTo(tester.getRect(save).left));
    expectWhole();
  });

  testWidgets('at 200 % text a long word in the title stays whole', (
    tester,
  ) async {
    await loadButlerySans();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    opens(answer({'title': 'Janssonsfrestelse'}));
    await pumpLink(tester, size: const Size(360, 800));

    int lines(String word) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(RecipeHeroHeader),
          matching: find.text(word),
        ),
      );
      return paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: word.length),
          )
          .map((box) => box.top)
          .toSet()
          .length;
    }

    expect(lines('Janssonsfrestelse'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 200 % text both recipe tabs show whole', (tester) async {
    await loadButlerySans();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    opens(answer());
    await pumpLink(tester, size: const Size(360, 800));

    for (final label in [_sv.recipeIngredients, _sv.recipeInstructions]) {
      final tab = tester.getRect(find.text(label));
      expect(tab.left, greaterThanOrEqualTo(16), reason: label);
      expect(tab.right, lessThanOrEqualTo(344), reason: label);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(
        paragraph.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(paragraph.size.width + 0.5),
        reason: label,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a missing part is named, with nothing to do about it', (
    tester,
  ) async {
    opens(
      answer({
        'missingParts': ['Pizzadeg', 'Tomatsås'],
      }),
    );
    await pumpLink(tester);

    expect(find.text('Receptet på ”Pizzadeg” saknas här.'), findsOneWidget);
    expect(find.text('Receptet på ”Tomatsås” saknas här.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('missing_part_view_action')),
      findsNothing,
    );
  });

  testWidgets('a whole recipe names no missing part', (tester) async {
    opens(answer());
    await pumpLink(tester);

    expect(find.textContaining('saknas här'), findsNothing);
  });

  testWidgets('the menu offers the shopping list and Anmäl, no more', (
    tester,
  ) async {
    opens(answer());
    await pumpLink(tester);
    await openMenu(tester);

    expect(find.text(_sv.linkedRecipeReport), findsOneWidget);
    for (final key in [
      'test-recipe-detail-edit',
      'test-recipe-detail-adapt',
      'test-recipe-detail-add-to-menu',
      'test-recipe-detail-share-recipe',
      'test-recipe-detail-delete',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    for (final label in [
      _sv.commonShare,
      _sv.reportContent,
      _sv.bulkAddToMenu,
      _sv.recipeMenuWeekMenu,
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });

  testWidgets('Anmäl writes a mail to support naming the address', (
    tester,
  ) async {
    final launcher = _Launcher();
    final before = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = before);
    opens(answer());
    await pumpLink(tester);
    await openMenu(tester);

    await tester.tap(find.text(_sv.linkedRecipeReport));
    await tester.pumpAndSettle();

    final mail = Uri.parse(launcher.launched.single);
    expect(mail.scheme, 'mailto');
    expect(mail.path, 'support@butlery.se');
    expect(
      Uri.decodeComponent(mail.query),
      contains('https://butlery.se/r/$linkedRecipeCode'),
    );
  });

  testWidgets('a site named without an address reads "Från {site}"', (
    tester,
  ) async {
    opens(
      answer({
        'source': <Object?, Object?>{'site': 'Mormors bok', 'url': null},
      }),
    );
    await pumpLink(tester);

    expect(find.text(_sv.recipeSourceFrom('Mormors bok')), findsOneWidget);
  });

  testWidgets('the photo stays off the recipe, and a 404 looks like none', (
    tester,
  ) async {
    const photo = 'https://butlery.se/r/$linkedRecipeCode/bild';
    final result = answer({'photoUrl': photo});
    final answered = Completer<LinkedRecipe>();
    when(
      () => linked.open(linkedRecipeCode),
    ).thenAnswer((_) => answered.future);
    await pumpLink(tester);
    answered.complete(result);
    await tester.pump();
    expect(find.byType(LinkedRecipePhoto), findsOneWidget);

    expect(result.recipe.imageUrls, isEmpty);
    expect(result.recipe.core.thumbnailUrl, isNull);
    // Flutter's test HTTP client answers 400, so the load has failed.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await settle(tester);
    expect(find.byType(LinkedRecipePhoto), findsNothing);
    expect(find.byKey(RecipeHeroHeader.areaKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving cooking mode to write steps saves, opens no editor', (
    tester,
  ) async {
    final personal = MockPersonalRecipeOperations();
    when(
      () => personal.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.failure('nej'));
    recipeService.setRecipeState(
      recipes: [ownedRecipe],
      isInitialized: true,
      personalOperations: personal,
    );
    cookingExit = CookingModeExit.editRecipe;
    opens(answer());
    await pumpLink(tester);

    await tester.tap(
      find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
    );
    await tester.pumpAndSettle();

    expect(pushed.map((r) => r.name), [Routes.cookingMode]);
    expect(
      (pushed.single.arguments! as Map)['copyInsteadOfEdit'],
      isTrue,
    );
    final saved =
        verify(() => personal.addUnifiedRecipe(captureAny())).captured.single
            as Recipe;
    expect(saved.imageUrls, isEmpty);
    expect(saved.core.origin, isNull);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('one\'s own recipe opens as one\'s own', (tester) async {
    opens(LinkedRecipe.own(ownedRecipe));
    await pumpLink(tester);

    expect(
      find.byKey(const ValueKey('test-recipe-detail-favorite')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('test-recipe-detail-save-copy')),
      findsNothing,
    );
    await openMenu(tester);
    expect(
      find.byKey(const ValueKey('test-recipe-detail-share-recipe')),
      findsOneWidget,
    );
  });
}
