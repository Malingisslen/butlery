/// The week menu in Kalender: "Till inköpslista" is the way from a planned
/// week to the shopping list, and the prompt is a single field until there is
/// text to generate from (approved picture 21-veckomeny-v2-1).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/menu/shopping_merge_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import 'veckomeny_flow_harness.dart';

class _Pantry extends Mock implements PantryService {
  @override
  Stream<List<PantryItem>> watchAll(String userId) =>
      Stream.value(const <PantryItem>[]);
}

final _sv = AppLocalizationsSv();
final _cart = find.byKey(const ValueKey('veckomeny-cart'));
const generateKey = ValueKey('test-veckomeny-generate');
const wishKey = ValueKey('test-veckomeny-wish-generate');

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    TestServiceLocator.registerMock<PantryService>(_Pantry());
  });

  tearDown(() => h.tearDown());

  Future<void> openOnMonday(WidgetTester tester) =>
      withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester);
        await tester.pumpAndSettle();
      });

  // The saved dishes name recipes the generator cannot resolve, so the flow
  // ends in its "nothing to generate" notice: what this pins is that the
  // calendar's button starts the flow, not the sheet's own content.
  testWidgetsOnMonday(
    'a planned week offers Till inköpslista, and it starts the '
    'shopping flow',
    (tester) async {
      h.seedWeek(3);
      await openOnMonday(tester);

      expect(_cart, findsOneWidget);
      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.plus);

      await tester.tap(_cart);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(_sv.menuShoppingListGenerationEmpty), findsOneWidget);
    },
  );

  /// Three dinners the library has, none of them with anybody home.
  void seedNobodyHomeWeek() {
    final weekStart = IsoWeekUtils.weekStartOf(flowMonday);
    final days = DayOfWeek.values.take(3).toList();
    final plan = WeeklyMenuPlan(
      id: IsoWeekUtils.weekIdFor(flowUserId, weekStart),
      userId: flowUserId,
      weekStartDate: weekStart,
      entries: [
        for (var i = 0; i < days.length; i++)
          WeeklyMenuPlanEntry(
            id: 'saved-$i',
            day: days[i],
            slot: MealSlot.middag,
            recipeId: 'dinner-${i + 1}',
            recipeTitle: 'Middag ${i + 1}',
          ),
      ],
      presenceBySlot: {
        for (final day in days) day: {MealSlot.middag: const []},
      },
      createdAt: flowMonday,
      updatedAt: flowMonday,
    );
    h.repository.plans[plan.id] = plan;
  }

  void registerLists(List<UnifiedShoppingList> lists) {
    TestServiceLocator.registerMock<UnifiedShoppingService>(
      MockUnifiedShoppingService()
        ..setShoppingState(lists: lists, personalLists: lists),
    );
  }

  Future<void> pressCart(WidgetTester tester) async {
    await tester.tap(_cart);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgetsOnMonday(
    'a week nobody is home for, with no list, says so and opens no sheet',
    (tester) async {
      registerLists(const []);
      seedNobodyHomeWeek();
      await openOnMonday(tester);

      await pressCart(tester);

      expect(find.text(_sv.menuShoppingNobodyHome), findsOneWidget);
      expect(find.text(_sv.menuShoppingListGenerationEmpty), findsNothing);
      expect(find.byType(ShoppingMergeSheet), findsNothing);
    },
  );

  testWidgetsOnMonday(
    'a week nobody is home for opens the merge sheet when the list holds '
    'its rows, so they can be taken off',
    (tester) async {
      registerLists([
        UnifiedShoppingList(
          name: 'Veckans inköp',
          ownerId: flowUserId,
          ownerDisplayName: 'Test',
          generatedForWeek: IsoWeekUtils.weekKeyOf(flowMonday),
          items: [
            UnifiedShoppingItem(
              id: 'from-week',
              name: 'gul lök',
              amount: 3,
              generatedFrom: 'plan',
            ),
          ],
          menuItemIds: const ['from-week'],
        ),
      ]);
      seedNobodyHomeWeek();
      await openOnMonday(tester);

      await pressCart(tester);

      expect(find.byType(ShoppingMergeSheet), findsOneWidget);
      expect(find.text(_sv.shoppingMergeUpdate), findsOneWidget);
      expect(find.text(_sv.menuShoppingNobodyHome), findsNothing);
    },
  );

  testWidgetsOnMonday(
    'an empty week has the cart without a mark, and it only opens '
    'the Inköp tab',
    (tester) async {
      await PersistenceService().setVeckomenyViewMode('kalender');
      await openOnMonday(tester);

      // Premise: Kalender is the open view.
      expect(find.byType(CalendarWeeklyMenuWidget), findsOneWidget);
      expect(_cart, findsOneWidget);
      expect(tester.widget<ButleryCartFab>(_cart).mark, CartMark.none);

      mainTabSwitchRequest.value = -1;
      await tester.tap(_cart);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(mainTabSwitchRequest.value, LayoutScaffolds.shoppingTab);
      expect(find.text(_sv.menuShoppingListGenerationEmpty), findsNothing);
    },
  );

  testWidgetsOnMonday(
    'over a partly filled week the prompt is the field alone, and '
    'the bottom row has Fyll i resten beside the cart',
    (tester) async {
      h.seedWeek(3);
      await openOnMonday(tester);

      expect(find.byType(StyledInput), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(generateKey),
          matching: find.text(_sv.menuFillRestButton),
        ),
        findsOneWidget,
      );
      expect(_cart, findsOneWidget);

      // Writing opens the wish box, whose button takes the footer's place
      // and says the same.
      await tester.enterText(find.byType(StyledInput), 'pasta');
      await tester.pumpAndSettle();

      expect(find.byKey(generateKey), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(wishKey),
          matching: find.text(_sv.menuFillRestButton),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgetsOnMonday(
    'the closed field is the question as its placeholder, and the opened box '
    'shows the example hint',
    (tester) async {
      h.seedWeek(3);
      await openOnMonday(tester);

      expect(find.text(_sv.menuPromptHint), findsNothing);
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);

      // Writing opens the box: the question moves to the bar, the field
      // shows the hint's example once it is empty again.
      await tester.enterText(find.byType(StyledInput), 'pasta');
      await tester.pumpAndSettle();
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);

      await tester.enterText(find.byType(StyledInput), '');
      await tester.pumpAndSettle();
      expect(find.text(_sv.menuPromptHint), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('veckomeny-wish-cancel')));
      await tester.pumpAndSettle();
      expect(find.text(_sv.menuPromptHint), findsNothing);
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);
    },
  );

  testWidgetsOnMonday(
    'over the same dishes in Lista the field is the same closed field',
    (tester) async {
      h.seedWeek(3);
      await PersistenceService().setVeckomenyViewMode('lista');
      await openOnMonday(tester);

      expect(find.text(_sv.menuPromptHint), findsNothing);
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);
    },
  );

  testWidgetsOnMonday(
    'over a full week only the cart is left in the bottom row',
    (
      tester,
    ) async {
      h.seedWeek(7);
      await openOnMonday(tester);

      expect(find.byKey(generateKey), findsNothing);
      expect(_cart, findsOneWidget);
      expect(find.text(_sv.menuReplanButton), findsOneWidget);
    },
  );

  testWidgetsOnMonday(
    'over an empty week the prompt has its button from the start',
    (
      tester,
    ) async {
      await PersistenceService().setVeckomenyViewMode('kalender');
      await openOnMonday(tester);

      expect(find.byType(CalendarWeeklyMenuWidget), findsOneWidget);

      expect(find.byKey(generateKey), findsOneWidget);
    },
  );
}
