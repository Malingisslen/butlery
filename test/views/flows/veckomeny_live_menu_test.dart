/// BUT-1499: a shared menu opens live on the weekly-menu screen. The prompt
/// and the "clear" action are gone (a new generation would overwrite
/// everyone's menu), the conflict banner is mounted on the menu's id, and the
/// swap controls follow the viewer's role.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/core/router/app_router.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/realtime/menu_ballot.dart';
import 'package:butlery/models/realtime/realtime_menu.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu_voting_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/realtime/realtime_menu_service.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/realtime_menu_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_body.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_save_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/menu/menu_placement_footer.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/menu/week_trip_tabs.dart';
import 'package:butlery/widgets/realtime/conflict_banner.dart';

import '../../infrastructure/di/test_service_locator.dart';
import 'veckomeny_flow_harness.dart';

class _MockSync extends Mock implements RealtimeSyncService {}

class _MockMenuService extends Mock implements RealtimeMenuService {}

class _MockVotingService extends Mock implements MenuVotingService {}

class _FakeLiveMenu extends Fake implements RealtimeMenu {
  @override
  List<String> get participantIds => const ['me'];
}

class _FakeRealtimeVm extends ChangeNotifier
    with Fake
    implements RealtimeMenuViewModel {
  RealtimeMenu? menu;
  Map<String, List<Recipe>> snapshot = {};
  bool editable = true;

  @override
  RealtimeMenu? get currentMenu => menu;

  @override
  Map<String, List<Recipe>> get menuWithOptimisticChanges => snapshot;

  @override
  bool get canEdit => menu != null && editable;

  @override
  Future<void> startWatching(String menuId) async {}

  @override
  Future<void> stopWatching() async {}

  void deliver(Map<String, List<Recipe>> next, {bool canEdit = true}) {
    menu = _FakeLiveMenu();
    snapshot = next;
    editable = canEdit;
    notifyListeners();
  }
}

