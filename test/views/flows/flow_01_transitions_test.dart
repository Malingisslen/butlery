/// P8-U03 · flow 01, the week menu transitions that only the view decides
/// and that had no test
///
/// - TR::FLOW::01::tom-vecka::generera: an empty week, Generera, and the
///   week is planned in the same view.
/// - TR::FLOW::01::vecka-med-rätter::generera: a week with dishes asks
///   "Skriv över" BEFORE anything is computed.
/// - TR::FLOW::01::resultat::placera-i-veckan (Malin 2026-11-26): a
///   suggestion always goes into the saved week, from either tab; only one
///   that could not be placed (stopped offline) waits in Lista with the two
///   ways to place it.
/// - TR::FLOW::01::placering::kvitto-7-s-andra (D-04): after the automatic
///   placement a 7 s receipt; its way back is Ångra, which takes the whole
///   placement back (Ändra efter förslaget = A, Malin 2026-12-07).
/// - TR::FLOW::01::vecka-sparad-av-annan::konfliktsnackbar (D-04, BUT-2215):
///   the week was saved on another device first; the 30 s notice with
///   "Behåll min".
///
/// The negative D-03 and D-04 assertions live here too: no long-wait state
/// and no "Fortsätt i bakgrunden" however long the planning takes, and no
/// 30 s undo on the result.
///
/// "Jag placerar själv" (Placera själv = A, Malin 2026-12-07) has no page:
/// the suggestion goes into the tray above the calendar.
///
/// The real VeckomenyView runs (veckomeny_flow_harness.dart), under a fixed
/// Monday so the whole week lies ahead.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/core/utils/snackbar_utils.dart' show InkSnackBarAction;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/common/brand/butlery_cloche_lift.dart';
import 'package:butlery/widgets/menu/veckomeny_cloche_reveal.dart';
import 'package:butlery/widgets/menu/calendar/calendar_header.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/tray_place_sheet.dart';
import 'package:butlery/widgets/menu/veckomeny_generating_week.dart';

import '../../infrastructure/di/test_service_locator.dart';
import 'veckomeny_flow_harness.dart';

