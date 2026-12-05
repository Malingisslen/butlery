/// Den smarta rutan: what the real parser reads from the wish reaches the
/// MenuViewModel. Words it left unread are the `missed` of an "Inga recept
/// matchar" result, and an unread allergy word stops the wish until it is
/// answered (Malin 2026-12-04: stanna och fråga).
///
/// MenuService is the real one over the code lexicon; the fakes sit at the
/// recipe library, the user's settings and analytics.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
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

  @override
  MenuEventsTracker get menu => _menu;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

Recipe _dinner(String id, {required TriState nuts, required TriState meat}) =>
    RecipeBuilder()
        .withId(id)
        .withTitle(id)
        .withMealType('Middag')
        .withTagResult(
          TagResult(
            tags: const {},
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

  // Nothing here is vegetarian, so a vegetarian wish matches nothing.
  final safe = [
    for (var i = 0; i < 6; i++)
      _dinner('safe$i', nuts: TriState.free, meat: TriState.contains),
  ];
  final nutty = [
    for (var i = 0; i < 6; i++)
      _dinner('nut$i', nuts: TriState.contains, meat: TriState.contains),
  ];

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
    final recipes = MockFactory.createUnifiedRecipeService()
      ..setRecipeState(
        recipes: [...safe, ...nutty],
        currentUserId: 'u1',
        currentUserDisplayName: 'T',
        isInitialized: true,
        isLoading: false,
        error: null,
      );
    final users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(trackedAllergens: {}, trackedDietary: {}),
    );
    when(() => users.attributionDisplayName).thenReturn('T');
    final analytics = _Analytics();
    menuService = MenuService(
      lexiconProvider: const CodeLexiconProvider(),
      random: Random(7),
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
}
