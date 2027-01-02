/// Widget tests for [CalendarWeeklyMenuWidget] (BUT-361).
///
/// Drives a real `WeeklyMenuPlanViewModel` with a mocked
/// `WeeklyMenuPlanService` + `UnifiedRecipeService` so the view-model's own
/// state transitions exercise the widget.
library;

import 'package:clock/clock.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/cards/empty_notice_card.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/menu_recipe_selection_dialog.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_header.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_sheet.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar/week_copy.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../golden/golden_helper.dart';
import '../../test_support/semantics_announcement.dart';
import '../../test_support/own_recipes_only.dart';

class _MockWeeklyMenuPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  // BUT-2215: the week menu listens from its constructor.
  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockUnifiedRecipeService extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockMenuShoppingListGenerator extends Mock
    implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

class _FakeOwnProfile extends Fake
    with ChangeNotifier
    implements OwnProfileReader {
  _FakeOwnProfile({required bool perMealChoice})
    : currentUserProfile = UserProfile(
        uid: 'test-user-123',
        displayName: 'Malin',
        email: 'malin@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
        useMealAllergenScope: perMealChoice,
      );

  @override
  final UserProfile currentUserProfile;
}

class _FakeHouseholdService extends Fake implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;

  @override
  bool get groupsUnknown => false;

  @override
  bool get hasHousehold => true;
}

// BUT-1982: the presence row and the "Vilka äter?" sheet both resolve the
// household stack off the ServiceLocator; these back it for that one group.
class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockHouseholdRosterService extends Mock
    implements HouseholdRosterService {}

