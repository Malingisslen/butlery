/// Measures what the week menu costs a user today, from an empty week to the
/// shopping list route, by tapping the real controls. Numbers are printed as
/// BASELINE lines and pinned so a change in the flow shows up as a diff.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/week_plan_router.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/menu/shopping_merge_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../unit/services/shopping/personal_merge_stub.dart';
import 'household_week_live_store.dart';
import 'veckomeny_flow_harness.dart';

class _Pantry extends Mock implements PantryService {
  /// Pantry reads: one per [watchAll] call, each a Firestore listener in the app.
  int watches = 0;

  @override
  Stream<List<PantryItem>> watchAll(String userId) {
    watches++;
    return Stream.value(const <PantryItem>[]);
  }
}

class _Surfaces extends NavigatorObserver {
  _Surfaces(this.log);
  final List<String> log;
  final List<String> pushedNames = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final name = route.settings.name;
    if (name != null) pushedNames.add(name);
    if (previousRoute == null) return;
    log.add(name ?? route.runtimeType.toString());
  }
}

final _sv = AppLocalizationsSv();
const _householdId = 'hh-flow';
const _generateKey = ValueKey('test-veckomeny-generate');
const _wishGenerateKey = ValueKey('test-veckomeny-wish-generate');
final _wishPrompt = _sv.menuWishSavePrompt;
final _quickWeek = _sv.menuQuickFastTitle;
const _surfacesOnPath = [
  'ModalBottomSheetRoute<ShoppingMergeChoice>',
  Routes.shoppingList,
];

class _RecordingMenu extends HeldMenuService {
  final List<String> prompts = [];

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) {
    prompts.add(input);
    return super.generateMenuFromPrompt(
      input,
      allRecipes,
      recentlyUsedRecipeIds: recentlyUsedRecipeIds,
      scoringContext: scoringContext,
      scope: scope,
    );
  }
}

class _Counted {
  _Counted(this.tester, this.surfaces);
  final WidgetTester tester;
  final List<String> surfaces;
  int taps = 0;
  int typed = 0;
  final List<String> steps = [];
  final List<String> seenTexts = [];

  Future<void> _settle() async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(String label, Finder finder) async {
    expect(finder, findsOneWidget, reason: 'control "$label" not found');
    taps++;
    steps.add('tap:$label');
    await tester.tap(finder);
    await _settle();
    if (find.text(_wishPrompt).evaluate().isNotEmpty &&
        !seenTexts.contains(_wishPrompt)) {
      seenTexts.add(_wishPrompt);
    }
    for (final w in tester.widgetList<SnackBar>(find.byType(SnackBar))) {
      final c = w.content;
      final t = c is Text ? c.data : c.runtimeType.toString();
      if (!seenTexts.contains('snackbar:$t')) seenTexts.add('snackbar:$t');
    }
  }

  Future<void> type(String label, Finder finder, String text) async {
    typed++;
    steps.add('type:$label');
    await tester.enterText(finder, text);
    await tester.pumpAndSettle();
  }

  void report(String path, {required int weekReads, required int pantryReads}) {
    // ignore: avoid_print
    print(
      'BASELINE $path: taps=$taps typed=$typed surfaces=$surfaces '
      'weekReads=$weekReads pantryReads=$pantryReads',
    );
  }
}

