/// Den smarta rutan: what the real parser reads from the wish reaches the
/// MenuViewModel. Words it left unread are the `missed` of an "Inga recept
/// matchar" result, and an unread allergy word stops the wish until it is
/// answered (Malin 2026-12-04: stanna och fråga).
///
/// MenuService is the real one over the code lexicon; the fakes sit at the
/// recipe library, the user's settings and analytics.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics/trackers/menu_events_tracker.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _Analytics extends Fake implements AnalyticsService {
  final MockMenuEventsTracker _menu = MockMenuEventsTracker();

  /// Holds a run open so it can be cancelled.
  Completer<void>? hold;

  @override
  Future<void> logMenuGenerationStarted({int? promptLength}) =>
      hold?.future ?? Future<void>.value();

  @override
  MenuEventsTracker get menu => _menu;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

Recipe _dinner(
  String id, {
  required TriState nuts,
  required TriState meat,
  Set<String> tags = const {},
  String mealType = 'Middag',
}) => RecipeBuilder()
    .withId(id)
    .withTitle(id)
    .withMealType(mealType)
    .withTagResult(
      TagResult(
        tags: tags,
        allergenStatus: {'nötter': nuts},
        dietaryStatus: {'vegetarisk': meat},
        coverage: 1.0,
        generatedAt: DateTime(2026, 10, 1),
        generatorVersion: kTagGeneratorVersion,
      ),
    )
    .build();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MenuService menuService;
  late MenuViewModel vm;
  late List<RecurringDayRule> rules;
  late MockUserService users;
  late _Analytics analytics;
  late void Function(List<Recipe> all) stock;

  // Nothing here is vegetarian, so a vegetarian wish matches nothing.
  final safe = [
    for (var i = 0; i < 6; i++)
      _dinner('safe$i', nuts: TriState.free, meat: TriState.contains),
  ];
  final nutty = [
    for (var i = 0; i < 6; i++)
      _dinner('nut$i', nuts: TriState.contains, meat: TriState.contains),
  ];

  final pasta = _dinner(
    'pasta',
    nuts: TriState.contains,
    meat: TriState.contains,
    tags: const {'pasta-dish'},
  );

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    rules = const [];
    final recipes = MockFactory.createUnifiedRecipeService();
    stock = (all) => recipes.setRecipeState(
      recipes: all,
      currentUserId: 'u1',
      currentUserDisplayName: 'T',
      isInitialized: true,
      isLoading: false,
      error: null,
    );
    stock([...safe, ...nutty, pasta]);
    users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(trackedAllergens: {}, trackedDietary: {}),
    );
    when(() => users.attributionDisplayName).thenReturn('T');
    analytics = _Analytics();
    menuService = MenuService(
      lexiconProvider: const CodeLexiconProvider(),
      random: Random(7),
      recurringRules: () => rules,
    );
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<MenuService>(menuService);
    TestServiceLocator.registerMock<AnalyticsService>(analytics);
    vm = MenuViewModel(
      recipeService: recipes,
      menuService: menuService,
      analyticsService: analytics,
    );
  });

  tearDown(() => vm.dispose());

  group('"Inga recept matchar" shows what the wish left unread', () {
    test('the unread words of the wish are in missed', () async {
      final end = await vm.generateMenu('mormorsstil, mormor kommer');
      expect(end, MenuGenerationEnd.completed);
      final outcome = vm.noMatchOutcome;
      expect(outcome, isNotNull, reason: 'premise: nothing was read');
      expect(outcome!.missed, ['mormorsstil', 'mormor kommer']);
      expect(outcome.constraints, isEmpty);
    });
  });

  group('an unread allergy word stops the wish', () {
    test('"räkfrit" is asked about and makes no menu', () async {
      final doubts = await vm.allergyDoubtsFor('5 middagar, räkfrit');
      expect(doubts.map((d) => d.phrase), ['räkfrit']);
      expect(
        await vm.generateMenu('5 middagar, räkfrit'),
        MenuGenerationEnd.needsAllergyAnswer,
      );
      expect(vm.hasMenu, isFalse);
    });

    test('once answered, the menu is made', () async {
      final end = await vm.generateMenu(
        '5 middagar, räkfrit',
        answeredDoubts: const {'räkfrit'},
      );
      expect(end, MenuGenerationEnd.completed);
      expect(vm.hasMenu, isTrue);
    });

    test('"nötfrit" is read, not asked, and keeps nuts out', () async {
      expect(await vm.allergyDoubtsFor('5 middagar, nötfrit'), isEmpty);
      final end = await vm.generateMenu('5 middagar, nötfrit');
      expect(end, MenuGenerationEnd.completed);
      final ids = [for (final l in vm.menu.values) ...l.map((r) => r.id)];
      expect(ids, hasLength(5));
      expect(ids, everyElement(startsWith('safe')));
    });
  });

  group('a wish nothing matches is explained (BUT-2553)', () {
    test('"3 vegetariska middagar" says that no recipe matches', () async {
      final end = await vm.generateMenu('3 vegetariska middagar');
      expect(end, MenuGenerationEnd.completed);
      expect(vm.hasMenu, isFalse);
      expect(vm.noMatchOutcome, isNotNull);
      expect(vm.partialOutcome, isNull);
    });

    test('a meal with no dishes is named beside the one that got '
        'some', () async {
      await vm.generateMenu('3 middagar, 2 vegetariska luncher');
      expect(vm.hasMenu, isTrue);
      expect(vm.noMatchOutcome, isNull);
      final partial = vm.partialOutcome!;
      expect((partial.found, partial.requested), (3, 5));
      final lunch = partial.missing.single;
      expect(lunch.mealType, 'lunch');
      expect((lunch.found, lunch.requested), (0, 2));
    });

    test('a fixed day does not count as what was wished for', () async {
      rules = const [
        RecurringDayRule(
          day: DayOfWeek.mon,
          meal: MealSlot.middag,
          text: 'Pasta',
        ),
      ];
      await vm.generateMenu('3 vegetariska middagar');
      expect(
        vm.menu.values.expand((d) => d).map((r) => r.id),
        ['pasta'],
        reason: 'premise: only the fixed day got a dish',
      );
      final partial = vm.partialOutcome!;
      expect((partial.found, partial.requested), (0, 3));
    });

    test('a cancelled run gives the fixed day back its place outside the '
        'count', () async {
      rules = const [
        RecurringDayRule(
          day: DayOfWeek.mon,
          meal: MealSlot.middag,
          text: 'Pasta',
        ),
      ];
      await vm.generateMenu('3 vegetariska middagar');

      analytics.hold = Completer<void>();
      final run = vm.generateMenu('2 middagar');
      await pumpEventQueue();
      vm.cancelGeneration();
      analytics.hold!.complete();
      expect(await run, MenuGenerationEnd.cancelled);

      final partial = vm.partialOutcome!;
      expect((partial.found, partial.requested), (0, 3));
    });

    test('"3 middagar, gärna vegetariskt" gives three dishes', () async {
      await vm.generateMenu('3 middagar, gärna vegetariskt');
      expect(vm.menu.values.expand((d) => d), hasLength(3));
      expect(vm.partialOutcome, isNull);
      expect(vm.unmetSoftWishCount, 1);
    });
  });

  test('a fixed day that a re-roll brings in is not counted as wished for '
      '(BUT-2553)', () async {
    stock([
      _dinner('veg', nuts: TriState.free, meat: TriState.free),
      pasta,
    ]);
    await vm.generateMenu('3 vegetariska middagar');
    rules = const [
      RecurringDayRule(
        day: DayOfWeek.mon,
        meal: MealSlot.middag,
        text: 'Pasta',
      ),
    ];

    await vm.regenerateSection('middag');

    expect(
      vm.menu['middag']!.map((r) => r.id),
      unorderedEquals(['pasta', 'veg']),
      reason: 'premise',
    );
    final partial = vm.partialOutcome!;
    expect((partial.found, partial.requested), (1, 3));
  });

  group('a re-roll that finds nothing (BUT-2553)', () {
    void avoidNuts() => stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
      ),
    );
    Iterable<String> shown() =>
        vm.menu.values.expand((d) => d).map((r) => r.id);
    final vegNut = _dinner(
      'veg-nut',
      nuts: TriState.contains,
      meat: TriState.free,
    );
    Recipe turned(TriState meat) =>
        _dinner('turned', nuts: TriState.free, meat: meat);

    test('leaves no dish an allergy added since keeps out, and says that no '
        'recipe matches', () async {
      stock(nutty);
      await vm.generateMenu('3 middagar');
      expect(shown(), hasLength(3), reason: 'premise');

      avoidNuts();
      expect(await vm.regenerateSection('middag'), 3);

      expect(vm.hasMenu, isFalse);
      expect(vm.noMatchOutcome, isNotNull);
      expect(vm.hasError, isFalse, reason: 'nothing matched is no failure');
    });

    test('keeps the dishes that still pass and names what is '
        'missing', () async {
      stock([vegNut, turned(TriState.free)]);
      await vm.generateMenu('2 vegetariska middagar');
      expect(shown().toSet(), {'veg-nut', 'turned'}, reason: 'premise');

      // Neither can be drawn again: one has nuts, the other is no longer
      // vegetarian.
      stock([vegNut, turned(TriState.contains)]);
      avoidNuts();
      expect(await vm.regenerateSection('middag'), 1);

      expect(shown(), ['turned']);
      expect(vm.noMatchOutcome, isNull);
      final partial = vm.partialOutcome!;
      expect((partial.found, partial.requested), (1, 2));
    });

    test('changes nothing when every dish still passes', () async {
      stock([turned(TriState.free)]);
      await vm.generateMenu('1 vegetarisk middag');
      stock([turned(TriState.contains)]);
      expect(await vm.regenerateSection('middag'), 0);
      expect(shown(), ['turned']);
      expect(vm.hasError, isFalse);
    });

    test('takes off a dish the wish itself was to keep out', () async {
      Recipe dish(TriState nuts) =>
          _dinner('changed', nuts: nuts, meat: TriState.free);
      stock([dish(TriState.free)]);
      await vm.generateMenu('1 middag, nötfritt');
      expect(shown(), ['changed'], reason: 'premise');
      stock([dish(TriState.contains)]);
      expect(await vm.regenerateSection('middag'), 1);
      expect(vm.hasMenu, isFalse);
    });

    test('takes away only the meal it emptied', () async {
      stock([
        _dinner('dinner', nuts: TriState.free, meat: TriState.contains),
        _dinner(
          'lunch',
          nuts: TriState.contains,
          meat: TriState.contains,
          mealType: 'Lunch',
        ),
      ]);
      await vm.generateMenu('1 middag, 1 lunch');
      expect(shown().toSet(), {'dinner', 'lunch'}, reason: 'premise');

      avoidNuts();
      expect(await vm.regenerateSection('lunch'), 1);

      expect(vm.menu.keys, ['middag']);
      expect(shown(), ['dinner']);
      expect(vm.noMatchOutcome, isNull);
    });

    test('a failure is an error and leaves the section', () async {
      stock(nutty);
      await vm.generateMenu('3 middagar');
      final before = shown().toList();
      when(() => users.currentUserProfile).thenThrow(StateError('offline'));
      expect(await vm.regenerateSection('middag'), isNull);
      expect(vm.hasError, isTrue);
      expect(shown(), before);
    });
  });
}
