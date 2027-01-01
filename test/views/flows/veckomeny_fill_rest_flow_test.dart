/// BUT-2530: Fyll i resten av veckan and Börja planera om, through the real
/// week menu view (veckomeny_flow_harness.dart), on a fixed Monday.
///
/// What is proved: the main button follows the week on screen; neither
/// action asks anything first; each has a receipt with Ångra that puts the
/// week back exactly, and Ångra does nothing once the week has changed.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/menu/week_edit/week_edit_composer.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_body.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu_service.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/week_wish_fixtures.dart';
import 'veckomeny_flow_harness.dart';

final _sv = AppLocalizationsSv();
const _generateKey = ValueKey('test-veckomeny-generate');
const _replanKey = ValueKey('veckomeny-replan');
final _cart = find.byKey(const ValueKey('veckomeny-cart'));
final _undo = find.text('Ångra');

ParsedMenuRequest _vegetarianDinners(int count) => ParsedMenuRequest(
  slotRequests: [
    SlotRequest(
      mealType: 'middag',
      subRequests: [
        RecipeConstraint(count: count, dietaryFree: const {'vegetarisk'}),
      ],
    ),
  ],
  globalAllergenAvoid: const {},
  globalDietaryRequire: const {},
  dayPins: const [],
  trace: const ExtractionTrace(),
  rawPrompt: '$count vegetariska middagar',
);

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

  String weekId() => IsoWeekUtils.weekIdFor(
    flowUserId,
    IsoWeekUtils.weekStartOf(flowMonday),
  );

  Set<String> savedIds() =>
      h.repository.plans[weekId()]!.entries.map((e) => e.recipeId).toSet();

  WeeklyMenuPlanViewModel planVm(WidgetTester tester) =>
      Provider.of<WeeklyMenuPlanViewModel>(
        tester.element(find.byType(VeckomenyBody)),
        listen: false,
      );

  Future<void> open(WidgetTester tester) async {
    await h.pump(tester);
    await tester.pumpAndSettle();
  }

  Future<void> tapMain(WidgetTester tester) async {
    await tester.tap(h.generateButton);
    await tester.pumpAndSettle();
  }

  Future<void> tapUndo(WidgetTester tester) async {
    await tester.tap(_undo);
    await tester.pumpAndSettle();
  }

  Future<void> markWeekOnList() async {
    final shopping = MockUnifiedShoppingService();
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    final list = UnifiedShoppingList(
      name: 'Veckan',
      ownerId: flowUserId,
      ownerDisplayName: 'Test',
      generatedForWeek: IsoWeekUtils.weekKeyOf(flowMonday),
    );
    shopping.setShoppingState(lists: [list], personalLists: [list]);
  }

  group('a generation that fails after an earlier suggestion (BUT-2741)', () {
    testWidgetsOnMonday(
      'puts no earlier dish in the week and shows the error',
      (
        tester,
      ) async {
        h.seedWeek(3);
        await open(tester);
        await tapMain(tester);
        await tapUndo(tester);
        expect(savedIds(), hasLength(3), reason: 'premise');
        final saves = h.repository.saves.length;

        final gate = h.menu.hold = Completer<void>();
        await tester.tap(h.generateButton);
        await tester.pump();
        gate.completeError(StateError('generation'));
        await tester.pumpAndSettle();

        expect(h.menu.generations, 2, reason: 'premise');
        expect(savedIds(), hasLength(3));
        expect(h.repository.saves, hasLength(saves));
        expect(find.text(_sv.menuFillRestAdded(3)), findsNothing);
        expect(
          Provider.of<MenuViewModel>(
            tester.element(find.byType(VeckomenyBody)),
            listen: false,
          ).hasError,
          isTrue,
        );
        expect(find.text(_sv.menuGenerateError), findsOneWidget);
      },
    );
  });

  group('Fyll i resten av veckan', () {
    testWidgetsOnMonday('fills the open days, keeps what stood, and Ångra '
        'gives back exactly the week before', (tester) async {
      h.seedWeek(3);
      await open(tester);
      final before = h.repository.plans[weekId()]!;
      expect(find.text(_sv.menuFillRestButton), findsOneWidget);

      await tapMain(tester);

      expect(find.text(_sv.weeklyMenuOverwriteConfirm), findsNothing);
      expect(h.menu.generations, 1);
      expect(savedIds(), {
        'saved-recipe-0',
        'saved-recipe-1',
        'saved-recipe-2',
        'dinner-1',
        'dinner-2',
        'dinner-3',
      });
      expect(find.text(_sv.menuFillRestAdded(3)), findsOneWidget);
      expect(planVm(tester).hasOverflow, isFalse);

      await tapUndo(tester);

      final after = h.repository.plans[weekId()]!;
      expect(after.entries.map((e) => e.id), before.entries.map((e) => e.id));
      expect(h.repository.saves, hasLength(2), reason: 'one per action');
    });

    testWidgetsOnMonday('a recipe list too short for the open days says how '
        'many were found', (tester) async {
      h.seedWeek(3);
      h.menu.next = {
        'Middag': [flowDinner(1)],
      };
      await open(tester);

      await tapMain(tester);

      expect(find.text(_sv.menuFillRestAdded(1)), findsOneWidget);
    });

    testWidgetsOnMonday('finding fewer dishes than the open meals says how '
        'many fit and that what stood stays', (tester) async {
      h.seedWeek(3);
      h.menu.parsed = const ParsedMenuRequest(
        slotRequests: [
          SlotRequest(
            mealType: 'middag',
            subRequests: [RecipeConstraint(count: 4)],
          ),
        ],
        globalAllergenAvoid: {},
        globalDietaryRequire: {},
        dayPins: [],
        trace: ExtractionTrace(),
        rawPrompt: '4 middagar',
      );
      h.menu.next = {
        'Middag': [flowDinner(1), flowDinner(2)],
      };
      await open(tester);

      await tapMain(tester);

      expect(find.text(_sv.menuFillRestShort(2)), findsOneWidget);
      expect(find.text(_sv.menuFillRestAdded(2)), findsNothing);
    });

    testWidgetsOnMonday('the receipt says what kept the other dishes out, '
        'when that is all there was', (tester) async {
      h.seedWeek(3);
      h.menu.parsed = _vegetarianDinners(4);
      h.menu.next = {
        'Middag': [flowDinner(1), flowDinner(2)],
      };
      await open(tester);

      await tapMain(tester);

      expect(
        find.text(
          '${_sv.menuFillRestShort(2)} '
          'Varför inte fler? 4 följer inte önskemålet.',
        ),
        findsOneWidget,
      );
    });

    testWidgetsOnMonday('the wish left in the field after a suggestion fills '
        'the rest again, and is not read as several changes', (tester) async {
      h.seedWeek(3);
      h.menu.next = {
        'Middag': [flowDinner(1)],
      };
      await open(tester);
      await tester.enterText(
        find.byType(TextField).first,
        'vegetariskt utan nötter under 30 minuter',
      );
      await tester.pumpAndSettle();
      await tapMain(tester);
      await tester.tap(find.text(_sv.weekEditFillRestInstead));
      await tester.pumpAndSettle();
      expect(h.menu.generations, 1);

      await tapMain(tester);

      expect(find.text(_sv.weekEditOneAtATime), findsNothing);
      expect(h.menu.generations, 2);
    });

    testWidgetsOnMonday('hands the open dinner days, the anchor day and the '
        'dishes already in the week to the generator, with the default wish '
        'for an empty field', (tester) async {
      h.seedWeek(3);
      await open(tester);

      await tapMain(tester);

      final scope = h.menu.lastScope!;
      expect(scope.dinnerDays, {
        DateTime.thursday,
        DateTime.friday,
        DateTime.saturday,
        DateTime.sunday,
      });
      expect(scope.fromWeekday, DateTime.monday);
      expect(scope.excludeRecipeIds, {
        'saved-recipe-0',
        'saved-recipe-1',
        'saved-recipe-2',
      });
      expect(h.menu.lastInput, '4 middagar');
    });

    testWidgetsOnMonday('a typed wish is sent as typed', (tester) async {
      h.seedWeek(3);
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '2 vegetariska');
      await tester.pumpAndSettle();

      await tapMain(tester);

      expect(h.menu.lastInput, '2 vegetariska');
    });

    testWidgetsOnMonday('a typed change is read as a change, not sent as a '
        'wish (V-136)', (tester) async {
      h.seedWeek(3);
      await open(tester);
      await tester.enterText(find.byType(TextField).first, 'ta bort tisdag');
      await tester.pumpAndSettle();

      await tapMain(tester);

      expect(find.textContaining('Tar bort Tisdag'), findsOneWidget);
      expect(h.menu.lastInput, isNull, reason: 'nothing was generated');
      expect(
        find.byKey(const ValueKey('week-edit-replan-instead')),
        findsOneWidget,
      );
    });

    testWidgetsOnMonday('"Fyll i resten med texten i stället" sends the typed '
        'change as a wish (V-136)', (tester) async {
      h.seedWeek(3);
      await open(tester);
      await tester.enterText(find.byType(TextField).first, 'ta bort tisdag');
      await tester.pumpAndSettle();
      await tapMain(tester);
      expect(h.menu.generations, 0);

      await tester.tap(find.text(_sv.weekEditFillRestInstead));
      await tester.pumpAndSettle();

      expect(h.menu.generations, 1);
      expect(h.menu.lastInput, 'ta bort tisdag');
      expect(
        savedIds().intersection({
          'saved-recipe-0',
          'saved-recipe-1',
          'saved-recipe-2',
        }),
        {'saved-recipe-0', 'saved-recipe-1', 'saved-recipe-2'},
        reason: 'the rest is filled in, the dishes already there stay',
      );
    });

    testWidgetsOnMonday('the fast chip asks for the open dinners, not the '
        'days left', (tester) async {
      h.seedWeek(3);
      await open(tester);
      await h.openWish(tester);

      await h.tapChip(tester, find.text('Snabb vecka'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField).first);
      expect(field.controller!.text, '4 middagar snabba');
    });

    testWidgetsOnMonday('a ready-made wish is not read as a change (V-136)', (
      tester,
    ) async {
      h.seedWeek(3);
      await open(tester);
      await h.openWish(tester);
      await h.tapChip(tester, find.text('Snabb vecka'));
      await tester.pumpAndSettle();

      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();

      expect(h.menu.generations, 1);
      expect(h.menu.lastInput, '4 middagar snabba');
    });

    testWidgetsOnMonday('an empty week still gets Föreslå veckomeny', (
      tester,
    ) async {
      await open(tester);

      expect(find.text(_sv.menuGenerate), findsOneWidget);
      expect(find.byKey(_replanKey), findsNothing);
    });
  });

  group('a full week', () {
    testWidgetsOnMonday('the opened box reads typed text as a change, and a '
        'sentence that is no change still gets its card (V-136)', (
      tester,
    ) async {
      h.seedWeek(7);
      await open(tester);
      await h.openWish(tester);
      await tester.enterText(
        find.byType(TextField).first,
        'gör det lite godare',
      );
      await tester.pumpAndSettle();
      expect(find.text(_sv.weekEditSeeChange), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('test-veckomeny-wish-generate')),
          matching: find.text(_sv.menuReplanButton),
        ),
        findsNothing,
      );

      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();

      expect(find.text(_sv.weekEditNotUnderstood), findsOneWidget);
      expect(h.menu.generations, 0, reason: 'the week is not planned again');
      expect(savedIds(), {for (var i = 0; i < 7; i++) 'saved-recipe-$i'});
    });

    testWidgetsOnMonday('the wish the week was planned from is no change on '
        'a full week, and a new text is', (tester) async {
      h.menu.next = {
        'Middag': [for (var i = 1; i <= 7; i++) flowDinner(i)],
      };
      await open(tester);
      await h.openWish(tester);
      final field = find.byType(TextField).first;
      await tester.enterText(field, 'ta bort tisdag');
      await tester.pumpAndSettle();
      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();
      expect(h.menu.generations, 1);

      await h.openWish(tester);
      final button = find.byKey(const ValueKey('test-veckomeny-wish-generate'));
      expect(
        find.descendant(of: button, matching: find.text(_sv.menuReplanButton)),
        findsOneWidget,
      );

      await tester.enterText(field, 'ta bort onsdag');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: button, matching: find.text(_sv.weekEditSeeChange)),
        findsOneWidget,
      );
    });

    testWidgetsOnMonday('"Planera om hela veckan i stället" plans the week '
        'again with the typed text as its wish (V-136)', (tester) async {
      h.seedWeek(7);
      await open(tester);
      await h.openWish(tester);
      await tester.enterText(find.byType(TextField).first, 'ta bort fredag');
      await tester.pumpAndSettle();
      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();
      expect(h.menu.generations, 0);

      await tester.tap(find.text(_sv.weekEditReplanInstead));
      await tester.pumpAndSettle();

      expect(h.menu.generations, 1);
      expect(h.menu.lastInput, 'ta bort fredag');
      expect(
        savedIds().where((id) => id.startsWith('saved-')),
        isEmpty,
        reason: 'the whole week is planned again',
      );
    });

    testWidgetsOnMonday('has no main button but Börja planera om, with a '
        '48 dp target', (tester) async {
      h.seedWeek(7);
      await open(tester);

      expect(find.byKey(_generateKey), findsNothing);
      expect(_cart, findsOneWidget);
      expect(find.text(_sv.menuReplanButton), findsOneWidget);
      expect(find.text('FÄRDIGA ÖNSKEMÅL'), findsNothing);
      expect(find.text('Snabb vecka'), findsNothing);
      expect(
        tester.getSize(find.byKey(_replanKey)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('Börja planera om', () {
    testWidgetsOnMonday('replaces the dishes without asking and Ångra puts '
        'them back', (tester) async {
      h.seedWeek(7);
      await open(tester);

      // The "Vad vill du ändra?" field above the calendar pushes the button
      // below the fold of the test screen.
      await tester.ensureVisible(find.byKey(_replanKey));
      await tester.tap(find.byKey(_replanKey));
      await tester.pumpAndSettle();

      expect(find.text(_sv.weeklyMenuOverwriteConfirm), findsNothing);
      expect(
        savedIds().intersection({'dinner-1', 'dinner-2', 'dinner-3'}),
        hasLength(3),
      );
      expect(savedIds().where((id) => id.startsWith('saved-')), isEmpty);
      expect(find.text(_sv.menuReplanDoneKeptPast(3)), findsOneWidget);

      await tapUndo(tester);

      expect(savedIds(), {for (var i = 0; i < 7; i++) 'saved-recipe-$i'});
    });

    testWidgetsOnMonday('a short new week says what kept the other dishes '
        'out', (tester) async {
      h.seedWeek(7);
      h.menu.parsed = _vegetarianDinners(7);
      await open(tester);
      await tester.ensureVisible(find.byKey(_replanKey));
      await tester.tap(find.byKey(_replanKey));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '${_sv.menuReplanDoneKeptPast(3)} '
          'Varför inte fler? 3 följer inte önskemålet.',
        ),
        findsOneWidget,
      );
    });

    testWidgetsOnMonday('Ångra after an edit of the week touches nothing and '
        'says why', (tester) async {
      h.seedWeek(3);
      await open(tester);
      await tapMain(tester);
      final saves = h.repository.saves.length;

      final vm = planVm(tester);
      expect(await vm.removeEntry(vm.plan!.entries.first.id), isTrue);
      await tester.pumpAndSettle();
      final saved = h.repository.saves.length;
      expect(saved, greaterThan(saves));

      expect(_undo, findsOneWidget, reason: 'the receipt is still up');
      await tapUndo(tester);

      expect(h.repository.saves, hasLength(saved), reason: 'nothing saved');
      expect(find.text(_sv.menuUndoWeekChanged), findsOneWidget);
    });
  });

  group('the change card under the wish field', () {
    testWidgetsOnMonday('is mounted over a partly filled Kalender week, and '
        'gone in Lista and while the wish box is open', (tester) async {
      h.seedWeek(3);
      await open(tester);
      final composer = find.byType(WeekEditComposer);
      expect(composer, findsOneWidget, reason: 'Kalender, week partly filled');

      await tester.tap(find.text('Lista'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<WeekEditComposer>(composer).asList,
        isTrue,
        reason: 'Lista',
      );

      await tester.tap(find.text('Kalender'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<WeekEditComposer>(composer).asList,
        isFalse,
        reason: 'back in Kalender',
      );

      await h.openWish(tester);
      expect(
        tester.widget<WeekEditComposer>(composer).hidden,
        isTrue,
        reason: 'the wish box is open',
      );
    });
  });

  group('the cart', () {
    testWidgetsOnMonday('keeps its plus before and after Ångra', (
      tester,
    ) async {
      h.seedWeek(3);
      await open(tester);
      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.plus);

      await tapMain(tester);
      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.plus);
      await tapUndo(tester);

      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.plus);
    });

    testWidgetsOnMonday('keeps its check before and after Ångra', (
      tester,
    ) async {
      h.seedWeek(3);
      await markWeekOnList();
      await open(tester);
      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.check);

      await tapMain(tester);
      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.check);
      await tapUndo(tester);

      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.check);
    });
  });

  // BUT-2628: what was asked for when the suggestion landed stays with the
  // week, for the dishes offered later.
  group('the week keeps its wish', () {
    Future<List<String>> wished() =>
        const WeekWishStore().read(flowUserId, flowMonday);

    Future<void> register(List<String> before) async {
      TestServiceLocator.registerMock<WeekWishes>(
        WeekWishes(
          currentUserId: () => flowUserId,
          loadLexicon: () => const CodeLexiconProvider().load(),
        ),
      );
      await const WeekWishStore().write(
        flowUserId,
        flowMonday,
        before,
        now: flowMonday,
      );
    }

    testWidgetsOnMonday('Fyll i resten adds the typed wish, and Ångra takes '
        'it back', (tester) async {
      h.seedWeek(3);
      await register(['vegetariskt']);
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '4 vegetariska');
      await tester.pumpAndSettle();

      await tapMain(tester);

      expect(await wished(), ['vegetariskt', '4 vegetariska']);

      await tapUndo(tester);

      expect(await wished(), ['vegetariskt']);
    });

    for (final (typed, admitted) in const [
      ('', ['safe']),
      ('4 middagar', ['meat', 'safe']),
    ]) {
      testWidgetsOnMonday('Fyll i resten with "$typed" draws from what the '
          'week was asked to be', (tester) async {
        h.seedWeek(3);
        await register(['vegetariskt', 'utan nötter']);
        await open(tester);
        if (typed.isNotEmpty) {
          await tester.enterText(find.byType(TextField).first, typed);
          await tester.pumpAndSettle();
        }

        await tapMain(tester);

        final pool = h.menu.lastScope!.poolOf([
          cashewWok(),
          meatDish(),
          safeVeg(),
        ]);
        expect([for (final r in pool) r.id], admitted);
        expect(
          h.menu.lastScope!.wishDiets,
          typed.isEmpty ? {'vegetarisk'} : isEmpty,
          reason: 'what is typed wins over the diet of the week',
        );
        expect(await wished(), [
          'vegetariskt',
          'utan nötter',
          if (typed.isNotEmpty) typed,
        ], reason: 'an empty field is no wish to remember');
      });
    }

    // BUT-2768
    testWidgetsOnMonday('a fixed day without a dish that keeps the diet says '
        'so', (tester) async {
      const rules = [
        RecurringDayRule(
          day: DayOfWeek.fri,
          meal: MealSlot.middag,
          text: 'Tacos',
        ),
      ];
      await h.tearDown();
      h = VeckomenyFlowHarness();
      await h.setUp(
        rules: rules,
        library: [
          wishRecipe('taco', tags: {'taco'}, vegetarian: TriState.contains),
          for (var i = 0; i < 6; i++) safeVeg('veg$i'),
        ],
      );
      TestServiceLocator.registerMock<MenuService>(
        MenuService(
          lexiconProvider: const CodeLexiconProvider(),
          recurringRules: () => rules,
        ),
      );
      h.seedWeek(3);
      await register(['vegetariskt']);
      await open(tester);

      await tapMain(tester);
      // The receipt goes first.
      final notice = find.text(
        'Fast fredag middag blev inte av: Tacos. '
        'Vi hittade inget vegetariskt recept som passar.',
      );
      for (var i = 0; i < 30 && notice.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(notice, findsOneWidget);
      expect(find.text(_sv.recurringRuleShow), findsOneWidget);
      expect(savedIds(), isNot(contains('taco')));
      expect(
        h.repository.plans[weekId()]!.entries.map((e) => e.day),
        contains(DayOfWeek.fri),
        reason: 'the day gets another dish that keeps the diet',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgetsOnMonday('a refused save puts the earlier wish back', (
      tester,
    ) async {
      h.seedWeek(3);
      await register(['vegetariskt']);
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '4 vegetariska');
      await tester.pumpAndSettle();
      h.repository.saveError = StateError('refused');

      await tapMain(tester);

      expect(h.menu.generations, 1, reason: 'premise: a suggestion was made');
      expect(h.repository.saves, isEmpty, reason: 'premise: refused');
      expect(await wished(), ['vegetariskt']);
    });

    testWidgetsOnMonday('planning the week again replaces the wish, and Ångra '
        'brings the old one back', (tester) async {
      h.seedWeek(7);
      await register(['vegetariskt']);
      await open(tester);
      await h.openWish(tester);
      await tester.enterText(find.byType(TextField).first, 'utan nötter');
      await tester.pumpAndSettle();
      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_sv.weekEditReplanInstead));
      await tester.pumpAndSettle();

      expect(h.menu.lastInput, 'utan nötter');
      expect(await wished(), ['utan nötter']);

      await tapUndo(tester);

      // "utan nötter" was recorded when it was typed, before the replan, so
      // Ångra of the replan leaves it.
      expect(await wished(), ['vegetariskt', 'utan nötter']);
    });
  });
}