final _sv = AppLocalizationsSv();
final _cart = find.byKey(const ValueKey('veckomeny-cart'));

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.menu.next = {
      'Middag': [flowDinner(1), flowDinner(2), flowDinner(3)],
    };
  });

  tearDown(() => h.tearDown());

  Future<void> runOnMonday(Future<void> Function() body) =>
      withClock(Clock.fixed(flowMonday), body);

  group('TR::FLOW::01::tom-vecka::generera', () {
    testWidgets('an empty week: Generera plans the week in the same view, '
        'without asking first', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        h.menu.hold = Completer<void>();

        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text(_sv.weeklyMenuOverwriteConfirm), findsNothing);
        expect(find.byType(VeckomenyGeneratingWeek), findsOneWidget);
        expect(find.text(_sv.weekMenuPlanningTitle), findsWidgets);
        expect(h.menu.generations, 1);

        h.menu.hold!.complete();
        await tester.pumpAndSettle();

        expect(find.byType(VeckomenyGeneratingWeek), findsNothing);
        // The suggestion goes into the saved week at once, and the calendar
        // that draws it is the tab the view lands in.
        expect(h.repository.saves, hasLength(1));
        expect(find.text('Middag 1'), findsOneWidget);
      });
    });

    testWidgets('a planned week is shown behind the lifted cloche, which '
        'leaves again', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        h.menu.hold = Completer<void>();
        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(VeckomenyClocheReveal), findsNothing);

        h.menu.hold!.complete();
        await tester.pump();
        await tester.pump();
        expect(find.byType(VeckomenyClocheReveal), findsOneWidget);

        await tester.pump(ButleryClocheLift.duration);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(VeckomenyClocheReveal.hold);
        await tester.pump();
        expect(find.byType(VeckomenyClocheReveal), findsNothing);
        expect(find.text('Middag 1'), findsOneWidget);
      });
    });

    testWidgets('a planning that matched nothing lifts no cloche', (
      tester,
    ) async {
      await runOnMonday(() async {
        await h.pump(tester);
        h.menu.next = const {};

        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();

        expect(find.byType(VeckomenyClocheReveal), findsNothing);
      });
    });
  });

  group('TR::FLOW::01::vecka-med-rätter::generera', () {
    testWidgets('a partly filled week is filled without asking: what stood '
        'stays, the receipt has Ångra', (tester) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);

        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();

        expect(find.text(_sv.weeklyMenuOverwriteConfirm), findsNothing);
        expect(h.menu.generations, 1);
        final saved = h.repository.saves.single.entries;
        expect(saved.map((e) => e.recipeId).toSet(), {
          'saved-recipe-0',
          'saved-recipe-1',
          'dinner-1',
          'dinner-2',
          'dinner-3',
        });
        expect(find.text(_sv.menuFillRestAdded(3)), findsOneWidget);
        expect(find.text('Ångra'), findsOneWidget);
      });
    });
  });

  group('TR::FLOW::01::genererar::offline', () {
    // veckomeny_view_flow01_test.dart pins the button while offline; this is
    // the connection going away WHILE the week is planned
    // ("avbrutet + banner, tidigare vecka orörd";
    // veckomeny_view.dart:186-199).
    testWidgets('the connection goes during the planning: nothing is placed, '
        'the saved week stays, and the view says it stopped', (tester) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);
        h.menu.hold = Completer<void>();

        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(VeckomenyGeneratingWeek), findsOneWidget);

        h.connectivity.set(online: false);
        h.menu.hold!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(h.repository.saves, isEmpty, reason: 'the saved week is kept');
        expect(
          find.textContaining(_sv.menuGenerateOfflineStopped),
          findsOneWidget,
        );
        // The suggestion waits in Lista, where it can be placed later.
        expect(find.text('Middag 1'), findsOneWidget);
        expect(find.textContaining('Ingen anslutning'), findsWidgets);
      });
    });

    testWidgets('a suggestion stopped offline in Lista over an empty week '
        'offers placing, never the list; after placing, Till inköpslista '
        'appears', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();
        h.menu.hold = Completer<void>();

        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        h.connectivity.set(online: false);
        h.menu.hold!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(h.repository.saves, isEmpty);
        expect(find.text('Middag 1'), findsOneWidget);
        expect(find.text(_sv.menuPlaceAutoButton), findsOneWidget);
        expect(find.text(_sv.menuPlaceManualButton), findsOneWidget);
        // The cart sits beside the placement buttons, but the week is empty:
        // it only leads to the Inköp tab and starts no list.
        expect(_cart, findsOneWidget);
        mainTabSwitchRequest.value = -1;
        await tester.tap(_cart);
        await tester.pump();
        expect(mainTabSwitchRequest.value, LayoutScaffolds.shoppingTab);
        expect(find.text(_sv.menuShoppingListGenerationEmpty), findsNothing);

        h.connectivity.set(online: true);
        await tester.pump();
        await tester.tap(find.text(_sv.menuPlaceAutoButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(h.repository.saves, hasLength(1));
        expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
        expect(_cart, findsOneWidget);
      });
    });
  });

  group('TR::FLOW::01::genererar::offline over en vecka med rätter', () {
    testWidgets('a suggestion stopped offline over a week with dishes waits '
        'in Lista with the placement choice, and placing it lands in '
        'Kalender with Till inköpslista', (tester) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();
        h.menu.hold = Completer<void>();

        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        h.connectivity.set(online: false);
        h.menu.hold!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(h.repository.saves, isEmpty);
        expect(find.text('Middag 1'), findsOneWidget);
        expect(find.text(_sv.menuPlaceAutoButton), findsOneWidget);
        expect(find.text(_sv.menuPlaceManualButton), findsOneWidget);
        // The cart is there too: the list comes from the saved week, not
        // from the unplaced suggestion shown above it.
        expect(_cart, findsOneWidget);

        h.connectivity.set(online: true);
        await tester.pump();
        await tester.tap(find.text(_sv.menuPlaceAutoButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        // The suggestion was made to fill the rest, so placing it asks
        // nothing and leaves what stood.
        expect(find.text(_sv.weeklyMenuOverwriteConfirm), findsNothing);
        expect(h.repository.saves, hasLength(1));
        expect(h.repository.saves.single.entries, hasLength(5));
        expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
        expect(_cart, findsOneWidget);
        expect(find.text('Middag 1'), findsOneWidget);
      });
    });
  });

  group('TR::FLOW::01::resultat::placera-i-veckan', () {
    // Replaces D-04's "the result is not in the week; it offers two ways":
    // since Malin 2026-11-26 the suggestion always goes into the week and the
    // list always comes from the saved week.
    testWidgets('generating from Lista over an empty week places the week, '
        'lands in Kalender and offers Till inköpslista', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();

        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();

        expect(h.repository.saves, hasLength(1));
        final placed = h.repository.saves.single.entries;
        expect(placed.map((e) => e.recipeId).toSet(), {
          'dinner-1',
          'dinner-2',
          'dinner-3',
        });
        expect(find.text(_sv.menuAutoPlacedToast(3)), findsOneWidget);
        expect(_cart, findsOneWidget);
        expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
        // The receipt's way back is Ångra (Malin 2026-12-07).
        expect(find.text(_sv.commonUndo), findsOneWidget);
        // Kalender is the tab it lands in: the dishes are drawn there.
        expect(find.text('Middag 1'), findsOneWidget);
        final persisted = await tester.runAsync(
          () => PersistenceService().getVeckomenyViewMode(),
        );
        expect(
          persisted,
          'lista',
          reason:
              'only the tap on the Lista tab is remembered; the switch back '
              'to Kalender after placing is automatic',
        );
      });
    });

    testWidgets('generating from Lista over a partly filled week fills the '
        'rest without asking', (tester) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();

        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();

        expect(find.text(_sv.weeklyMenuOverwriteConfirm), findsNothing);
        expect(h.menu.generations, 1);
        expect(h.repository.saves.single.entries, hasLength(5));
      });
    });
  });

  group('a placed suggestion stays placed when Lista is shown again', () {
    testWidgets('after Generera placed it, the Lista tab offers Till '
        'inköpslista and no placement choice', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();
        expect(h.repository.saves, hasLength(1), reason: 'premise: placed');

        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();

        expect(find.text('Middag 1'), findsOneWidget, reason: 'Lista shows it');
        expect(_cart, findsOneWidget);
        expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
        expect(find.text(_sv.menuPlaceManualButton), findsNothing);
      });
    });

    testWidgets('Jag placerar själv puts the dishes in the tray above the '
        'calendar and lights their free places; a tap on a lit place puts '
        'the dish picked there, and Lista then offers no placement choice', (
      tester,
    ) async {
      await runOnMonday(() async {
        TestServiceLocator.registerMock<WeekWishes>(
          WeekWishes(
            currentUserId: () => flowUserId,
            loadLexicon: () => const CodeLexiconProvider().load(),
          ),
        );
        await const WeekWishStore().write(flowUserId, flowMonday, [
          'vegetariskt',
        ], now: flowMonday);
        await h.pump(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();
        h.menu.hold = Completer<void>();
        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        h.connectivity.set(online: false);
        h.menu.hold!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        h.connectivity.set(online: true);
        // The "stopped" notice stays up and would cover the calendar.
        ScaffoldMessenger.of(
          tester.element(find.byType(Scaffold).first),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        expect(find.text(_sv.menuPlaceManualButton), findsOneWidget);

        await tester.tap(find.text(_sv.menuPlaceManualButton));
        await tester.pumpAndSettle();

        // No page of its own: the tray sits above the calendar, and nothing
        // is written to the week yet.
        expect(find.byType(OverflowTray), findsOneWidget);
        for (final id in ['dinner-1', 'dinner-2', 'dinner-3']) {
          expect(find.byKey(OverflowTray.chipKey(id)), findsOneWidget);
        }
        expect(
          find.textContaining(_sv.weeklyMenuPlaceSelfHint),
          findsOneWidget,
        );
        expect(h.repository.saves, isEmpty);
        // The week's later swaps follow this wish too (BUT-2628).
        expect(await const WeekWishStore().read(flowUserId, flowMonday), [
          'vegetariskt',
          'tre middagar',
        ]);

        CalendarEmptyCell cell(String day, String slot) =>
            tester.widget<CalendarEmptyCell>(
              find.ancestor(
                of: find.byKey(ValueKey('test-menu-slot-$day-$slot')),
                matching: find.byType(CalendarEmptyCell),
              ),
            );
        expect(cell('tue', 'middag').lit, isTrue);
        expect(cell('tue', 'lunch').lit, isFalse, reason: 'no lunch in it');

        final tuesday = find.byKey(const ValueKey('test-menu-slot-tue-middag'));
        await tester.ensureVisible(tuesday);
        await tester.pumpAndSettle();
        await tester.tap(tuesday);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(TrayPlaceSheet.dishKey('dinner-2')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        final saved = h.repository.saves.single.entries.single;
        expect(saved.recipeId, 'dinner-2');
        expect((saved.day, saved.slot), (DayOfWeek.tue, MealSlot.middag));
        expect(find.byKey(OverflowTray.chipKey('dinner-2')), findsNothing);
        expect(find.byKey(OverflowTray.chipKey('dinner-1')), findsOneWidget);

        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();

        expect(find.text(_sv.menuPlaceAutoButton), findsNothing);
        expect(find.text(_sv.menuPlaceManualButton), findsNothing);
      });
    });
  });

  group('a placed suggestion stops counting as placed once its dishes '
      'change', () {
    setUp(() {
      when(
        () => TestServiceLocator.get<SocialMenuOperations>()
            .getMenusSharedWithMe(),
      ).thenAnswer((_) async => <Map<String, dynamic>>[]);
      when(
        () => TestServiceLocator.get<SocialMenuOperations>().getOwnMenuShares(),
      ).thenAnswer((_) async => <String, Set<String>>{});
    });

    Future<void> seedSavedMenu() =>
        TestServiceLocator.get<FirestoreRepository>()
            .collection(FirestoreCollections.menus)
            .add({
              ...SharedMenu(
                id: '',
                sharedByUserId: 'test-user-123',
                sharedByDisplayName: 'Test User',
                menuTitle: 'Sparad annan meny',
                menuSnapshot: {
                  'Middag': [flowDinner(4), flowDinner(5)],
                },
              ).toFirestore(),
              'sharedToUserIds': <String>[],
            });

    Future<void> placeAndOpenLista(WidgetTester tester) async {
      await h.pump(tester);
      await h.generate(tester, 'tre middagar');
      await tester.pumpAndSettle();
      expect(h.repository.saves, hasLength(1), reason: 'premise: placed');
      expect(_cart, findsOneWidget);
    }

    void expectPlacementChoiceOnly() {
      expect(find.text(_sv.menuPlaceAutoButton), findsOneWidget);
      expect(find.text(_sv.menuPlaceManualButton), findsOneWidget);
      expect(_cart, findsOneWidget);
    }

    testWidgets('a saved menu with other dishes loaded over a placed one is '
        'a new suggestion: Lista offers the placement choice', (tester) async {
      await runOnMonday(() async {
        await tester.runAsync(seedSavedMenu);
        await placeAndOpenLista(tester);

        // The saved-menu sheet's own load call.
        final vm = Provider.of<MenuViewModel>(
          tester.element(find.byType(TextField).first),
          listen: false,
        );
        await tester.runAsync(vm.refreshSavedMenus);
        final key = vm.savedMenus.single.key;
        expect(await tester.runAsync(() => vm.loadSavedMenu(key)), isTrue);
        await tester.pumpAndSettle();
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();

        expect(find.text('Middag 4'), findsOneWidget);
        expectPlacementChoiceOnly();
      });
    });

    testWidgets('opening a saved week from the prompt screen lands in Lista '
        'with the placement choice', (tester) async {
      await runOnMonday(() async {
        await tester.runAsync(seedSavedMenu);
        await h.pump(tester);
        await tester.pumpAndSettle();

        await tester.tap(find.text(_sv.menuSavedWeeksRow));
        await tester.pumpAndSettle();
        // The sheet reads the saved menus through the fake store.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sparad annan meny'));
        await tester.pumpAndSettle();

        expect(find.text('Middag 4'), findsOneWidget, reason: 'drawn in Lista');
        expectPlacementChoiceOnly();
      });
    });

    testWidgets('swapping one dish of a placed suggestion makes it unplaced '
        'again', (tester) async {
      await runOnMonday(() async {
        await placeAndOpenLista(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();
        expect(_cart, findsOneWidget);

        await tester.tap(find.byIcon(ButleryIcons.swapHorizontal).first);
        await tester.pumpAndSettle();

        expectPlacementChoiceOnly();
      });
    });

    testWidgets('regenerating a section of a placed suggestion makes it '
        'unplaced again', (tester) async {
      await runOnMonday(() async {
        await placeAndOpenLista(tester);
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();
        h.menu.next = {
          'Middag': [flowDinner(4), flowDinner(5), flowDinner(6)],
        };

        await tester.tap(find.byIcon(ButleryIcons.refreshCw).first);
        await tester.pumpAndSettle();

        expect(find.text('Middag 4'), findsOneWidget);
        expectPlacementChoiceOnly();
      });
    });
  });

  group('TR::FLOW::01::placering::kvitto-7-s-andra', () {
    testWidgets('the automatic placement shows a receipt with Ångra, and '
        'Ångra takes the whole placement back', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text(_sv.menuAutoPlacedToast(3)), findsOneWidget);
        expect(find.text(_sv.commonUndo), findsOneWidget);
        expect(find.text('Ändra'), findsNothing);
        expect(h.repository.saves.single.entries, hasLength(3));

        await tester.tap(find.text(_sv.commonUndo));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        // The week as it was before the suggestion: empty, in one save.
        expect(h.repository.saves, hasLength(2));
        expect(h.repository.saves.last.entries, isEmpty);
        expect(find.text('Middag 1'), findsNothing);
      });
    });

    testWidgets('the receipt leaves by itself after 7 s', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text(_sv.menuAutoPlacedToast(3)), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        expect(find.text(_sv.menuAutoPlacedToast(3)), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.text(_sv.menuAutoPlacedToast(3)), findsNothing);
        // D-04: no 30 s undo on the result; its Ångra leaves with it.
        expect(find.text('Ångra'), findsNothing);
      });
    });
  });

  group('TR::FLOW::01::vecka-sparad-av-annan::konfliktsnackbar', () {
    testWidgets('a week saved on another device shows the conflict snackbar '
        'and Behåll min keeps mine', (tester) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);
        await tester.pumpAndSettle();

        // The other device saves the same week after this one read it.
        final id = h.repository.plans.keys.single;
        final read = h.repository.plans[id]!;
        final other = read
            .copyWith(
              entries: [
                ...read.entries,
                WeeklyMenuPlanEntry.create(
                  day: DayOfWeek.sun,
                  slot: MealSlot.middag,
                  recipeId: 'other-device',
                  recipeTitle: 'Från den andra enheten',
                ),
              ],
            )
            .nextRevision();
        h.repository.plans[id] = other;

        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 500));

        expect(h.repository.saves, isEmpty, reason: 'the server kept its week');
        expect(h.repository.plans[id], same(other));
        expect(find.text(_sv.conflictWeekSavedElsewhere), findsOneWidget);
        expect(
          find.widgetWithText(InkSnackBarAction, _sv.conflictWeekKeepMine),
          findsOneWidget,
        );

        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text(_sv.conflictWeekKeepMine));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final kept = h.repository.plans[id]!;
        expect(h.repository.saves, [kept]);
        expect(kept.baseRevId, other.revId);
        expect(kept.revId, isNot(other.revId));
        expect(kept.createdAt, other.createdAt);
        expect(kept.entries.map((e) => e.recipeId).toSet(), {
          'saved-recipe-0',
          'saved-recipe-1',
          'dinner-1',
          'dinner-2',
          'dinner-3',
        });
      });
    });

    testWidgets('a recipe deleted on this device while the week is open '
        'leaves the next edit without a conflict snackbar', (tester) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);
        await tester.pumpAndSettle();
        final id = h.repository.plans.keys.single;

        // Deleting a recipe scrubs it from every week through the service
        // (personal_recipe_crud.dart), a new revision of this week.
        expect(
          await h.planService.removeRecipeFromAllPlans('saved-recipe-0'),
          1,
        );
        await tester.pumpAndSettle();
        final scrubbed = h.repository.plans[id]!;

        await h.generate(tester, 'tre middagar');
        await tester.pumpAndSettle();

        expect(find.text(_sv.conflictWeekSavedElsewhere), findsNothing);
        final saved = h.repository.saves.single;
        expect(saved.baseRevId, scrubbed.revId);
        expect(
          saved.entries.map((e) => e.recipeId),
          isNot(contains('saved-recipe-0')),
        );
      });
    });
  });

  // BUT-2157: Avbryt keeps the earlier
  // suggestion and never writes the week. No REQUIRED transition names it,
  // so it carries no census id.
  group('BUT-2157 Avbryt planeringen', () {
    testWidgets('cancelling in the calendar leaves the saved week, brings the '
        'earlier suggestion back and hands focus to the prompt', (
      tester,
    ) async {
      await runOnMonday(() async {
        h.seedWeek(2);
        await h.pump(tester);
        await tester.pumpAndSettle();
        final id = h.repository.plans.keys.single;
        final saved = h.repository.plans[id]!;

        // An earlier suggestion that was not placed: the connection went
        // while it was planned, so it waits in Lista.
        h.menu.hold = Completer<void>();
        await h.generate(tester, 'tre middagar');
        await tester.pump(const Duration(milliseconds: 400));
        h.connectivity.set(online: false);
        h.menu.hold!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('Middag 1'), findsOneWidget);
        expect(h.repository.saves, isEmpty);
        h.connectivity.set(online: true);
        await tester.pump();

        // A new planning from the calendar, cancelled mid-way.
        await tester.tap(find.text(_sv.weeklyMenuToggleCalendar));
        await tester.pumpAndSettle();
        h.menu
          ..next = {
            'Middag': [flowDinner(4), flowDinner(5)],
          }
          ..hold = Completer<void>();
        await h.generate(tester, 'två andra middagar');
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(VeckomenyGeneratingWeek), findsOneWidget);
        expect(find.text(_sv.weekMenuPlanningCancelNote), findsOneWidget);

        await tester.tap(find.text(_sv.weekMenuPlanningCancel));
        await tester.pump();
        await tester.pump();
        expect(find.byType(VeckomenyGeneratingWeek), findsNothing);
        final prompt = tester.widget<TextField>(find.byType(TextField).first);
        expect(prompt.focusNode?.hasFocus, isTrue);

        // The computation lands after the cancel and is dropped.
        h.menu.hold!.complete();
        await tester.pumpAndSettle();

        expect(h.repository.saves, isEmpty, reason: 'the week is not written');
        expect(h.repository.plans[id], same(saved));
        expect(find.text(_sv.menuAutoPlacedToast(3)), findsNothing);

        // The focus on the prompt opens the wish box, with the wish to edit;
        // Avbryt closes it again before the tabs are reachable.
        expect(
          find.byKey(const ValueKey('veckomeny-wish-scrim')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('veckomeny-wish-cancel')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_sv.weeklyMenuToggleList));
        await tester.pumpAndSettle();
        expect(find.text('Middag 1'), findsOneWidget);
        expect(find.text('Middag 4'), findsNothing);
      });
    });
  });

  group('no long wait and no background choice', () {
    testWidgets('a planning that takes 40 s stays the same state in the same '
        'view, with no "Fortsätt i bakgrunden"', (tester) async {
      await runOnMonday(() async {
        await h.pump(tester);
        h.menu.hold = Completer<void>();
        await h.generate(tester, 'tre middagar');

        // 11 s, 31 s and 40 s into the planning.
        for (final step in [11, 20, 9]) {
          await tester.pump(Duration(seconds: step));
          expect(find.byType(VeckomenyGeneratingWeek), findsOneWidget);
          expect(find.textContaining('bakgrund'), findsNothing);
          expect(find.byType(Dialog), findsNothing);
        }
        h.menu.hold!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Middag 1'), findsOneWidget);
      });
    });
  });
}