void main() {
  late VeckomenyFlowHarness h;
  late MockUnifiedShoppingService shopping;
  late List<UnifiedShoppingList> writes;
  late _Surfaces observer;
  late _RecordingMenu menu;
  late _Pantry pantry;
  late List<String> surfaces;

  setUpAll(registerPersonalMergeFallbacks);

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    menu = _RecordingMenu()
      ..next = {
        'Middag': [flowDinner(1), flowDinner(2), flowDinner(3)],
      };
    TestServiceLocator.registerMock<MenuService>(menu);
    TestServiceLocator.registerMock<PantryService>(pantry = _Pantry());
    shopping = MockUnifiedShoppingService();
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    writes = [];
    stubPersonalMerge(shopping, writes);
    when(() => shopping.createPersonalList(any())).thenAnswer((inv) async {
      final list = UnifiedShoppingList(
        name: inv.positionalArguments[0] as String,
        ownerId: flowUserId,
        ownerDisplayName: 'Test',
      );
      shopping.setShoppingState(lists: [list], personalLists: [list]);
      return list.id;
    });
    when(() => shopping.setActiveList(any())).thenAnswer((_) async => true);
    surfaces = [];
    observer = _Surfaces(surfaces);
  });

  tearDown(() => h.tearDown());

  Future<_Counted> open(WidgetTester tester, {String? mode}) async {
    if (mode != null) await PersistenceService().setVeckomenyViewMode(mode);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        navigatorObservers: [observer],
        onGenerateRoute: (s) => s.name == Routes.shoppingList
            ? MaterialPageRoute<void>(
                settings: s,
                builder: (_) => const Scaffold(body: Text('shopping-list')),
              )
            : null,
        home: const VeckomenyView(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    return _Counted(tester, surfaces);
  }

  // The wish box has to be open to reach a chip, so the field's tap is one
  // of the counted ones.
  Future<void> openBox(_Counted c) =>
      c.tap('Vad vill du ha för meny?', find.byType(TextField).first);

  Finder generateButton() => find.descendant(
    of: find.byKey(_wishGenerateKey),
    matching: find.text(_sv.menuGenerate),
  );

  void reportWith(_Counted c, String path) => c.report(
    path,
    weekReads: h.repository.fetches,
    pantryReads: pantry.watches,
  );

  Future<void> confirmMerge(_Counted c) =>
      c.tap('sheet confirm', find.byKey(ShoppingMergeSheet.confirmKey));

  void verifyEnd(_Counted c) {
    expect(observer.pushedNames, contains(Routes.shoppingList));
    expect(writes, isNotEmpty, reason: 'merge was applied to a list');
    expect(surfaces, _surfacesOnPath);
  }

  // The gate: the week saved once, and no more reads than the saving paths
  // took before (4 week, 1 pantry).
  Future<void> shopFromSavedWeek(_Counted c) async {
    expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
    expect(find.text(_sv.weeklyMenuToggleCalendar), findsOneWidget);
    await c.tap(
      'Till inköpslista',
      find.byKey(const ValueKey('veckomeny-cart')),
    );
    await confirmMerge(c);
    await c.tester.pumpAndSettle();
    expect(
      c.tester
          .widget<ButleryCartFab>(
            find.byKey(const ValueKey('veckomeny-cart'), skipOffstage: false),
          )
          .mark,
      CartMark.check,
      reason: 'the week is on a list after the merge',
    );
  }

  void expectSavedOnce() {
    expect(h.repository.saves, hasLength(1), reason: 'the week is saved');
    expect(h.repository.plans, hasLength(1));
    expect(h.repository.fetches, 4, reason: 'week reads');
    expect(pantry.watches, 1, reason: 'pantry reads');
  }

  testWidgets('A ready-made wish from Lista: 5 taps, week saved', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      final c = await open(tester, mode: 'lista');
      await openBox(c);
      await c.tap('Snabb vecka', find.text(_quickWeek));
      await c.tap('Föreslå veckomeny', generateButton());
      await shopFromSavedWeek(c);
      verifyEnd(c);
      reportWith(c, 'A-lista-quick-wish');
      expectSavedOnce();
      expect(c.taps, 5);
      expect(c.typed, 0);
    });
  });

  testWidgets('C own wish typed from Lista: 3 taps and the text', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      final c = await open(tester, mode: 'lista');
      await c.type('prompt', find.byType(TextField).first, '3 middagar');
      await c.tap('Föreslå veckomeny', generateButton());
      expect(menu.prompts, ['3 middagar']);
      // The offer to keep the wish waits behind the placement receipt.
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(_wishPrompt), findsOneWidget);
      await shopFromSavedWeek(c);
      verifyEnd(c);
      reportWith(c, 'C-own-wish');
      expectSavedOnce();
      expect(c.taps, 3);
      expect(c.typed, 1);
    });
  });

  testWidgets('D the default tab is Kalender: 5 taps, week saved', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      final c = await open(tester);
      expect(find.text(_quickWeek), findsNothing, reason: 'in the opened box');
      expect(find.text(_sv.weeklyMenuEmptyTitle), findsNothing);
      await openBox(c);
      await c.tap('Snabb vecka', find.text(_quickWeek));
      await c.tap('Föreslå veckomeny', generateButton());
      await shopFromSavedWeek(c);
      verifyEnd(c);
      reportWith(c, 'D-default-kalender');
      expectSavedOnce();
      expect(c.taps, 5);
      expect(c.typed, 0);
    });
  });

  testWidgets('D2 starting in Kalender mode', (tester) async {
    await withClock(Clock.fixed(flowMonday), () async {
      final c = await open(tester, mode: 'kalender');
      expect(find.text(_quickWeek), findsNothing, reason: 'in the opened box');
      expect(find.text(_sv.weeklyMenuEmptyTitle), findsNothing);
      expect(find.byKey(_generateKey), findsOneWidget);
      await openBox(c);
      await c.tap('Snabb vecka', find.text(_quickWeek));
      await c.tap('Föreslå veckomeny', generateButton());
      expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
      expect(find.byKey(const ValueKey('veckomeny-cart')), findsOneWidget);
      await c.tap(
        'Till inköpslista',
        find.byKey(const ValueKey('veckomeny-cart')),
      );
      await confirmMerge(c);
      await tester.pumpAndSettle();
      verifyEnd(c);
      expect(h.repository.saves, hasLength(1));
      reportWith(c, 'D2-kalender-mode');
      expect(h.repository.fetches, 4, reason: 'week reads');
      expect(pantry.watches, 1, reason: 'pantry reads');
      expect(c.taps, 5);
      expect(c.typed, 0);
    });
  });

  // Meny till lista B (Malin 2026-12-07): with another list, "Lägg till i"
  // picks where the rows go, and the merge writes only there.
  testWidgets('E picking another list in the sheet sends the week there', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      final coop = UnifiedShoppingList(
        id: 'coop',
        name: 'Coop',
        ownerId: flowUserId,
        ownerDisplayName: 'Test',
      );
      shopping.setShoppingState(lists: [coop], personalLists: [coop]);
      final c = await open(tester, mode: 'kalender');
      await openBox(c);
      await c.tap('Snabb vecka', find.text(_quickWeek));
      await c.tap('Föreslå veckomeny', generateButton());
      await c.tap(
        'Till inköpslista',
        find.byKey(const ValueKey('veckomeny-cart')),
      );
      final row = find.byKey(ShoppingMergeSheet.targetKey);
      expect(
        find.descendant(
          of: row,
          matching: find.text(
            _sv.shoppingMergeTargetNewList(
              _sv.menuGeneratedShoppingListName(
                IsoWeekUtils.isoWeekNumber(flowMonday),
              ),
            ),
          ),
        ),
        findsOneWidget,
        reason: 'the default is the week list the merge would create',
      );
      await c.tap('Lägg till i', row);
      await c.tap(
        'Coop',
        find.byKey(ShoppingMergeSheet.targetOptionKey('coop')),
      );
      await confirmMerge(c);
      await tester.pumpAndSettle();

      expect(observer.pushedNames, contains(Routes.shoppingList));
      expect(writes.map((l) => l.id), ['coop']);
      expect(writes.single.generatedForWeek, isNull);
      verifyNever(
        () => shopping.createPersonalList(any(), items: any(named: 'items')),
      );
      verify(() => shopping.setActiveList('coop')).called(1);
    });
  });

  group('household week (BUT-2561 read baseline)', () {
    late MemoryPlanRepository household;
    late int scopeQueries;

    setUp(() async {
      await h.tearDown();
      h = VeckomenyFlowHarness();
      household = MemoryPlanRepository();
      scopeQueries = 0;
      await h.setUp(
        weekRepository: (own) => WeekPlanRouter(
          personal: own,
          household: household,
          scope: HouseholdWeekScope(
            enabled: () => true,
            resolve: (_) async {
              scopeQueries++;
              return _householdId;
            },
          ),
        ),
      );
      TestServiceLocator.registerMock<MenuService>(menu);
      TestServiceLocator.registerMock<PantryService>(pantry);
      TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    });

    void reportHousehold(_Counted c, String path) {
      // ignore: avoid_print
      print(
        'BASELINE household $path: taps=${c.taps} '
        'householdWeekReads=${household.fetches} '
        'ownWeekReads=${h.repository.fetches} scopeQueries=$scopeQueries',
      );
    }

    testWidgets('D the default tab, in a household week', (tester) async {
      await withClock(Clock.fixed(flowMonday), () async {
        final c = await open(tester);
        await openBox(c);
        await c.tap('Snabb vecka', find.text(_quickWeek));
        await c.tap('Föreslå veckomeny', generateButton());
        await shopFromSavedWeek(c);
        verifyEnd(c);
        reportHousehold(c, 'D-default-kalender');
        expect(household.saves, hasLength(1), reason: 'the household week');
        expect(household.saves.single.householdId, _householdId);
        expect(h.repository.saves, isEmpty, reason: 'never the own week');
        expect(h.repository.fetches, 0, reason: 'own week reads');
        expect(household.fetches, 4, reason: 'household week reads');
        expect(scopeQueries, 1, reason: 'one household query a session');
      });
    });
  });

  group('household week with its listener (BUT-2561 del 2b)', () {
    late LiveHouseholdStore household;

    setUp(() async {
      await h.tearDown();
      h = VeckomenyFlowHarness();
      household = LiveHouseholdStore(currentUserId: () => flowUserId);
      late WeekPlanRouter router;
      await h.setUp(
        weekRepository: (own) => router = WeekPlanRouter(
          personal: own,
          household: household,
          scope: HouseholdWeekScope(
            enabled: () => true,
            resolve: (_) async => _householdId,
          ),
          householdWatcher: household.live,
        ),
      );
      TestServiceLocator.registerMock<HouseholdWeekLiveService>(
        flowLiveService(router),
      );
      TestServiceLocator.registerMock<MenuService>(menu);
      TestServiceLocator.registerMock<PantryService>(pantry);
      TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    });

    testWidgets('D the default tab: the listener answers the shown week', (
      tester,
    ) async {
      await withClock(Clock.fixed(flowMonday), () async {
        final c = await open(tester);
        await openBox(c);
        await c.tap('Snabb vecka', find.text(_quickWeek));
        await c.tap('Föreslå veckomeny', generateButton());
        await shopFromSavedWeek(c);
        verifyEnd(c);
        // ignore: avoid_print
        print(
          'D2B household D-default-kalender: taps=${c.taps} '
          'listens=${household.listens} '
          'listenerReads=${household.listenerReads} gets=${household.gets}',
        );
        expect(household.stored.saves, hasLength(1));
        expect(h.repository.fetches, 0, reason: 'own week reads');
        expect(household.listens, 1, reason: 'one listener on the week');
        expect(
          household.gets,
          1,
          reason: 'only the past week the generator reads for recency',
        );
        expect(
          household.listenerReads,
          2,
          reason: 'the first answer, then the server\'s copy of the save',
        );
      });
    });
  });

  testWidgets('merge sheet defaults: all three switches on', (tester) async {
    await withClock(Clock.fixed(flowMonday), () async {
      final c = await open(tester, mode: 'lista');
      await openBox(c);
      await c.tap('Snabb vecka', find.text(_quickWeek));
      await c.tap('Föreslå veckomeny', generateButton());
      await c.tap(
        'Till inköpslista',
        find.byKey(const ValueKey('veckomeny-cart')),
      );
      await tester.tap(find.byKey(ShoppingMergeSheet.detailsToggleKey));
      await tester.pump(const Duration(milliseconds: 300));
      for (final which in ShoppingMergeSwitch.values) {
        final box = find.descendant(
          of: find.byKey(ShoppingMergeSheet.switchKey(which)),
          matching: find.byType(ButleryCheckbox),
        );
        expect(
          tester.widget<ButleryCheckbox>(box).value,
          isTrue,
          reason: '$which',
        );
      }
      expect(find.text(_sv.shoppingMergeDuplicatesTitle), findsOneWidget);
      expect(find.text(_sv.shoppingMergeConvertTitle), findsOneWidget);
      expect(find.text(_sv.shoppingMergePantryTitle), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(ShoppingMergeSheet.confirmKey),
          matching: find.text(_sv.shoppingMergeAdd(1)),
        ),
        findsOneWidget,
      );
    });
  });
}
