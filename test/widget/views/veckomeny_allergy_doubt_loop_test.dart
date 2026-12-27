// Den smarta rutan (Malin 2026-12-04, stanna och fråga), end to end: a wish
// with an allergy word the app cannot read asks first, the answer goes back
// into the wish, and only then is a menu made, and made without the allergen.
// The week screen's own loop (`VeckomenyPlacementFlow.answerAllergyDoubts`)
// runs over the real MenuViewModel, MenuService and code lexicon.
import 'dart:math';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/parsed_menu_request.dart';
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
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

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

Recipe _dinner(String id, TriState nuts) => RecipeBuilder()
    .withId(id)
    .withTitle(id)
    .withMealType('Middag')
    .withTagResult(
      TagResult(
        tags: const {},
        allergenStatus: {'nötter': nuts},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 10, 1),
        generatorVersion: kTagGeneratorVersion,
      ),
    )
    .build();

/// The week screen's part that asks; everything else of the screen is idle.
class _Host extends StatefulWidget {
  const _Host({required this.vm, required this.wish});
  final MenuViewModel vm;
  final String wish;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host>
    with VeckomenyRewindFlow<_Host>, VeckomenyPlacementFlow<_Host> {
  @override
  late final TextEditingController promptController = TextEditingController(
    text: widget.wish,
  );
  @override
  final FocusNode promptFocusNode = FocusNode();

  Set<String>? answered;
  bool asked = false;

  @override
  Future<void> setViewMode(VeckomenyViewMode mode) async {}
  @override
  void markRevealing() {}
  @override
  void markSuggestionPlaced(bool placed) {}
  @override
  Future<void> rememberReading(String text, {required bool isWish}) async {}
  @override
  bool get fillPantryFocus => false;
  @override
  Set<DayOfWeek> get usualDinnerDays => const {};
  @override
  Set<DayOfWeek> lunchboxDaysFor(ParsedMenuRequest? parsed) => const {};
  @override
  Future<void> afterMenuGenerated({
    required String text,
    required bool pantryFocus,
  }) async {}

  @override
  void dispose() {
    promptController.dispose();
    promptFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () async {
      answered = await answerAllergyDoubts(widget.vm);
      asked = true;
    },
    child: const Text('Generera'),
  );
}

void main() {
  late MenuViewModel vm;

  final safe = [for (var i = 0; i < 6; i++) _dinner('safe$i', TriState.free)];
  final nutty = [
    for (var i = 0; i < 6; i++) _dinner('nut$i', TriState.contains),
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
    final menuService = MenuService(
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

  Future<_HostState> open(WidgetTester tester, String wish) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: _Host(vm: vm, wish: wish),
      ),
    );
    await tester.tap(find.text('Generera'));
    await tester.pumpAndSettle();
    return tester.state<_HostState>(find.byType(_Host));
  }

  Future<void> onlyThisWeek(WidgetTester tester) async {
    await tester.tap(find.text('Nej, bara den här veckan'));
    await tester.pumpAndSettle();
  }

  Future<List<String>> menuIds(
    WidgetTester tester,
    _HostState host,
    MenuGenerationEnd expected,
  ) async {
    final end = await tester.runAsync(
      () => vm.generateMenu(
        host.promptController.text,
        answeredDoubts: host.answered ?? const {},
      ),
    );
    expect(end, expected);
    return [for (final l in vm.menu.values) ...l.map((r) => r.id)];
  }

  testWidgets('"Ja, utan nötter" puts the allergen in the wish and the menu '
      'leaves nuts out', (tester) async {
    final host = await open(tester, '5 middagar, nöttfri');
    expect(find.text('Menade du utan nötter?'), findsOneWidget);
    await tester.tap(find.text('Ja, utan nötter'));
    await tester.pumpAndSettle();
    await onlyThisWeek(tester);

    expect(host.asked, isTrue);
    expect(host.answered, {'nöttfri'});
    expect(
      host.promptController.text,
      '5 middagar, nöttfri\nTillägg: utan nötter',
    );
    final ids = await menuIds(tester, host, MenuGenerationEnd.completed);
    expect(ids, hasLength(5));
    expect(ids, everyElement(startsWith('safe')));
  });

  testWidgets('"Det är ingen allergi" makes the menu without the word', (
    tester,
  ) async {
    final host = await open(tester, '5 middagar, räkfrit');
    await tester.tap(find.text('Det är ingen allergi'));
    await tester.pumpAndSettle();

    expect(host.answered, {'räkfrit'});
    expect(host.promptController.text, '5 middagar, räkfrit');
    expect(
      await menuIds(tester, host, MenuGenerationEnd.completed),
      hasLength(5),
    );
  });

