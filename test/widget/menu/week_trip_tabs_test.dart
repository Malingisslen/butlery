// Hushållet del 5b, "Min resa": the two tabs over the week menu's calendar.
// The view model is real, the trip service is real over the device store,
// and the week service is mocked for its I/O.

import 'dart:ui' show SemanticsRole, Tristate;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/week_trip_tabs.dart';

import '../../test_support/base_unit_test.dart';
import '../../unit/repositories/fake_week_plan_watcher.dart';
import '../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _Trips implements HouseholdTripRepository {
  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async => const [];

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

const _hid = 'h1';
const _me = 'erik';
final _monday = DateTime(2026, 12, 21);
final _nextMonday = DateTime(2026, 12, 28);
final _now = DateTime(2026, 12, 21, 9);
const _band =
    'Din egen vecka medan du är bortrest. Varorna går till din egen lista.';

void main() {
  late _MockService service;
  late HouseholdTripService trips;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(DateTime(2026));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    final recipes = _MockRecipes();
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(_me);
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(() => service.readWeek(any())).thenAnswer(
      (inv) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.emptyHousehold(
          householdId: _hid,
          date: inv.positionalArguments.first as DateTime,
        ),
        readFailed: false,
      ),
    );
    when(() => service.readOwnWeek(any())).thenAnswer(
      (inv) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(
          userId: _me,
          date: inv.positionalArguments.first as DateTime,
        ),
        readFailed: false,
      ),
    );
    trips = HouseholdTripService(
      repository: _Trips(),
      currentUserId: () => _me,
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      householdTrips: trips,
      householdLive: HouseholdWeekLiveService(
        watcher: FakeWeekPlanWatcher(),
        currentUserId: () => _me,
        observeLifecycle: false,
        logEvent: (_, _) {},
      ),
    );
  });

  tearDown(() => vm.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
            value: vm,
            child: const SingleChildScrollView(child: WeekTripTabs()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The test font draws every glyph a full em wide, so on a narrow screen the
  // tabs take their scrolling shape and a tab can start off screen.
  Future<void> tapTab(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> tripTueToThu() =>
      trips.saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2026, 12, 24));

  void run(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        name,
        (tester) => withClock(Clock.fixed(_now), () => body(tester)),
      );

  run('draws nothing without a trip', (tester) async {
    await vm.loadWeek(_monday);
    await pump(tester);

    expect(find.byKey(WeekTripTabs.tabsKey), findsNothing);
    expect(find.text('Min resa'), findsNothing);
  });

  run('draws nothing on a week the trip does not touch', (tester) async {
    await tripTueToThu();
    await vm.loadWeek(_nextMonday);
    await pump(tester);

    expect(find.byKey(WeekTripTabs.tabsKey), findsNothing);
  });

  run('draws nothing on a personal week', (tester) async {
    await tripTueToThu();
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(userId: _me, date: _monday),
        readFailed: false,
      ),
    );
    await vm.loadWeek(_monday);
    await pump(tester);

    expect(find.byKey(WeekTripTabs.tabsKey), findsNothing);
  });

  run('on the household week the trip touches: both tabs, household '
      'selected, no line or band', (tester) async {
    await tripTueToThu();
    await vm.loadWeek(_monday);
    await pump(tester);

    expect(find.byKey(WeekTripTabs.tabsKey), findsOneWidget);
    expect(find.text('Hushållets vecka'), findsOneWidget);
    expect(find.text('Min resa'), findsOneWidget);
    expect(find.byKey(WeekTripTabs.lineKey), findsNothing);
    expect(find.byKey(WeekTripTabs.bandKey), findsNothing);
  });

  run('"Min resa" names the trip days in this week and shows the band', (
    tester,
  ) async {
    await tripTueToThu();
    await vm.loadWeek(_monday);
    await pump(tester);

    await tapTab(tester, 'Min resa');

    expect(vm.weekView, WeekPlanView.trip);
    expect(find.text('Min resa · tis–tors'), findsOneWidget);
    expect(find.text(_band), findsOneWidget);
    verify(() => service.readOwnWeek(_monday)).called(1);

    await tapTab(tester, 'Hushållets vecka');
    expect(vm.weekView, WeekPlanView.household);
    expect(find.byKey(WeekTripTabs.bandKey), findsNothing);
  });

  run('a trip ending on Tuesday next week names only this week\'s days', (
    tester,
  ) async {
    await trips.saveOwnTrip(
      _hid,
      DateTime(2026, 12, 26),
      DateTime(2026, 12, 29),
    );
    await vm.loadWeek(_monday);
    await pump(tester);

    await tapTab(tester, 'Min resa');

    expect(find.text('Min resa · lör–sön'), findsOneWidget);
  });

  run('the tabs are tabs and announce which one is selected', (tester) async {
    final handle = tester.ensureSemantics();
    await tripTueToThu();
    await vm.loadWeek(_monday);
    await pump(tester);

    SemanticsData tab(String label) =>
        tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();

    expect(tab('Hushållets vecka').role, SemanticsRole.tab);
    expect(tab('Min resa').role, SemanticsRole.tab);
    expect(
      tab('Hushållets vecka').flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(tab('Min resa').flagsCollection.isSelected, Tristate.isFalse);

    await tapTab(tester, 'Min resa');
    expect(tab('Min resa').flagsCollection.isSelected, Tristate.isTrue);
    handle.dispose();
  });

  run('holds at 200 % text on a 320 dp screen', (tester) async {
    await tripTueToThu();
    await vm.loadWeek(_monday);
    await pump(tester, textScale: 2, width: 320);

    await tapTab(tester, 'Min resa');

    expect(tester.takeException(), isNull);
    expect(find.text('Min resa · tis–tors'), findsOneWidget);
    expect(find.text(_band), findsOneWidget);
    // The line and the band wrap inside the screen: nothing cut off at the
    // edge and no line dropped. The tabs scroll sideways instead, so they are
    // not measured here.
    for (final key in [WeekTripTabs.lineKey, WeekTripTabs.bandKey]) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byKey(key), matching: find.byType(RichText)),
      );
      final right = paragraph.localToGlobal(Offset(paragraph.size.width, 0)).dx;
      expect(right, lessThanOrEqualTo(320));
      expect(paragraph.didExceedMaxLines, isFalse);
    }
  });
}