void main() {
  late VeckomenyFlowHarness h;
  late _FakeRealtimeVm realtime;
  late StreamController<ConflictEvent> conflicts;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    realtime = _FakeRealtimeVm();
    conflicts = StreamController<ConflictEvent>.broadcast();
    final sync = _MockSync();
    when(() => sync.conflictStream).thenAnswer((_) => conflicts.stream);
    GetIt.instance.registerSingleton<RealtimeSyncService>(sync);
    TestServiceLocator.registerSingleton<RealtimeMenuService>(
      _MockMenuService(),
    );
    TestServiceLocator.registerFactory<RealtimeMenuViewModel>(() => realtime);
    final voting = _MockVotingService();
    when(
      () => voting.watchBallots(any()),
    ).thenAnswer((_) => const Stream<List<MenuBallot>>.empty());
    TestServiceLocator.registerSingleton<MenuVotingService>(voting);
  });

  tearDown(() async {
    await conflicts.close();
    await h.tearDown();
  });

  Future<void> openLive(WidgetTester tester) async {
    await h.pump(tester, home: const VeckomenyView(realtimeMenuId: 'm1'));
    realtime.deliver({
      'Middag': [flowDinner(1)],
    });
    await tester.pumpAndSettle();
  }

  bool tapEnabled(WidgetTester tester, IconData icon) {
    final inkWell = tester.widget<InkWell>(
      find
          .ancestor(of: find.byIcon(icon), matching: find.byType(InkWell))
          .first,
    );
    return inkWell.onTap != null;
  }

  testWidgets('shows the live menu without the prompt, and with the banner '
      'on the menu id', (tester) async {
    await openLive(tester);

    expect(find.text('Middag 1'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(
      find.byKey(const ValueKey('test-veckomeny-generate')),
      findsNothing,
    );
    expect(
      tester.widget<ConflictBanner>(find.byType(ConflictBanner)).filterDocId,
      'm1',
    );
  });

  testWidgets('a live menu shows no Lista/Kalender toggle', (tester) async {
    await openLive(tester);

    expect(find.text('Middag 1'), findsOneWidget);
    expect(find.byType(VeckomenyViewModeToggle), findsNothing);
  });

  // Hushållet del 5b: the trip tabs belong to the person's own and the
  // household week, never a live menu.
  testWidgets('a live menu mounts no trip tabs', (tester) async {
    await openLive(tester);

    expect(find.text('Middag 1'), findsOneWidget);
    expect(find.byType(WeekTripTabs), findsNothing);
  });

  testWidgets('a personal menu shows the Lista/Kalender toggle', (
    tester,
  ) async {
    await h.pump(tester, home: const VeckomenyView());
    await tester.pumpAndSettle();

    expect(find.byType(VeckomenyViewModeToggle), findsOneWidget);
  });

  testWidgets('offers no "clear" in the root bar menu', (tester) async {
    await openLive(tester);

    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Dela veckan'), findsOneWidget);
    expect(find.text('Rensa veckan'), findsNothing);
    expect(find.text('Förkasta förslaget'), findsNothing);
  });

  testWidgets('a live menu offers no "Fasta dagar" and no saved-week '
      'actions in the root bar menu', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openLive(tester));

    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Fasta dagar'), findsNothing);
    expect(find.text('Mallar och sparade menyer'), findsNothing);
    expect(find.text('Spara veckan som mall'), findsNothing);
  });

  testWidgets('offers no calendar placement for the live menu', (
    tester,
  ) async {
    await openLive(tester);

    expect(find.byType(MenuPlacementChoiceFooter), findsNothing);
  });

  testWidgets('a stored Kalender preference still opens the live menu in '
      'Lista, shopping from the live menu', (tester) async {
    SharedPreferences.setMockInitialValues({
      'veckomeny_view_mode_v2': 'kalender',
    });
    await openLive(tester);

    expect(find.text('Middag 1'), findsOneWidget);
    expect(find.byIcon(ButleryIcons.shoppingCart), findsOneWidget);
  });

  testWidgets('a viewer can neither swap, regenerate nor start a vote, an '
      'editor can', (tester) async {
    await openLive(tester);
    expect(tapEnabled(tester, ButleryIcons.swapHorizontal), isTrue);
    expect(tapEnabled(tester, ButleryIcons.refreshCw), isTrue);
    expect(tapEnabled(tester, ButleryIcons.vote), isTrue);

    realtime.deliver({
      'Middag': [flowDinner(1)],
    }, canEdit: false);
    await tester.pumpAndSettle();

    expect(tapEnabled(tester, ButleryIcons.swapHorizontal), isFalse);
    expect(tapEnabled(tester, ButleryIcons.refreshCw), isFalse);
    expect(tapEnabled(tester, ButleryIcons.vote), isFalse);
  });

  testWidgets('a shared menu opens in Lista even with Kalender stored', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'veckomeny_view_mode_v2': 'kalender',
    });
    final shared = SharedMenu(
      id: 'menu-1',
      sharedByUserId: 'u1',
      sharedByDisplayName: 'Anna',
      menuTitle: 'Veckomeny',
      menuSnapshot: {
        'Middag': [flowDinner(1)],
      },
    );
    await h.pump(tester, home: VeckomenyView(sharedMenu: shared));
    await tester.pumpAndSettle();

    expect(find.text('Middag 1'), findsOneWidget);
    expect(
      await PersistenceService().getVeckomenyViewMode(),
      'kalender',
      reason: 'opening in Lista is not a choice and is not remembered',
    );
  });

  testWidgets('a shared menu offers the placement choice, and the cart beside '
      'it stands for the own week, not the shared menu', (tester) async {
    h.seedWeek(2);
    final shared = SharedMenu(
      id: 'menu-1',
      sharedByUserId: 'u1',
      sharedByDisplayName: 'Anna',
      menuTitle: 'Veckomeny',
      menuSnapshot: {
        'Middag': [flowDinner(1)],
      },
    );
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester, home: VeckomenyView(sharedMenu: shared));
      await tester.pumpAndSettle();
    });

    expect(find.text('Middag 1'), findsOneWidget);
    expect(find.text('Placera automatiskt i kalendern'), findsOneWidget);
    expect(find.text('Jag placerar själv'), findsOneWidget);
    final cart = find.byKey(const ValueKey('veckomeny-cart'));
    expect(cart, findsOneWidget);
    expect(tester.widget<ButleryCartFab>(cart).mark, CartMark.plus);
  });

  group('the tab the personal week opens in', () {
    testWidgets('is Kalender when nothing is stored, and Kalender is the '
        'first tab', (tester) async {
      await h.pump(tester, home: const VeckomenyView());
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsWidgets);
      final toggle = tester.widget<VeckomenyViewModeToggle>(
        find.byType(VeckomenyViewModeToggle),
      );
      expect(toggle.mode, VeckomenyViewMode.kalender);
      expect(
        tester.getTopLeft(find.text('Kalender')).dx,
        lessThan(tester.getTopLeft(find.text('Lista')).dx),
      );
    });

    testWidgets('is Kalender with the old key set to lista, and the old key '
        'is removed', (tester) async {
      SharedPreferences.setMockInitialValues({'veckomeny_view_mode': 'lista'});
      h.seedWeek(2);
      await withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester, home: const VeckomenyView());
        await tester.pumpAndSettle();
      });

      expect(find.text('Sparad 0'), findsOneWidget, reason: 'the calendar');
      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      expect(prefs!.containsKey('veckomeny_view_mode'), isFalse);
      expect(prefs.containsKey('veckomeny_view_mode_v2'), isFalse);
    });

    testWidgets('a tap on a tab is remembered under the new key', (
      tester,
    ) async {
      await h.pump(tester, home: const VeckomenyView());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lista'));
      await tester.pumpAndSettle();

      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      expect(prefs!.getString('veckomeny_view_mode_v2'), 'lista');
    });

    testWidgets('a stored Lista choice opens Lista', (tester) async {
      SharedPreferences.setMockInitialValues({
        'veckomeny_view_mode_v2': 'lista',
      });
      h.seedWeek(2);
      await withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester, home: const VeckomenyView());
        await tester.pumpAndSettle();
      });

      expect(find.byType(CalendarWeekTable), findsNothing);
      expect(find.textContaining('Middag 2'), findsOneWidget);
    });

    testWidgets('an automatic switch to Lista (nothing matched) is not '
        'remembered', (tester) async {
      await withClock(Clock.fixed(flowMonday), () async {
        h.menu.next = const {};
        await h.pump(tester, home: const VeckomenyView());
        await tester.pumpAndSettle();

        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();

        expect(find.textContaining('matchar'), findsWidgets);
        expect(await PersistenceService().getVeckomenyViewMode(), isNull);
      });
    });
  });

  testWidgets('a personal menu still has the prompt and no banner', (
    tester,
  ) async {
    await h.pump(tester, home: const VeckomenyView());
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsWidgets);
    expect(find.byType(ConflictBanner), findsNothing);
  });

  Future<void> openRootMenuOnMonday(WidgetTester tester) =>
      withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester, home: const VeckomenyView());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
        await tester.pumpAndSettle();
      });

  Future<void> openOnMonday(WidgetTester tester) =>
      withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester, home: const VeckomenyView());
        await tester.pumpAndSettle();
      });

  testWidgets('the root bar menu of a personal week has "Fasta dagar" and no '
      'load or save-template choices (BUT-2529)', (tester) async {
    h.seedWeek(2);
    await openRootMenuOnMonday(tester);

    expect(find.text('Fasta dagar'), findsOneWidget);
    expect(find.text('Mallar och sparade menyer'), findsNothing);
    expect(find.text('Spara veckan som mall'), findsNothing);
  });

  testWidgets('a personal week with dishes has "Spara veckan" in the root bar '
      'menu, not under the calendar (BUT-2522)', (tester) async {
    h.seedWeek(2);
    await openOnMonday(tester);
    expect(find.text('Spara veckan'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Spara veckan'), findsOneWidget);
  });

  testWidgets('an empty personal week shows no "Spara veckan" (BUT-2522)', (
    tester,
  ) async {
    await openOnMonday(tester);
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Spara veckan'), findsNothing);
  });

  testWidgets('a live menu shows no "Spara veckan" (BUT-2522)', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openLive(tester));
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Spara veckan'), findsNothing);
  });

  testWidgets('a personal week with dishes offers "Dela som bild" and opens '
      'the sheet without a read', (tester) async {
    h.seedWeek(2);
    await openOnMonday(tester);
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Dela som bild'), findsOneWidget);
    expect(find.text('Till familjechatten eller för utskrift'), findsOneWidget);
    expect(find.text('Med vänner i Butlery'), findsNothing);

    final fetchesBefore = h.repository.fetches;
    await tester.tap(find.text('Dela som bild'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Bilden öppnas i telefonens delningsmeny. Den är alltid ljus, så den '
        'går att skriva ut.',
      ),
      findsOneWidget,
    );
    expect(h.repository.fetches, fetchesBefore);
  });

  testWidgets('an empty personal week offers no "Dela som bild"', (
    tester,
  ) async {
    await openOnMonday(tester);
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
    expect(find.text('Dela som bild'), findsNothing);
  });

  testWidgets('a live menu offers no "Dela som bild"', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openLive(tester));
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
    expect(find.text('Dela som bild'), findsNothing);
  });

  Future<void> openGeneratedPersonalWeek(WidgetTester tester) =>
      withClock(Clock.fixed(flowMonday), () async {
        h.menu.next = {
          'Middag': [flowDinner(1)],
        };
        await h.pump(tester, home: const VeckomenyView());
        await tester.pumpAndSettle();
        await h.generate(tester, '1 middag');
        await tester.pumpAndSettle();
      });

  Future<void> openRootMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
  }

  testWidgets('"Fasta dagar" in the root bar menu opens the rules view', (
    tester,
  ) async {
    h.seedWeek(2);
    await openRootMenuOnMonday(tester);

    await tester.tap(find.text('Fasta dagar'));
    await tester.pumpAndSettle();

    expect(find.byType(RecurringDayRulesView), findsOneWidget);
  });

  testWidgets('"Dela veckan" opens the save dialog and keeps the menu', (
    tester,
  ) async {
    await openGeneratedPersonalWeek(tester);
    await openRootMenu(tester);

    await tester.tap(find.text('Dela veckan'));
    await tester.pumpAndSettle();

    expect(find.byType(SaveMenuDialog), findsOneWidget);
    final vm = Provider.of<MenuViewModel>(
      tester.element(find.byType(VeckomenyBody)),
      listen: false,
    );
    expect(vm.hasMenu, isTrue);
    final shared = tester
        .widget<SaveMenuDialog>(find.byType(SaveMenuDialog))
        .weekEntries;
    expect(shared, hasLength(1));
    expect(shared.single.day, DayOfWeek.mon);
    expect(shared.single.slot, MealSlot.middag);
    expect(shared.single.recipeId, 'dinner-1');
  });

  testWidgets('"Dela veckan" on a menu that is not the placed one carries no '
      'days, though it shares a dish with the own week', (tester) async {
    await openGeneratedPersonalWeek(tester);
    final vm = Provider.of<MenuViewModel>(
      tester.element(find.byType(VeckomenyBody)),
      listen: false,
    );
    vm.loadFromSharedMenu(
      SharedMenu(
        id: 'menu-1',
        sharedByUserId: 'u1',
        sharedByDisplayName: 'Anna',
        menuTitle: 'Veckomeny',
        menuSnapshot: {
          'Middag': [flowDinner(1), flowDinner(2)],
        },
      ),
    );
    await tester.pumpAndSettle();
    await openRootMenu(tester);

    await tester.tap(find.text('Dela veckan'));
    await tester.pumpAndSettle();

    // Premise: the shared dish is also in the own week.
    expect(
      vm.menu.values.expand((d) => d).map((r) => r.id),
      contains('dinner-1'),
    );
    expect(find.byType(SaveMenuDialog), findsOneWidget);
    expect(
      tester.widget<SaveMenuDialog>(find.byType(SaveMenuDialog)).weekEntries,
      isEmpty,
    );
  });

  testWidgets('"Dela veckan" on a live menu carries no days, though the own '
      'week has dishes', (tester) async {
    h.seedWeek(2);
    await withClock(Clock.fixed(flowMonday), () => openLive(tester));
    await openRootMenu(tester);

    await tester.tap(find.text('Dela veckan'));
    await tester.pumpAndSettle();

    expect(find.byType(SaveMenuDialog), findsOneWidget);
    expect(
      tester.widget<SaveMenuDialog>(find.byType(SaveMenuDialog)).weekEntries,
      isEmpty,
    );
  });

  testWidgets(
    '"Förkasta förslaget" empties the menu and opens no save dialog',
    (
      tester,
    ) async {
      await openGeneratedPersonalWeek(tester);
      final vm = Provider.of<MenuViewModel>(
        tester.element(find.byType(VeckomenyBody)),
        listen: false,
      );
      expect(vm.hasMenu, isTrue);
      await openRootMenu(tester);

      await tester.tap(find.text('Förkasta förslaget'));
      await tester.pumpAndSettle();

      expect(vm.hasMenu, isFalse);
      expect(find.byType(SaveMenuDialog), findsNothing);
    },
  );

  testWidgets('"Spara veckan" hides while the calendar is selecting', (
    tester,
  ) async {
    h.seedWeek(2);
    await openOnMonday(tester);
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
    expect(find.text('Spara veckan'), findsOneWidget);
    await tester.tapAt(const Offset(5, 450));
    await tester.pumpAndSettle();

    Provider.of<WeeklyMenuPlanViewModel>(
      tester.element(find.byType(VeckomenyBody)),
      listen: false,
    ).beginSelection();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();

    expect(find.text('Spara veckan'), findsNothing);
  });

  test('the router reads the menu id from the route arguments', () {
    expect(AppRouter.liveMenuIdFrom({'menuId': 'm1'}), 'm1');
    expect(AppRouter.liveMenuIdFrom(<String, dynamic>{}), isNull);
    expect(AppRouter.liveMenuIdFrom({'menuId': 7}), isNull);
    expect(AppRouter.liveMenuIdFrom({'menuId': ''}), isNull);
    expect(AppRouter.liveMenuIdFrom(null), isNull);
    expect(AppRouter.liveMenuIdFrom('m1'), isNull);
  });
}