WeeklyMenuPlan _plan({
  String userId = 'u-1',
  required DateTime weekStart,
  List<WeeklyMenuPlanEntry> entries = const [],
}) {
  final ws = IsoWeekUtils.weekStartOf(weekStart);
  final createdAt = DateTime(2026, 4, 18);
  return WeeklyMenuPlan(
    id: IsoWeekUtils.weekIdFor(userId, ws),
    userId: userId,
    weekStartDate: ws,
    entries: entries,
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

WeeklyMenuPlanEntry _entry({
  required DayOfWeek day,
  required MealSlot slot,
  required String id,
  String recipeId = 'r-1',
  String title = 'Test Recept',
}) {
  return WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: title,
  );
}

/// Wraps [child] in a MaterialApp + localization delegates + a provided
/// [WeeklyMenuPlanViewModel]. Uses the same theme/locale the app ships with.
Widget _host({
  required WeeklyMenuPlanViewModel vm,
  required Widget child,
  RouteFactory? onGenerateRoute,
}) {
  return MaterialApp(
    onGenerateRoute: onGenerateRoute,
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
      value: vm,
      child: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

/// The week actions live in the root bar's ⋮ (V-135); this calls the same
/// handlers the root menu calls, on the view model the calendar shows.
Future<void> tapWeekAction(WidgetTester tester, String label) async {
  final context = tester.element(find.byType(Scaffold).first);
  final vm = context.read<WeeklyMenuPlanViewModel>();
  switch (label) {
    case 'Välj flera att flytta':
      vm.beginSelection();
    case 'Rensa veckan':
      unawaited(clearWeekWithUndo(context, vm));
    case 'Kopiera denna vecka → nästa vecka':
      unawaited(copyWeekToNextWithResult(context, vm));
    default:
      fail('unknown week action $label');
  }
  await tester.pump();
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeWeeklyMenuPlan());
    registerFallbackValue(RecipeFactory.build(id: 'fallback-recipe'));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  group('CalendarWeeklyMenuWidget', () {
    late _MockWeeklyMenuPlanService service;
    late _MockUnifiedRecipeService recipeService;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      service = _MockWeeklyMenuPlanService();
      recipeService = _MockUnifiedRecipeService();
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((_) async {});
      // The view model listens to the recipe list from its constructor.
      when(
        () => recipeService.stateStream,
      ).thenAnswer((_) => const Stream.empty());
    });

    testWidgets('an empty week draws no notice card: the prompt field '
        'above it says it (V-30)', (
      tester,
    ) async {
      final emptyPlan = _plan(weekStart: DateTime(2026, 4, 13));
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: emptyPlan, readFailed: false),
      );

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
      );
      // Let the post-frame callback + async load resolve.
      await tester.pumpAndSettle();

      expect(find.byType(EmptyNoticeCard), findsNothing);
    });

    testWidgets(
      'a failed read offers a retry, and it retries the REQUESTED week '
      '(BUT-1939)',
      (tester) async {
        // The error state replaces the whole calendar, week navigation
        // included, so the "Försök igen" the message names has to be a real
        // control here — and it must not silently retry today's week.
        final requested = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 20));
        final plan = _plan(weekStart: requested);
        var failNext = true;
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: failNext),
        );

        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);

        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();
        await vm.loadWeek(requested);
        await tester.pumpAndSettle();

        expect(find.text('Försök igen'), findsOneWidget);

        failNext = false;
        // Without this the verify below is already satisfied by the two loads
        // that happen BEFORE the tap, so it would say nothing about the tap.
        clearInteractions(service);
        await tester.tap(find.text('Försök igen'));
        await tester.pumpAndSettle();

        verify(() => service.readWeek(requested)).called(1);
        expect(vm.plan, isNotNull);
        expect(vm.currentWeekStart, equals(requested));
      },
    );

    testWidgets('a planned dish shows the recipe\'s current title, not the one '
        'stored when it was placed', (tester) async {
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: _plan(
            weekStart: weekStart,
            entries: [
              _entry(
                day: DayOfWeek.mon,
                slot: MealSlot.middag,
                id: 'mon-m',
                recipeId: 'r-mon',
                title: 'Gammalt namn',
              ),
            ],
          ),
          readFailed: false,
        ),
      );
      when(
        () => recipeService.getRecipeById('r-mon'),
      ).thenReturn(RecipeFactory.build(id: 'r-mon', title: 'Nytt namn'));

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nytt namn'), findsOneWidget);
      expect(find.text('Gammalt namn'), findsNothing);
    });

    testWidgets('populated week renders one row per DayOfWeek (7) with lunch + '
        'middag + övrigt columns per row', (tester) async {
      // Pick a week different from "this week" so the today-badge path
      // is off (tested separately below).
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
      final populated = _plan(
        weekStart: weekStart,
        entries: [
          _entry(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            id: 'mon-m',
            recipeId: 'r-mon',
            title: 'Pasta',
          ),
          _entry(
            day: DayOfWeek.fri,
            slot: MealSlot.lunch,
            id: 'fri-l',
            recipeId: 'r-fri',
            title: 'Tacos',
          ),
        ],
      );
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: populated, readFailed: false),
      );

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
      );
      await tester.pumpAndSettle();

      // 7 day labels (mån, tis, ons, tor, fre, lör, sön) rendered as
      // SIZE-UPPERED text with letterSpacing. Assert by Swedish prefix.
      for (final label in const [
        'MÅN',
        'TIS',
        'ONS',
        'TOR',
        'FRE',
        'LÖR',
        'SÖN',
      ]) {
        expect(
          find.text(label),
          findsOneWidget,
          reason: 'expected day header $label',
        );
      }

      // The two populated cells surface their recipe titles as written.
      expect(find.text('Pasta'), findsOneWidget);
      expect(find.text('Tacos'), findsOneWidget);
    });

    testWidgets('overflow tray is visible with one draggable chip per overflow '
        'recipe when vm.overflow.isNotEmpty', (tester) async {
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
      final emptyPlan = _plan(weekStart: weekStart);
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: emptyPlan, readFailed: false),
      );
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
        ),
      ).thenReturn(
        WeeklyMenuDistributionResult(
          plan: emptyPlan,
          overflow: [
            RecipeFactory.build(id: 'overflow-1', title: 'Överflöd Ett'),
            RecipeFactory.build(id: 'overflow-2', title: 'Överflöd Två'),
          ],
        ),
      );

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      addTearDown(vm.dispose);

      // Seed overflow via the VM before the widget mounts.
      await vm.loadWeek(weekStart);
      await vm.applyGeneratedMenu(const {'middag': []});

      await tester.pumpWidget(
        _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
      );
      await tester.pumpAndSettle();

      // P5-U23: the tray counts in dishes: nothing
      // was placed and two did not fit.
      expect(find.text('0 av 2 rätter placerade'), findsOneWidget);
      // Each overflow recipe is named as written, never lower-cased
      expect(find.text('Överflöd Ett'), findsOneWidget);
      expect(find.text('Överflöd Två'), findsOneWidget);
    });

    testWidgets('today badge renders only when the visible week matches the '
        'current ISO week', (tester) async {
      // Use "today" so the visible week equals the current ISO week.
      final nowWeekStart = IsoWeekUtils.weekStartOf(DateTime.now());
      final plan = _plan(
        weekStart: nowWeekStart,
        entries: [
          _entry(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            id: 'any',
            title: 'AnyRecipe',
          ),
        ],
      );
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
      );

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
      );
      await tester.pumpAndSettle();

      // "I DAG" badge (weeklyMenuTodayBadge, drawn in capitals) only renders
      // for the current ISO week. Because `nowWeekStart ==
      // weekStartOf(DateTime.now())`, exactly one day carries it.
      expect(find.text('I DAG'), findsOneWidget);
      // The week row names the current week and has no way back to today.
      expect(find.text('Denna vecka'), findsOneWidget);
      expect(find.text('Till i dag'), findsNothing);
    });

    testWidgets(
      'today badge is absent when the visible week is NOT the current '
      'ISO week (past-week view)',
      (tester) async {
        // Any week other than today's. 3 weeks back puts us squarely outside.
        final pastWeek = IsoWeekUtils.weekStartOf(
          DateTime.now().subtract(const Duration(days: 21)),
        );
        final plan = _plan(
          weekStart: pastWeek,
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              id: 'past',
              title: 'PastRecipe',
            ),
          ],
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );

        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await vm.loadWeek(pastWeek);

        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();

        // Premise: the past week is on screen, so the absence means something.
        expect(find.text('MÅN'), findsOneWidget);
        expect(find.text('I DAG'), findsNothing);
        // Another week offers the way back, and is not named "Denna vecka".
        expect(find.text('Till i dag'), findsOneWidget);
        expect(find.text('Denna vecka'), findsNothing);

        clearInteractions(service);
        await tester.tap(find.text('Till i dag'));
        await tester.pumpAndSettle();
        // The tap asks for the week that holds today.
        final asked = verify(() => service.readWeek(captureAny())).captured;
        expect(
          asked.map((d) => IsoWeekUtils.weekStartOf(d as DateTime)),
          contains(IsoWeekUtils.weekStartOf(DateTime.now())),
        );
      },
    );

    testWidgets('week-nav buttons call vm.previousWeek / vm.nextWeek on tap', (
      tester,
    ) async {
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
      final thisWeek = _plan(
        weekStart: weekStart,
        entries: [
          _entry(
            day: DayOfWeek.tue,
            slot: MealSlot.middag,
            id: 'tue',
            title: 'Tuesday Recipe',
          ),
        ],
      );
      final prevWeek = _plan(
        weekStart: weekStart.subtract(const Duration(days: 7)),
        entries: [
          _entry(
            day: DayOfWeek.wed,
            slot: MealSlot.lunch,
            id: 'wed-prev',
            title: 'Prev Wed',
          ),
        ],
      );
      final nextWeek = _plan(
        weekStart: weekStart.add(const Duration(days: 7)),
        entries: [
          _entry(
            day: DayOfWeek.thu,
            slot: MealSlot.lunch,
            id: 'thu-next',
            title: 'Next Thu',
          ),
        ],
      );
      when(
        () => service.readWeek(thisWeek.weekStartDate),
      ).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: thisWeek, readFailed: false),
      );
      when(
        () => service.readWeek(prevWeek.weekStartDate),
      ).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: prevWeek, readFailed: false),
      );
      when(
        () => service.readWeek(nextWeek.weekStartDate),
      ).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: nextWeek, readFailed: false),
      );

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      addTearDown(vm.dispose);

      // Pin the wall clock to a date inside thisWeek so the widget's
      // post-frame `loadWeek(clock.now())` asks for thisWeek (mocked
      // above) rather than today's actual week (un-mocked). The widget
      // does the initial load itself — no `vm.loadWeek(weekStart)`
      // pre-seed needed here.
      await withClock(
        Clock.fixed(weekStart.add(const Duration(hours: 12))),
        () async {
          await tester.pumpWidget(
            _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
          );
          await tester.pumpAndSettle();

          // Nav arrows use ButleryIcons.chevronLeft / chevron_right.
          await tester.tap(find.byIcon(ButleryIcons.chevronRight));
          await tester.pumpAndSettle();
          expect(vm.currentWeekStart, nextWeek.weekStartDate);

          // Going back twice crosses the anchor to prevWeek.
          await tester.tap(find.byIcon(ButleryIcons.chevronLeft));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(ButleryIcons.chevronLeft));
          await tester.pumpAndSettle();
          expect(vm.currentWeekStart, prevWeek.weekStartDate);
        },
      );
    });

    // BUT-1043: multi-select orchestration. These drive the REAL view-model
    // (selection-mode flips header <-> action bar; copy/select buttons only
    // appear when the week has entries) rather than the VM in isolation.
    group('multi-select orchestration (BUT-1043)', () {
      Future<WeeklyMenuPlanViewModel> pumpPopulated(
        WidgetTester tester, {
        required WeeklyMenuPlan plan,
        RouteFactory? onGenerateRoute,
      }) async {
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(
            vm: vm,
            child: const CalendarWeeklyMenuWidget(),
            onGenerateRoute: onGenerateRoute,
          ),
        );
        await tester.pumpAndSettle();
        return vm;
      }

      testWidgets(
        'entering selection mode swaps the nav header for the selection '
        'action bar, and cancelling restores it',
        (tester) async {
          final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
          final vm = await pumpPopulated(
            tester,
            plan: _plan(
              weekStart: weekStart,
              entries: [
                _entry(
                  day: DayOfWeek.mon,
                  slot: MealSlot.middag,
                  id: 'm',
                  title: 'Pasta',
                ),
              ],
            ),
          );

          // Baseline: nav header present, action bar absent.
          expect(find.byType(WeekNavHeader), findsOneWidget);
          expect(find.byType(SelectionActionBar), findsNothing);

          // Tap the select button -> beginSelection().
          await tapWeekAction(tester, 'Välj flera att flytta');
          await tester.pumpAndSettle();
          expect(vm.selectionMode, isTrue);
          expect(find.byType(SelectionActionBar), findsOneWidget);
          expect(
            find.byType(WeekNavHeader),
            findsNothing,
            reason: 'nav header is replaced while selecting',
          );

          // Tap cancel (close) in the action bar -> clearSelection().
          await tester.tap(find.byIcon(ButleryIcons.x));
          await tester.pumpAndSettle();
          expect(vm.selectionMode, isFalse);
          expect(find.byType(WeekNavHeader), findsOneWidget);
          expect(find.byType(SelectionActionBar), findsNothing);
        },
      );

      testWidgets(
        'in selection mode, tapping an assigned cell toggles its selection '
        'and does NOT navigate',
        (tester) async {
          final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
          // The recipe resolves, so a tap that also opened it would push.
          when(
            () => recipeService.getRecipeById('r-mon'),
          ).thenReturn(RecipeFactory.build(id: 'r-mon', title: 'Pasta'));
          RouteSettings? pushed;
          final vm = await pumpPopulated(
            tester,
            onGenerateRoute: (settings) {
              pushed = settings;
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Text('RECIPE PAGE'),
              );
            },
            plan: _plan(
              weekStart: weekStart,
              entries: [
                _entry(
                  day: DayOfWeek.mon,
                  slot: MealSlot.middag,
                  id: 'mon-m',
                  recipeId: 'r-mon',
                  title: 'Pasta',
                ),
              ],
            ),
          );

          // Enter selection mode.
          await tapWeekAction(tester, 'Välj flera att flytta');
          await tester.pumpAndSettle();

          // Before tapping: the cell shows an EMPTY checkbox.
          expect(find.byIcon(ButleryIcons.circle), findsOneWidget);
          expect(find.byIcon(ButleryIcons.circleCheck), findsNothing);

          // Tap the assigned cell (its title surfaces the recipe).
          await tester.tap(find.text('Pasta'));
          await tester.pumpAndSettle();

          // The entry is now selected: filled checkbox, VM agrees, count is 1.
          expect(vm.isSelected('mon-m'), isTrue);
          expect(vm.selectedCount, 1);
          expect(find.byIcon(ButleryIcons.circleCheck), findsOneWidget);
          expect(find.byIcon(ButleryIcons.circle), findsNothing);
          expect(pushed, isNull);
          expect(find.text('RECIPE PAGE'), findsNothing);
        },
      );
    });

    // BUT-1280: the bulk-move target-picker flow. Drives the full UI path the
    // user takes after selecting entries: open the "Flytta till" bottom sheet
    // from the selection action bar, pick a (day, slot) target -> the move is
    // persisted via the service + a success snackbar is shown; and the
    // dismiss-without-picking path -> no move, sheet just closes.
    group('bulk-move target picker (BUT-1280)', () {
      /// Pump a one-entry week, enter selection mode, and select the single
      /// entry so the move action becomes enabled. Returns the live VM.
      Future<WeeklyMenuPlanViewModel> pumpSelectedOneEntry(
        WidgetTester tester, {
        required WeeklyMenuPlan plan,
      }) async {
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();

        // Enter selection mode and select the one populated cell.
        await tapWeekAction(tester, 'Välj flera att flytta');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pasta'));
        await tester.pumpAndSettle();
        expect(vm.selectedCount, 1);
        return vm;
      }

      WeeklyMenuPlan oneEntryWeek() {
        final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
        return _plan(
          weekStart: weekStart,
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              id: 'mon-m',
              recipeId: 'r-mon',
              title: 'Pasta',
            ),
          ],
        );
      }

      testWidgets(
        'tapping move opens the target sheet, picking a (day, slot) fires '
        'bulkMoveEntries and shows the success snackbar',
        (tester) async {
          final plan = oneEntryWeek();
          // The bulk move re-reads the same week afterwards (_fetchWeek), so
          // readWeek is already stubbed by pumpSelectedOneEntry to return `plan`.
          when(
            () => service.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: any(named: 'entryIds'),
              toDay: any(named: 'toDay'),
              toSlot: any(named: 'toSlot'),
              adjust: any(named: 'adjust'),
            ),
          ).thenAnswer((_) async => 1);

          final vm = await pumpSelectedOneEntry(tester, plan: plan);

          // The action bar's move button (drive_file_move_outline) opens the
          // "Flytta till" target sheet.
          await tester.tap(find.byIcon(ButleryIcons.move));
          await tester.pumpAndSettle();
          expect(
            find.text('Flytta till'),
            findsOneWidget,
            reason: 'the bulk-move target sheet header',
          );
          // 7 days × 3 slots = 21 target rows in the sheet.
          expect(find.byType(ButleryItemRow), findsNWidgets(21));

          // Each row is one tappable node that names itself once, not a
          // second labelled wrapper beside it.
          final handle = tester.ensureSemantics();
          expect(find.bySemanticsLabel(RegExp(' · ')), findsNWidgets(21));
          expect(
            find.bySemanticsLabel(RegExp('^mån lunch', caseSensitive: false)),
            findsNothing,
          );
          handle.dispose();

          // Pick "Mån · lunch" — the first tile in the sheet (guaranteed
          // on-screen at the default 800x600 surface) and a unique title.
          await tester.tap(find.text('Mån · lunch'));
          await tester.pumpAndSettle();

          // The move was persisted to the target the user picked.
          verify(
            () => service.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: ['mon-m'],
              toDay: DayOfWeek.mon,
              toSlot: MealSlot.lunch,
              adjust: any(named: 'adjust'),
            ),
          ).called(1);
          // Success snackbar: "1 recept flyttat" (singular plural form).
          expect(find.text('1 recept flyttat'), findsOneWidget);
          // Selection mode is exited after a successful move.
          expect(vm.selectionMode, isFalse);
          expect(find.byType(SelectionActionBar), findsNothing);
        },
      );

      testWidgets(
        'a failed bulk move (service returns null path) shows the error '
        'snackbar instead of the success one',
        (tester) async {
          final plan = oneEntryWeek();
          // Throwing makes the VM's executeAsyncVoid fail, so bulkMoveSelected
          // returns null and the view shows the error snackbar.
          when(
            () => service.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: any(named: 'entryIds'),
              toDay: any(named: 'toDay'),
              toSlot: any(named: 'toSlot'),
              adjust: any(named: 'adjust'),
            ),
          ).thenThrow(StateError('move failed'));

          await pumpSelectedOneEntry(tester, plan: plan);

          await tester.tap(find.byIcon(ButleryIcons.move));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Mån · lunch'));
          await tester.pumpAndSettle();

          // The failure surfaces the error copy (in the snackbar, and also in
          // the VM's error-state body via the errorPrefix) — at least once, and
          // never the success copy.
          expect(find.text('Kunde inte flytta recepten'), findsWidgets);
          expect(find.text('1 recept flyttat'), findsNothing);
        },
      );

      testWidgets(
        'dismissing the target sheet without picking leaves the selection '
        'intact and never calls bulkMoveEntries',
        (tester) async {
          final plan = oneEntryWeek();
          final vm = await pumpSelectedOneEntry(tester, plan: plan);

          await tester.tap(find.byIcon(ButleryIcons.move));
          await tester.pumpAndSettle();
          expect(find.text('Flytta till'), findsOneWidget);

          // Dismiss by tapping the modal barrier (no target chosen).
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();

          // Sheet is gone, no move happened, and the selection survives so the
          // user can re-open the picker.
          expect(find.text('Flytta till'), findsNothing);
          verifyNever(
            () => service.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: any(named: 'entryIds'),
              toDay: any(named: 'toDay'),
              toSlot: any(named: 'toSlot'),
              adjust: any(named: 'adjust'),
            ),
          );
          expect(vm.selectionMode, isTrue);
          expect(vm.selectedCount, 1);
        },
      );
    });

    // BUT-1962: the ViewModel's `clearWeek()` bool is pinned in the VM suite,
    // but nothing pinned the VIEW consuming it — reverting the `!cleared` gate
    // in `_onClearWeek` reddened no test at any layer, and that gate IS the
    // user-visible half: a refused clear used to announce "Veckan rensad" over
    // the error state, offering an "Ångra" that arms nothing.
    group('clear-week announcement is gated on the outcome', () {
      Future<WeeklyMenuPlanViewModel> pumpWeekWithOneEntry(
        WidgetTester tester,
      ) async {
        final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
        final plan = _plan(
          weekStart: weekStart,
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              id: 'mon-m',
              recipeId: 'r-mon',
              title: 'Pasta',
            ),
          ],
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        when(
          () => service.clearWeek(any()),
        ).thenReturn(_plan(weekStart: weekStart));
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();
        return vm;
      }

      testWidgets('a REFUSED clear shows no success snackbar', (tester) async {
        await pumpWeekWithOneEntry(tester);
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('denied'));

        await tapWeekAction(tester, 'Rensa veckan');
        await tester.pumpAndSettle();

        expect(find.text('Veckan rensad'), findsNothing);
      });

      // The control: without it the assertion above would pass against a view
      // that never shows the snackbar at all.
      testWidgets('a successful clear does show it', (tester) async {
        await pumpWeekWithOneEntry(tester);
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapWeekAction(tester, 'Rensa veckan');
        await tester.pumpAndSettle();

        expect(find.text('Veckan rensad'), findsOneWidget);
      });
    });

    // BUT-1982, same shape as the group above. No VM-suite call site asserts
    // the returned bool, so a viewmodel test cannot see whether the VIEW reads
    // it. The presence row is the only surface that announces the write, so
    // these drive the real tap -> sheet -> confirm path.
    //
    // "Klar" and "Använd för hela dagen" are separate confirms in the sheet,
    // and "Klar" saves only when something changed.
    //
    // The presence row only renders for a household roster of MORE THAN ONE,
    // so it needs a registered household stack. That setup is scoped to this
    // group.
    group('BUT-1982 presence notice is gated on the outcome', () {
      const notice = 'närvaron uppdaterad – planerade rätter ligger kvar';
      final presenceWeekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
      // The week already has a menu, which is what makes the notice reachable
      // at all. A dish in a lunch or middag cell is what opens the sheet.
      final presenceWeekPlan = _plan(
        weekStart: presenceWeekStart,
        entries: [
          _entry(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            id: 'mon-o',
            recipeId: 'r-mon',
            title: 'Pasta',
          ),
        ],
      );

      setUp(() async {
        await BaseUnitTest.setupUnitWithProductionLocator();

        final householdRepo = _MockHouseholdRepository();
        final household = Household.create(creatorId: 'test-user-123');
        when(
          () => householdRepo.getActiveForUser(any()),
        ).thenAnswer((_) async => household);
        TestServiceLocator.registerSingleton<HouseholdRepository>(
          householdRepo,
        );

        final rosterService = _MockHouseholdRosterService();
        when(
          () => rosterService.dinersChanged,
        ).thenAnswer((_) => const Stream<void>.empty());
        when(() => rosterService.tryGetRoster(any())).thenAnswer(
          (_) async => const [
            HouseholdRosterMember(
              memberId: 'test-user-123',
              type: HouseholdMemberType.user,
              displayName: 'Malin',
              isMinor: false,
            ),
            HouseholdRosterMember(
              memberId: 'diner-1',
              type: HouseholdMemberType.profile,
              displayName: 'Ester',
              isMinor: true,
            ),
          ],
        );
        TestServiceLocator.registerSingleton<HouseholdRosterService>(
          rosterService,
        );
      });

      tearDown(() async {
        await TestServiceLocator.reset();
        prod_di.ServiceLocator.reset();
      });

      testWidgets('the week as a list names how many eat, from the household '
          'the view loaded', (tester) async {
        when(() => service.readWeek(any())).thenAnswer(
          (_) async =>
              WeeklyMenuPlanRead(plan: presenceWeekPlan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(
            vm: vm,
            child: const CalendarWeeklyMenuWidget(asList: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pasta'), findsOneWidget);
        expect(find.text('· 2 äter'), findsOneWidget);
      });

      /// Pumps a week that already has a dish (so `hadMenu` is true — the
      /// notice is only ever shown for a week with a generated menu), then taps
      /// the first slot's presence row and confirms "Klar".
      Future<void> tapPresenceAndConfirm(
        WidgetTester tester, {
        String confirmLabel = 'Klar',
        List<String> uncheck = const ['Ester'],
        int morePeople = 0,
      }) async {
        when(() => service.readWeek(any())).thenAnswer(
          (_) async =>
              WeeklyMenuPlanRead(plan: presenceWeekPlan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();

        final presenceRow = find.bySemanticsLabel(
          RegExp('^Visa val för'),
        );
        expect(
          presenceRow,
          findsWidgets,
          reason:
              'the presence row must render for a roster of more than one — '
              'without it this group would pass vacuously',
        );
        await tester.tap(presenceRow.first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vilka äter?'));
        await tester.pumpAndSettle();

        // The sheet is open, seeded with the whole roster.
        expect(find.text('Vilka äter?'), findsOneWidget);
        for (final name in uncheck) {
          await tester.tap(find.text(name));
          await tester.pumpAndSettle();
        }
        for (var i = 0; i < morePeople; i++) {
          await tester.tap(find.byKey(const ValueKey('meal-box-plus')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(confirmLabel));
        await tester.pumpAndSettle();
      }

      /// Opens the meal sheet on the first presence stop and taps "Öppna
      /// receptet", returning the route the calendar pushed.
      Future<RouteSettings?> openRecipeFromSheet(
        WidgetTester tester,
        WeeklyMenuPlan plan,
      ) async {
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        when(
          () => recipeService.getRecipeById('r-mon'),
        ).thenReturn(RecipeFactory.build(id: 'r-mon'));
        RouteSettings? pushed;
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(
            vm: vm,
            child: const CalendarWeeklyMenuWidget(),
            onGenerateRoute: (settings) {
              pushed = settings;
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Text('RECIPE PAGE'),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.bySemanticsLabel(RegExp('^Visa val för')).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vilka äter?'));
        await tester.pumpAndSettle();
        expect(find.text('Vilka äter?'), findsOneWidget);
        await tester.tap(find.text('Öppna receptet'));
        await tester.pumpAndSettle();
        return pushed;
      }

      testWidgets('"Öppna receptet" in the meal sheet opens the dish', (
        tester,
      ) async {
        final pushed = await openRecipeFromSheet(tester, presenceWeekPlan);

        expect(pushed?.name, Routes.recipeDetail);
        expect(find.text('RECIPE PAGE'), findsOneWidget);
        final args = pushed?.arguments as Map<String, Object?>;
        // Nobody is marked away, so no portion count rides along.
        expect(args.containsKey('presentServings'), isFalse);
        // Opened from the week: a list, even an empty one (BUT-2483).
        expect(args['weekVariants'], isA<List<EntryVariant>>());
        expect(args['weekVariants'], isEmpty);
        verifyNever(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        );
      });

      testWidgets("it carries the dish's chosen alternatives (BUT-2483)", (
        tester,
      ) async {
        const margarin = EntryVariant(
          ingredientIndex: 0,
          lineHash: '0123456789abcdef',
          chosen: 'margarin',
          reasonKey: 'mjölk',
          auto: true,
        );
        final plan = presenceWeekPlan.copyWith(
          entries: [
            presenceWeekPlan.entries.single.copyWith(variants: [margarin]),
          ],
        );
        final pushed = await openRecipeFromSheet(tester, plan);

        expect(
          (pushed?.arguments as Map<String, Object?>)['weekVariants'],
          [margarin],
        );
      });

      testWidgets('it carries the number of people home as servings', (
        tester,
      ) async {
        final plan = presenceWeekPlan.copyWith(
          presenceBySlot: {
            DayOfWeek.mon: {
              MealSlot.middag: ['test-user-123'],
            },
          },
        );
        final pushed = await openRecipeFromSheet(tester, plan);

        expect(pushed?.name, Routes.recipeDetail);
        expect(
          (pushed?.arguments as Map<String, Object?>)['presentServings'],
          1,
        );
      });

      testWidgets('a stored eater count is what cooking mode opens with', (
        tester,
      ) async {
        final plan = presenceWeekPlan.copyWith(
          eaterCounts: {
            DayOfWeek.mon: {MealSlot.middag: 5},
          },
        );
        final pushed = await openRecipeFromSheet(tester, plan);

        expect(pushed?.name, Routes.recipeDetail);
        expect(
          (pushed?.arguments as Map<String, Object?>)['presentServings'],
          5,
        );
      });

      Future<void> openSheetWithPerMealChoice(
        WidgetTester tester, {
        required bool perMealChoice,
      }) async {
        TestServiceLocator.registerSingleton<OwnProfileReader>(
          _FakeOwnProfile(perMealChoice: perMealChoice),
        );
        TestServiceLocator.registerSingleton<HouseholdService>(
          _FakeHouseholdService(),
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async =>
              WeeklyMenuPlanRead(plan: presenceWeekPlan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.bySemanticsLabel(RegExp('^Visa val för')).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vilka äter?'));
        await tester.pumpAndSettle();
        expect(find.text('Vilka äter?'), findsOneWidget);
      }

      testWidgets('the per-meal allergen choice shows the allergy note in '
          'the sheet', (tester) async {
        final handle = tester.ensureSemantics();
        await openSheetWithPerMealChoice(tester, perMealChoice: true);

        expect(find.text('Allergier kollas mot dem som äter.'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('without the per-meal allergen choice the sheet has no '
          'allergy note', (tester) async {
        final handle = tester.ensureSemantics();
        await openSheetWithPerMealChoice(tester, perMealChoice: false);

        expect(find.text('Allergier kollas mot dem som äter.'), findsNothing);
        handle.dispose();
      });

      testWidgets('an empty meal\'s sheet offers no recipe to open', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        when(() => service.readWeek(any())).thenAnswer(
          (_) async =>
              WeeklyMenuPlanRead(plan: presenceWeekPlan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();

        // Presence of an empty place is a long press; Tuesday has no dish.
        await tester.longPress(
          find.bySemanticsLabel(RegExp('^Lägg till.*lunch')).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Vilka äter?'), findsOneWidget);
        expect(find.text('Öppna receptet'), findsNothing);
        handle.dispose();
      });

      testWidgets('a REFUSED presence save shows no notice', (tester) async {
        final handle = tester.ensureSemantics();
        // BUT-1988: presence publishes from the resident plan and SAVES, so
        // the refusal to stage is the save's.
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('denied'));

        await tapPresenceAndConfirm(tester);

        expect(find.text(notice), findsNothing);
        handle.dispose();
      });

      // The control: without it the assertion above would pass against a view
      // that never shows the notice at all.
      testWidgets('a successful presence save does show it', (tester) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapPresenceAndConfirm(tester);

        expect(find.text(notice), findsOneWidget);
        handle.dispose();
      });

      // The OTHER branch of the ternary. Since BUT-1988 both branches end in the same `save`
      // and these cases assert only the notice, the ternary itself is
      // unwitnessed here: the fan-out is pinned in the viewmodel suite, and the
      // widget wiring is BUT-2126.
      testWidgets('a REFUSED "hela dagen" save shows no notice', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('denied'));

        await tapPresenceAndConfirm(
          tester,
          confirmLabel: 'Använd för hela dagen',
          uncheck: const [],
        );

        expect(find.text(notice), findsNothing);
        handle.dispose();
      });

      testWidgets('a successful "hela dagen" save does show it', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapPresenceAndConfirm(
          tester,
          confirmLabel: 'Använd för hela dagen',
          uncheck: const [],
        );

        expect(find.text(notice), findsOneWidget);
        handle.dispose();
      });

      // BUT-2362: the saved "away" list is what the per-meal allergen scope
      // later EXCLUDES from the household's allergens. Inverting it would
      // judge the people who are home as away, the unsafe direction, and no
      // other test reads what the view hands the viewmodel.
      Future<WeeklyMenuPlan> savedPlan() async {
        final captured = verify(
          () => service.saveRevision(
            captureAny(),
            previous: any(named: 'previous'),
          ),
        ).captured;
        return captured.last as WeeklyMenuPlan;
      }

      testWidgets('"Klar" with Ester unchecked stores Ester as away '
          'and Malin as present, for that one meal only', (tester) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapPresenceAndConfirm(tester, uncheck: ['Ester']);

        final plan = await savedPlan();
        expect(plan.awayBySlot.values.single.values.single, ['diner-1']);
        expect(plan.presenceBySlot.values.single.values.single, [
          'test-user-123',
        ]);
        expect(plan.awayBySlot.values.single.length, 1);
        handle.dispose();
      });

      testWidgets('"hela dagen" with Ester unchecked stores Ester as away '
          'on every presence slot of the day', (tester) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapPresenceAndConfirm(
          tester,
          confirmLabel: 'Använd för hela dagen',
          uncheck: ['Ester'],
        );

        final plan = await savedPlan();
        final awayDay = plan.awayBySlot.values.single;
        expect(awayDay.keys.toSet(), kPresenceSlots.toSet());
        for (final slot in kPresenceSlots) {
          expect(awayDay[slot], ['diner-1']);
        }
        final presentDay = plan.presenceBySlot.values.single;
        for (final slot in kPresenceSlots) {
          expect(presentDay[slot], ['test-user-123']);
        }
        handle.dispose();
      });

      testWidgets('"Klar" after one more person stores the count above the '
          'ticked members for that meal', (tester) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapPresenceAndConfirm(tester, uncheck: const [], morePeople: 1);

        final plan = await savedPlan();
        expect(plan.eaterCountFor(DayOfWeek.mon, MealSlot.middag), 3);
        handle.dispose();
      });

      testWidgets('"hela dagen" after one more person counts lunch and '
          'middag alike', (tester) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await tapPresenceAndConfirm(
          tester,
          confirmLabel: 'Använd för hela dagen',
          uncheck: const [],
          morePeople: 1,
        );

        final plan = await savedPlan();
        expect(plan.eaterCountFor(DayOfWeek.mon, MealSlot.lunch), 3);
        expect(plan.eaterCountFor(DayOfWeek.mon, MealSlot.middag), 3);
        handle.dispose();
      });

      testWidgets('everyone picked stores nobody as away and no presence '
          'selection', (tester) async {
        final handle = tester.ensureSemantics();
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        // Unchanged "Klar" saves nothing, so the whole day is what saves.
        await tapPresenceAndConfirm(
          tester,
          confirmLabel: 'Använd för hela dagen',
          uncheck: const [],
        );

        // Positive control: the save did happen, so the empty maps below are
        // the outcome and not a skipped write.
        final plan = await savedPlan();
        expect(plan.awayBySlot, isEmpty);
        expect(plan.presenceBySlot, isEmpty);
        handle.dispose();
      });
    });

    // BUT-1280 follow-up: the copy-week affordance's widget-layer wiring. The
    // VM's copyWeekToNext is unit-tested in isolation, but the dialog gate +
    // the three-way result snackbar (N copied / nothing-to-copy / failure)
    // live only in _onCopyWeek and were previously asserted only by icon
    // presence. These drive the real tap -> confirm -> snackbar path.
    group('copy-week affordance', () {
      Future<WeeklyMenuPlanViewModel> pumpOneEntryWeek(
        WidgetTester tester,
      ) async {
        final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
        final plan = _plan(
          weekStart: weekStart,
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              id: 'mon-m',
              recipeId: 'r-mon',
              title: 'Pasta',
            ),
          ],
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();
        return vm;
      }

      testWidgets('a planned dish is named once and can be activated', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpOneEntryWeek(tester);

        final dish = find.bySemanticsLabel(RegExp(r'^Visa val för'));
        expect(dish, findsOneWidget);
        expectActivatable(tester, dish);
        expectNothingAnnouncedTwice(tester, dish);
        handle.dispose();
      });

      testWidgets('a dish in selection mode says "Välj för att flytta" once, '
          'still reaches the recipe name, and exposes its selected state', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final vm = await pumpOneEntryWeek(tester);
        vm.beginSelection();
        await tester.pumpAndSettle();

        final dish = find.bySemanticsLabel(RegExp(r'^Välj för att flytta'));
        expect(dish, findsOneWidget);
        final lines = announcedLines(tester, dish);
        expect(
          lines.where((l) => l == 'Välj för att flytta'),
          hasLength(1),
          reason: '$lines',
        );
        expect(
          lines.where((l) => l.contains('Pasta')),
          hasLength(1),
          reason: 'the recipe name comes from the cell text, once: $lines',
        );
        expectNothingAnnouncedTwice(tester, dish);
        expectActivatable(tester, dish);
        expect(
          tester
              .getSemantics(dish)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          ui.Tristate.isFalse,
        );

        await tester.tap(find.text('Pasta'));
        await tester.pumpAndSettle();

        expect(
          tester
              .getSemantics(dish)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          ui.Tristate.isTrue,
        );
        handle.dispose();
      });

      /// A Monday with [titles] as övrigt dishes, on screen, and its view model.
      Future<WeeklyMenuPlanViewModel> pumpOvrigt(
        WidgetTester tester, [
        List<String> titles = const ['Smoothie', 'Fika'],
        RouteFactory? onGenerateRoute,
      ]) async {
        final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
        final plan = _plan(
          weekStart: weekStart,
          entries: [
            for (var i = 0; i < titles.length; i++)
              _entry(
                day: DayOfWeek.mon,
                slot: MealSlot.ovrigt,
                id: 'o${i + 1}',
                recipeId: 'r-o${i + 1}',
                title: titles[i],
              ),
          ],
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(
            vm: vm,
            child: const CalendarWeeklyMenuWidget(),
            onGenerateRoute: onGenerateRoute,
          ),
        );
        await tester.pumpAndSettle();
        return vm;
      }

      final draggable = find.byType(LongPressDraggable<CalendarDragPayload>);

      testWidgets('extra övrigt dishes are counted on the cell', (
        tester,
      ) async {
        await pumpOvrigt(tester);

        expect(find.text('Smoothie +1'), findsOneWidget);
      });

      testWidgets('a place with two dishes cannot be dragged', (tester) async {
        await pumpOvrigt(tester);
        // Premise: both dishes are in the one place.
        expect(find.text('Smoothie +1'), findsOneWidget);

        expect(draggable, findsNothing);
      });

      testWidgets('a lone övrigt dish has no count and can be dragged, but '
          'not while selecting', (tester) async {
        final vm = await pumpOvrigt(tester, ['Smoothie']);
        expect(find.text('Smoothie'), findsOneWidget);
        expect(find.textContaining('+'), findsNothing);
        expect(draggable, findsOneWidget);

        // Selecting turns the drag off, so it does not fight the tap.
        vm.beginSelection();
        await tester.pump();
        expect(draggable, findsNothing);
      });

      testWidgets('a tap on the övrigt cell opens its sheet', (tester) async {
        await pumpOvrigt(tester);
        // Premise: the cell shows the first dish and the other as +1.
        expect(find.textContaining('Smoothie'), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);

        await tester.tap(find.textContaining('Smoothie'));
        await tester.pumpAndSettle();

        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Fika'), findsOneWidget);
      });

      testWidgets('the övrigt sheet warns for the dish and the box the week '
          'marks, and the box opens its own actions (BUT-2761)', (
        tester,
      ) async {
        Recipe dish(String id, String title, TriState gluten) {
          final base = RecipeFactory.build(id: id, title: title);
          return Recipe(
            core: base.core.copyWith(
              tagResult: TagResult(
                tags: const {},
                allergenStatus: {'gluten': gluten},
                dietaryStatus: const {},
                coverage: 1.0,
                generatedAt: DateTime(2026),
                generatorVersion: kTagGeneratorVersion,
              ),
            ),
            type: base.type,
          );
        }

        final recipes = {
          'bun': dish('bun', 'Bulle', TriState.contains),
          'stew': dish('stew', 'Gryta', TriState.unknown),
        };
        when(() => recipeService.getRecipeById(any())).thenAnswer(
          (call) => recipes[call.positionalArguments.single],
        );
        final plan =
            _plan(
              weekStart: IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13)),
              entries: [
                _entry(
                  day: DayOfWeek.mon,
                  slot: MealSlot.ovrigt,
                  id: 'o1',
                  recipeId: 'bun',
                  title: 'Bulle',
                ),
              ],
            ).copyWith(
              lunchboxes: {
                (day: DayOfWeek.mon, slot: MealSlot.ovrigt): const Lunchbox(
                  source: LunchboxSource.prepDay,
                  recipeId: 'stew',
                ),
              },
            );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
          allergenScope: (_) async => MealAllergenScope(
            household: const UserAllergenPreferences(
              trackedAllergens: {'gluten'},
              trackedDietary: {},
            ),
          ),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Bulle').first);
        await tester.pumpAndSettle();

        final sheet = find.byType(BottomSheet);
        Finder inSheet(String text) =>
            find.descendant(of: sheet, matching: find.text(text));
        expect(
          inSheet('Innehåller något som någon hemma undviker'),
          findsOneWidget,
        );
        expect(inSheet('Ej bedömd för allergier'), findsOneWidget);

        await tester.tap(inSheet('Matlåda: Gryta'));
        await tester.pumpAndSettle();
        expect(find.text('Ändra lådan'), findsOneWidget);
      });

      testWidgets('a dish chosen in the övrigt sheet offers the dish actions, '
          'and "Visa receptet" opens it', (
        tester,
      ) async {
        when(
          () => recipeService.getRecipeById('r-o2'),
        ).thenReturn(RecipeFactory.build(id: 'r-o2', title: 'Fika'));
        RouteSettings? pushed;
        await pumpOvrigt(tester, const ['Smoothie', 'Fika'], (settings) {
          pushed = settings;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Text('RECIPE PAGE'),
          );
        });
        await tester.tap(find.textContaining('Smoothie'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fika'));
        await tester.pumpAndSettle();
        expect(find.text('Flytta'), findsOneWidget);
        expect(find.text('Ta bort'), findsOneWidget);

        await tester.tap(find.text('Visa receptet'));
        await tester.pumpAndSettle();

        expect(pushed?.name, Routes.recipeDetail);
        expect(find.text('RECIPE PAGE'), findsOneWidget);
      });

      testWidgets('two of the same recipe in övrigt: the one chosen in the '
          'sheet opens with its own alternatives (BUT-2483)', (tester) async {
        EntryVariant chose(String name) => EntryVariant(
          ingredientIndex: 0,
          lineHash: '0123456789abcdef',
          chosen: name,
        );
        final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
        final plan = _plan(
          weekStart: weekStart,
          entries: [
            for (final (id, pick) in [('o1', 'smör'), ('o2', 'margarin')])
              _entry(
                day: DayOfWeek.mon,
                slot: MealSlot.ovrigt,
                id: id,
                recipeId: 'r-kaka',
                title: 'Kaka',
              ).copyWith(variants: [chose(pick)]),
          ],
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        when(
          () => recipeService.getRecipeById('r-kaka'),
        ).thenReturn(RecipeFactory.build(id: 'r-kaka', title: 'Kaka'));
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        RouteSettings? pushed;
        await tester.pumpWidget(
          _host(
            vm: vm,
            child: const CalendarWeeklyMenuWidget(),
            onGenerateRoute: (settings) {
              pushed = settings;
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Text('RECIPE PAGE'),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kaka +1'));
        await tester.pumpAndSettle();
        final rows = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Kaka'),
        );
        expect(rows, findsNWidgets(2));

        await tester.tap(rows.at(1));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Visa receptet'));
        await tester.pumpAndSettle();

        final args = pushed?.arguments as Map<String, Object?>;
        final variants = args['weekVariants'] as List<EntryVariant>;
        expect(variants.map((v) => v.chosen), ['margarin']);
      });

      testWidgets('"Lägg till rätt" in the övrigt sheet opens the recipe '
          'picker for the place', (tester) async {
        // The picker resolves its list view model from the production locator.
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        final pickerVm = MockRecipeListViewModel()
          ..setRecipeListState(recipes: const [], isLoading: false);
        TestServiceLocator.registerMock<RecipeListViewModel>(pickerVm);
        await pumpOvrigt(tester);
        await tester.tap(find.textContaining('Smoothie'));
        await tester.pumpAndSettle();
        expect(find.byType(MenuRecipeSelectionDialog), findsNothing);

        await tester.tap(find.text('Lägg till rätt'));
        await tester.pumpAndSettle();

        expect(find.byType(MenuRecipeSelectionDialog), findsOneWidget);
        expect(find.text('Fika'), findsNothing);
      });

      testWidgets('an empty middag cell opens the wish sheet, whose search row '
          'opens the picker, and the övrigt picker has no suggestions', (
        tester,
      ) async {
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        TestServiceLocator.registerMock<RecipeListViewModel>(
          MockRecipeListViewModel()
            ..setRecipeListState(recipes: const [], isLoading: false),
        );
        await pumpOvrigt(tester);

        await tester.tap(
          find.byKey(const ValueKey('test-menu-slot-mon-middag')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('empty-cell-wish')),
          findsOneWidget,
        );
        await tester.tap(find.text('Sök bland alla recept'));
        await tester.pumpAndSettle();
        expect(find.byType(MenuRecipeSelectionDialog), findsOneWidget);
        expect(
          find.byKey(const ValueKey('menu-selector-suggest')),
          findsNothing,
        );

        await tester.tap(find.text('Avbryt'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Smoothie'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lägg till rätt'));
        await tester.pumpAndSettle();
        expect(find.byType(MenuRecipeSelectionDialog), findsOneWidget);
        expect(
          find.byKey(const ValueKey('menu-selector-suggest')),
          findsNothing,
        );
      });

      testWidgets('an empty middag cell opens a sheet, not the recipe picker', (
        tester,
      ) async {
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        TestServiceLocator.registerMock<RecipeListViewModel>(
          MockRecipeListViewModel()
            ..setRecipeListState(recipes: const [], isLoading: false),
        );
        await pumpOvrigt(tester);

        await tester.tap(
          find.byKey(const ValueKey('test-menu-slot-mon-middag')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(MenuRecipeSelectionDialog), findsNothing);
        expect(find.byType(BottomSheet), findsOneWidget);
      });

      testWidgets('the sheet for an empty lunch offers the lunchbox, which '
          'opens the lunchbox sheet; the middag sheet does not (BUT-2486)', (
        tester,
      ) async {
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        TestServiceLocator.registerMock<RecipeListViewModel>(
          MockRecipeListViewModel()
            ..setRecipeListState(recipes: const [], isLoading: false),
        );
        when(() => recipeService.recipes).thenReturn(const []);
        await pumpOvrigt(tester);

        await tester.tap(
          find.byKey(const ValueKey('test-menu-slot-mon-middag')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Matlåda från kylen eller frysen'), findsNothing);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('test-menu-slot-tue-lunch')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Matlåda från kylen eller frysen'));
        await tester.pumpAndSettle();

        expect(find.byType(MenuRecipeSelectionDialog), findsNothing);
        expect(find.byType(LunchboxSheet), findsOneWidget);
        expect(find.text('Lunch tisdag'), findsOneWidget);
      });

      /// A week whose Monday middag is "Linsgryta", plus [boxes], on screen,
      /// with every save captured into the returned list.
      Future<List<WeeklyMenuPlan>> pumpLunchWeek(
        WidgetTester tester, {
        Map<BoxSlot, Lunchbox> boxes = const {},
        bool withMiddag = true,
        String? middagImageUrl,
      }) async {
        final plan = _plan(
          weekStart: DateTime(2026, 4, 13),
          entries: [
            if (withMiddag)
              WeeklyMenuPlanEntry(
                id: 'm1',
                day: DayOfWeek.mon,
                slot: MealSlot.middag,
                recipeId: 'r-stew',
                recipeTitle: 'Linsgryta',
                recipeImageUrl: middagImageUrl,
              ),
          ],
        ).copyWith(lunchboxes: boxes);
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final saved = <WeeklyMenuPlan>[];
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((inv) async {
          saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
        });
        when(() => recipeService.recipes).thenReturn(const []);
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();
        return saved;
      }

      testWidgets('leftovers chosen through "Matlåda" are saved as Tuesday\'s '
          'box and drawn in the lunch cell (BUT-2486)', (tester) async {
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        TestServiceLocator.registerMock<RecipeListViewModel>(
          MockRecipeListViewModel()
            ..setRecipeListState(recipes: const [], isLoading: false),
        );
        final saved = await pumpLunchWeek(tester);

        await tester.tap(
          find.byKey(const ValueKey('test-menu-slot-tue-lunch')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Matlåda från kylen eller frysen'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('lunchbox-source-leftovers')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('lunchbox-save')));
        await tester.pumpAndSettle();

        final box = saved.single.lunchboxes[BoxSlots.lunch(DayOfWeek.tue)]!;
        expect(box.source, LunchboxSource.leftovers);
        expect(box.fromDay, DayOfWeek.mon);
        expect(find.byType(LunchboxSheet), findsNothing);
        // The middag and the box that follows it.
        expect(find.text('Linsgryta'), findsNWidgets(2));
      });

      testWidgets('a box\'s cell opens its sheet; "Ingen matlåda" removes it '
          'and "Ångra" puts it back (BUT-2486)', (tester) async {
        final saved = await pumpLunchWeek(
          tester,
          boxes: {
            BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.mon,
              portions: 2,
            ),
          },
        );

        await tester.tap(find.text('Linsgryta').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ändra lådan'));
        await tester.pumpAndSettle();
        expect(find.byType(LunchboxSheet), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('lunchbox-remove')));
        await tester.pumpAndSettle();

        expect(saved, hasLength(1));
        expect(saved.first.lunchboxes, isEmpty);
        expect(find.text('Linsgryta'), findsOneWidget);

        await tester.tap(find.text('Ångra'));
        await tester.pumpAndSettle();

        expect(saved, hasLength(2));
        expect(
          saved.last.lunchboxes[BoxSlots.lunch(DayOfWeek.tue)]!.portions,
          2,
        );
        expect(find.text('Linsgryta'), findsNWidgets(2));
      });

      testWidgets('"Flytta lådan" moves a box to another day, greys the days '
          'on or before its middag, and "Ångra" moves it back', (tester) async {
        final saved = await pumpLunchWeek(
          tester,
          boxes: {
            BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
              source: LunchboxSource.leftovers,
              fromDay: DayOfWeek.mon,
              portions: 2,
            ),
          },
        );

        registerFallbackValue(BoxSlots.lunch(DayOfWeek.mon));
        registerFallbackValue(_plan(weekStart: DateTime(2026, 4, 13)));
        when(
          () => service.moveBox(
            plan: any(named: 'plan'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            takingBack: any(named: 'takingBack'),
          ),
        ).thenAnswer(
          (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).withBoxMoved(
            inv.namedArguments[#from] as BoxSlot,
            inv.namedArguments[#to] as BoxSlot,
          ),
        );

        await tester.tap(find.text('Linsgryta').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Flytta lådan'));
        await tester.pumpAndSettle();

        final confirm = find.ancestor(
          of: find.text('Flytta'),
          matching: find.bySubtype<ButtonStyleButton>(),
        );
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'mån'))
              .onSelected,
          isNull,
          reason: 'the box is cooked on mån, so mån is not offered',
        );
        expect(tester.widget<ButtonStyleButton>(confirm).onPressed, isNull);

        await tester.tap(find.widgetWithText(ChoiceChip, 'ons'));
        await tester.pump();
        await tester.tap(confirm);
        await tester.pumpAndSettle();

        expect(saved, hasLength(1));
        expect(saved.last.lunchboxes.keys, [BoxSlots.lunch(DayOfWeek.wed)]);

        await tester.tap(find.text('Ångra'));
        await tester.pumpAndSettle();

        expect(saved, hasLength(2));
        expect(saved.last.lunchboxes.keys, [BoxSlots.lunch(DayOfWeek.tue)]);
      });

      testWidgets('a week holding only a box still draws the calendar, not '
          'the empty hint (BUT-2486)', (tester) async {
        await pumpLunchWeek(
          tester,
          withMiddag: false,
          boxes: {
            BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
              source: LunchboxSource.suggestion,
              recipeId: 'r-soup',
              recipeTitle: 'Soppa',
            ),
          },
        );

        expect(find.byType(CalendarWeekTable), findsOneWidget);
      });

      Future<List<({String id, String? image})>> stubReplace(
        WidgetTester tester, {
        required bool changes,
      }) async {
        final calls = <({String id, String? image})>[];
        when(
          () => service.replaceEntryRecipe(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
            recipeId: any(named: 'recipeId'),
            recipeTitle: any(named: 'recipeTitle'),
            recipeImageUrl: any(named: 'recipeImageUrl'),
          ),
        ).thenAnswer((inv) {
          final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
          calls.add((
            id: inv.namedArguments[#recipeId] as String,
            image: inv.namedArguments[#recipeImageUrl] as String?,
          ));
          if (!changes) return plan;
          return plan.copyWith(
            entries: [
              for (final e in plan.entries)
                e.id == inv.namedArguments[#entryId]
                    ? WeeklyMenuPlanEntry(
                        id: e.id,
                        day: e.day,
                        slot: e.slot,
                        recipeId: inv.namedArguments[#recipeId] as String,
                        recipeTitle: inv.namedArguments[#recipeTitle] as String,
                        recipeImageUrl:
                            inv.namedArguments[#recipeImageUrl] as String?,
                      )
                    : e,
            ],
          );
        });
        return calls;
      }

      void pickerWith(Recipe recipe) {
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        TestServiceLocator.registerMock<RecipeListViewModel>(
          MockRecipeListViewModel()
            ..setRecipeListState(recipes: [recipe], isLoading: false),
        );
      }

      Future<void> pickPastaForTheMiddag(WidgetTester tester) async {
        await tester.tap(find.text('Linsgryta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sök bland alla recept'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pasta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lägg till (1)'));
        await tester.pumpAndSettle();
      }

      testWidgets('"Byt rätt" swaps the dish of a cell for the picked one in '
          'one save, and "Ångra" swaps the very same dish back', (
        tester,
      ) async {
        pickerWith(RecipeFactory.build(id: 'pasta', title: 'Pasta'));
        final saved = await pumpLunchWeek(tester, middagImageUrl: 'stew.jpg');
        final calls = await stubReplace(tester, changes: true);

        await pickPastaForTheMiddag(tester);

        expect(saved, hasLength(1));
        expect(saved.last.entries.single.recipeId, 'pasta');
        expect(find.text('Linsgryta'), findsNothing);
        expect(find.textContaining('Linsgryta bytt mot Pasta'), findsOneWidget);

        await tester.tap(find.text('Ångra'));
        await tester.pumpAndSettle();

        expect(saved, hasLength(2));
        expect(saved.last.entries.single.recipeId, 'r-stew');
        expect(saved.last.entries.single.recipeTitle, 'Linsgryta');
        expect(calls.last, (id: 'r-stew', image: 'stew.jpg'));
      });

      testWidgets('a swap that did not happen shows no receipt and no Ångra', (
        tester,
      ) async {
        pickerWith(RecipeFactory.build(id: 'pasta', title: 'Pasta'));
        final saved = await pumpLunchWeek(tester);
        final calls = await stubReplace(tester, changes: false);

        await pickPastaForTheMiddag(tester);

        expect(calls, hasLength(1), reason: 'the swap was attempted');
        expect(saved, isEmpty);
        expect(find.textContaining('bytt mot'), findsNothing);
        expect(find.text('Ångra'), findsNothing);
      });

      testWidgets('a swapped-in dish with a tracked allergen is confirmed '
          'first, and "Avbryt" leaves the dish as it was', (tester) async {
        final base = RecipeFactory.build(id: 'bread', title: 'Surdegsbröd');
        pickerWith(
          Recipe(
            core: base.core.copyWith(
              tagResult: TagResult(
                tags: const {},
                allergenStatus: const {'gluten': TriState.contains},
                dietaryStatus: const {},
                coverage: 1.0,
                generatedAt: DateTime(2026),
              ),
            ),
            type: base.type,
          ),
        );
        final saved = await pumpLunchWeek(tester);
        final calls = await stubReplace(tester, changes: true);

        await tester.tap(find.text('Linsgryta'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sök bland alla recept'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Surdegsbröd'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lägg till (1)'));
        await tester.pumpAndSettle();

        expect(find.text('Lägg till ändå?'), findsOneWidget);

        await tester.tap(find.text('Avbryt'));
        await tester.pumpAndSettle();

        expect(calls, isEmpty);
        expect(saved, isEmpty);
        expect(find.text('Linsgryta'), findsOneWidget);
      });

      testWidgets('a dish picked for an empty cell is confirmed first when it '
          'contains a tracked allergen', (tester) async {
        prod_di.ServiceLocator.initialize(DIContainer());
        addTearDown(prod_di.ServiceLocator.reset);
        // Without a resolvable household the check falls back to the common
        // allergen floor, which includes gluten.
        final base = RecipeFactory.build(id: 'bread', title: 'Surdegsbröd');
        final bread = Recipe(
          core: base.core.copyWith(
            tagResult: TagResult(
              tags: const {},
              allergenStatus: const {'gluten': TriState.contains},
              dietaryStatus: const {},
              coverage: 1.0,
              generatedAt: DateTime(2026),
            ),
          ),
          type: base.type,
        );
        TestServiceLocator.registerMock<RecipeListViewModel>(
          MockRecipeListViewModel()
            ..setRecipeListState(recipes: [bread], isLoading: false),
        );
        await pumpOvrigt(tester);
        await tester.tap(find.textContaining('Smoothie'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lägg till rätt'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Surdegsbröd'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lägg till (1)'));
        await tester.pumpAndSettle();

        expect(find.text('Lägg till ändå?'), findsOneWidget);
        expect(
          find.textContaining('Surdegsbröd innehåller gluten'),
          findsOneWidget,
        );

        await tester.tap(find.text('Avbryt'));
        await tester.pumpAndSettle();

        verifyNever(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        );
        expect(find.text('Surdegsbröd'), findsNothing);
      });

      testWidgets('while selecting, a tap on the övrigt cell chooses every '
          'dish in it and the next tap clears them', (tester) async {
        final vm = await pumpOvrigt(tester);
        vm.beginSelection();
        await tester.pump();

        await tester.tap(find.textContaining('Smoothie'));
        await tester.pump();
        expect(vm.isSelected('o1'), isTrue);
        expect(vm.isSelected('o2'), isTrue);
        expect(find.byType(BottomSheet), findsNothing);

        await tester.tap(find.textContaining('Smoothie'));
        await tester.pump();
        expect(vm.isSelected('o1'), isFalse);
        expect(vm.isSelected('o2'), isFalse);
      });

      testWidgets('a half-chosen övrigt cell becomes fully chosen on a tap', (
        tester,
      ) async {
        final vm = await pumpOvrigt(tester);
        vm.beginSelection();
        vm.toggleSelection('o1');
        await tester.pump();
        expect(vm.isSelected('o2'), isFalse);

        await tester.tap(find.textContaining('Smoothie'));
        await tester.pump();

        expect(vm.isSelected('o1'), isTrue);
        expect(vm.isSelected('o2'), isTrue);
      });

      testWidgets('the övrigt cell names its action once and the dish once', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));
        final plan = _plan(
          weekStart: weekStart,
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.ovrigt,
              id: 'mon-o',
              recipeId: 'r-smoothie',
              title: 'Smoothie',
            ),
          ],
        );
        when(() => service.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        final vm = WeeklyMenuPlanViewModel(
          service: service,
          recipeService: recipeService,
          shoppingListGenerator: _MockMenuShoppingListGenerator(),
        );
        addTearDown(vm.dispose);
        await tester.pumpWidget(
          _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
        );
        await tester.pumpAndSettle();

        final cell = find.bySemanticsLabel(RegExp(r'^Visa övrigt på'));
        expect(cell, findsOneWidget);
        expectActivatable(tester, cell);
        final lines = announcedLines(tester, cell);
        expect(
          lines.where((l) => l.startsWith('Visa övrigt på')),
          hasLength(1),
          reason: '$lines',
        );
        expect(
          lines.where((l) => l.contains('Smoothie')),
          hasLength(1),
          reason: '$lines',
        );
        expectNothingAnnouncedTwice(tester, cell);
        handle.dispose();
      });

      final from = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

      testWidgets('tapping copy opens a confirm dialog; confirming calls '
          'service.copyWeek(from -> +7d) and shows the count snackbar', (
        tester,
      ) async {
        when(
          () => service.copyWeek(
            fromWeekStart: any(named: 'fromWeekStart'),
            toWeekStart: any(named: 'toWeekStart'),
          ),
        ).thenAnswer((_) async => 2);

        await pumpOneEntryWeek(tester);

        await tapWeekAction(tester, 'Kopiera denna vecka → nästa vecka');
        await tester.pumpAndSettle();
        // Confirm dialog header (l10n weeklyMenuCopyToNextConfirmTitle).
        expect(find.text('Kopiera veckan?'), findsOneWidget);

        // Continue (commonContinue) fires the copy.
        await tester.tap(find.text('Fortsätt'));
        await tester.pumpAndSettle();

        verify(
          () => service.copyWeek(
            fromWeekStart: from,
            toWeekStart: from.add(const Duration(days: 7)),
          ),
        ).called(1);
        // Plural-form result: 2 -> "2 recept kopierade till nästa vecka".
        expect(
          find.text('2 recept kopierade till nästa vecka'),
          findsOneWidget,
        );
      });

      testWidgets('a copy that touches nothing (count 0) shows the '
          '"already there" snackbar, not a numbered one', (tester) async {
        when(
          () => service.copyWeek(
            fromWeekStart: any(named: 'fromWeekStart'),
            toWeekStart: any(named: 'toWeekStart'),
          ),
        ).thenAnswer((_) async => 0);

        await pumpOneEntryWeek(tester);

        await tapWeekAction(tester, 'Kopiera denna vecka → nästa vecka');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fortsätt'));
        await tester.pumpAndSettle();

        // =0 plural branch — distinct copy from the numbered success.
        expect(
          find.text('Inget kopierades – allt finns redan nästa vecka'),
          findsOneWidget,
        );
      });

      testWidgets(
        'a failed copy (service throws) shows the error snackbar and no '
        'success copy',
        (tester) async {
          when(
            () => service.copyWeek(
              fromWeekStart: any(named: 'fromWeekStart'),
              toWeekStart: any(named: 'toWeekStart'),
            ),
          ).thenThrow(StateError('copy failed'));

          await pumpOneEntryWeek(tester);

          await tapWeekAction(tester, 'Kopiera denna vecka → nästa vecka');
          await tester.pumpAndSettle();
          await tester.tap(find.text('Fortsätt'));
          await tester.pumpAndSettle();

          // errorPrefix + snackbar both surface this copy.
          expect(find.text('Kunde inte kopiera veckan'), findsWidgets);
          expect(
            find.textContaining('kopierade till nästa vecka'),
            findsNothing,
          );
        },
      );

      testWidgets(
        'cancelling the confirm dialog never calls service.copyWeek',
        (tester) async {
          await pumpOneEntryWeek(tester);

          await tapWeekAction(tester, 'Kopiera denna vecka → nästa vecka');
          await tester.pumpAndSettle();
          expect(find.text('Kopiera veckan?'), findsOneWidget);

          // Cancel (commonCancel) — dialog closes, no copy fires.
          await tester.tap(find.text('Avbryt'));
          await tester.pumpAndSettle();

          expect(find.text('Kopiera veckan?'), findsNothing);
          verifyNever(
            () => service.copyWeek(
              fromWeekStart: any(named: 'fromWeekStart'),
              toWeekStart: any(named: 'toWeekStart'),
            ),
          );
        },
      );
    });
  });

  // -------- Golden -------------------------------------------------------
  //
  // Populated week.
  //
  // This golden cannot run through `butleryGolden`: the helper builds its own
  // `MaterialApp` and this widget needs a `ChangeNotifierProvider` in scope.
  // It therefore borrows the helper's two halves by hand (BUT-1978) —
  // `installGoldenImageErrorFilter` for the comparison, `goldensCompareHere`
  // for the platform pin. Neither is optional: without the filter every pixel
  // difference passed, and without the pin the cross-OS lanes go red because
  // the committed PNGs are not portable.
  //
  // Update with `flutter test --update-goldens test/widget/menu` on the pinned
  // platform.
  group('CalendarWeeklyMenuWidget golden', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    testWidgets('populated week matches golden', (tester) async {
      // Surface + DPR are pinned so the render is stable within one platform.
      // It does NOT make the bytes portable — BUT-1931 measured 7 of 8 goldens
      // differing on ubuntu and 6 of 7 on macOS — which is what the `skip:`
      // below is for.
      final previousSize = tester.view.physicalSize;
      final previousRatio = tester.view.devicePixelRatio;
      // 1150, not 900: at 900 the capture clips the seventh day.
      tester.view.physicalSize = const Size(375, 1150);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.physicalSize = previousSize;
        tester.view.devicePixelRatio = previousRatio;
      });

      final service = _MockWeeklyMenuPlanService();
      final recipeService = _MockUnifiedRecipeService();
      when(
        () => recipeService.stateStream,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((_) async {});

      // Use a week in the past so the "today" badge doesn't render (the
      // badge path uses DateTime.now() and would make the golden
      // timestamp-sensitive).
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2024, 1, 8));
      final populated = _plan(
        weekStart: weekStart,
        entries: [
          _entry(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            id: 'e-mon',
            title: 'Köttbullar',
          ),
          _entry(
            day: DayOfWeek.tue,
            slot: MealSlot.lunch,
            id: 'e-tue',
            title: 'Sallad',
          ),
          _entry(
            day: DayOfWeek.wed,
            slot: MealSlot.ovrigt,
            id: 'e-wed',
            title: 'Kanelbullar',
          ),
        ],
      );
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: populated, readFailed: false),
      );

      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipeService,
        shoppingListGenerator: _MockMenuShoppingListGenerator(),
      );
      // Pre-load the plan so the widget mounts with state already resident.
      await vm.loadWeek(weekStart);
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        _host(vm: vm, child: const CalendarWeeklyMenuWidget()),
      );
      await tester.pumpAndSettle();

      // Drops failed image loads only. Everything else — including the
      // mismatch `matchesGoldenFile` reports by THROWING inside
      // `binding.runAsync` — reaches the binding and fails the test.
      final previousOnError = installGoldenImageErrorFilter();
      addTearDown(() => FlutterError.onError = previousOnError);

      await expectLater(
        find.byType(CalendarWeeklyMenuWidget),
        matchesGoldenFile('goldens/calendar_weekly_menu_populated.png'),
      );
    }, skip: !goldensCompareHere);
  });
}