  testWidgets('"Ändra önskemålet" makes no menu', (tester) async {
    final host = await open(tester, '5 middagar, räkfrit');
    await tester.tap(find.text('Ändra önskemålet'));
    await tester.pumpAndSettle();

    expect(host.asked, isTrue);
    expect(host.answered, isNull);
    expect(
      await menuIds(tester, host, MenuGenerationEnd.needsAllergyAnswer),
      isEmpty,
    );
  });

  testWidgets('two unread words are asked one after the other', (
    tester,
  ) async {
    final host = await open(tester, '5 middagar, räkfrit, nöttfri');
    await tester.tap(find.text('Det är ingen allergi'));
    await tester.pumpAndSettle();
    expect(host.asked, isFalse, reason: 'the second word is still open');
    await tester.tap(find.text('Ja, utan nötter'));
    await tester.pumpAndSettle();
    await onlyThisWeek(tester);

    expect(host.answered, {'räkfrit', 'nöttfri'});
    final ids = await menuIds(tester, host, MenuGenerationEnd.completed);
    expect(ids, hasLength(5));
    expect(ids, everyElement(startsWith('safe')));
  });

  testWidgets('a yes to the eggs of "ägg och nötfritt" keeps the nuts out '
      'too', (tester) async {
    final host = await open(tester, '5 middagar, ägg och nötfritt');
    await tester.tap(find.text('Ja, utan ägg'));
    await tester.pumpAndSettle();
    await onlyThisWeek(tester);

    expect(host.asked, isTrue, reason: 'the nuts are no question');
    final parsed = await tester.runAsync(
      () => MenuService(
        lexiconProvider: const CodeLexiconProvider(),
      ).parsePrompt(host.promptController.text),
    );
    expect(parsed!.globalAllergenAvoid, {'ägg', 'nötter'});
  });

  testWidgets('every unread word is asked about, however many', (tester) async {
    final words = [for (final c in 'abcdefghijkl'.split('')) 'or${c}ofritt'];
    final host = await open(tester, '5 middagar, ${words.join(', ')}');
    for (final word in words) {
      expect(host.asked, isFalse, reason: word);
      await tester.tap(find.text('Det är ingen allergi'));
      await tester.pumpAndSettle();
    }
    expect(host.asked, isTrue);
    expect(host.answered, words.toSet());
  });

  testWidgets('an allergen no negation reached is asked about, and the '
      'answer keeps it out', (tester) async {
    final host = await open(tester, '5 middagar, utan lök, en massa nötter');
    expect(find.text('Menade du utan nötter?'), findsOneWidget);
    await tester.tap(find.text('Ja, utan nötter'));
    await tester.pumpAndSettle();
    await onlyThisWeek(tester);

    expect(host.answered, {'nötter'});
    final ids = await menuIds(tester, host, MenuGenerationEnd.completed);
    expect(ids, hasLength(5));
    expect(ids, everyElement(startsWith('safe')));
  });

  testWidgets('a wish read in full asks nothing', (tester) async {
    final host = await open(tester, '5 middagar, glutenfrit');
    expect(find.text('Det är ingen allergi'), findsNothing);
    expect(host.asked, isTrue);
    expect(host.answered, isEmpty);
  });

  testWidgets('a misspelled diet is asked about, and a yes puts it in the '
      'wish', (tester) async {
    final host = await open(tester, '5 middagar, nöttfri, vegna');
    // The allergy first.
    await tester.tap(find.text('Ja, utan nötter'));
    await tester.pumpAndSettle();
    await onlyThisWeek(tester);
    expect(find.text('Menade du veganskt?'), findsOneWidget);
    await tester.tap(find.text('Ja, veganskt'));
    await tester.pumpAndSettle();

    expect(
      host.promptController.text,
      '5 middagar, nöttfri, veganskt\nTillägg: utan nötter',
    );
  });

  testWidgets('a misspelled diet makes no menu until it is answered', (
    tester,
  ) async {
    final host = await open(tester, '5 middagar, vegna');
    await tester.tap(find.text('Ändra önskemålet'));
    await tester.pumpAndSettle();
    expect(
      await menuIds(tester, host, MenuGenerationEnd.needsAllergyAnswer),
      isEmpty,
    );
  });

  testWidgets('"Nej, hoppa över ordet" makes the menu without the diet', (
    tester,
  ) async {
    final host = await open(tester, '5 middagar, vegna');
    await tester.tap(find.text('Nej, hoppa över ordet'));
    await tester.pumpAndSettle();
    expect(host.promptController.text, '5 middagar, vegna');
    expect(
      await menuIds(tester, host, MenuGenerationEnd.completed),
      hasLength(5),
    );
  });
}
