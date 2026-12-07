/// The week menu in Kalender: "Till inköpslista" is the way from a planned
/// week to the shopping list, and the prompt is a single field until there is
/// text to generate from (approved picture 21-veckomeny-v2-1).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';

import '../../infrastructure/di/test_service_locator.dart';
import 'veckomeny_flow_harness.dart';

class _Pantry extends Mock implements PantryService {
  @override
  Stream<List<PantryItem>> watchAll(String userId) =>
      Stream.value(const <PantryItem>[]);
}

final _sv = AppLocalizationsSv();
final _cart = find.byKey(const ValueKey('veckomeny-cart'));
const generateKey = ValueKey('test-veckomeny-generate');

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

  testWidgetsOnMonday(
    'an empty week has the cart without a mark, and it only opens '
    'the Inköp tab',
    (tester) async {
      await PersistenceService().setVeckomenyViewMode('kalender');
      await openOnMonday(tester);

      // Premise: Kalender is the open view and shows its empty week.
      expect(find.text('Ingen planering än'), findsOneWidget);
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

      // An empty field is a wish too: the button stays as it is.
      await tester.enterText(find.byType(StyledInput), 'pasta');
      await tester.pump();

      expect(find.byKey(generateKey), findsOneWidget);
    },
  );

  testWidgetsOnMonday(
    'the prompt is compact only in Kalender, over dishes, with an empty field',
    (tester) async {
      h.seedWeek(3);
      await openOnMonday(tester);

      // Compact: the question is the placeholder, the example hint is gone.
      expect(find.text(_sv.menuPromptHint), findsNothing);
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);

      // Typed text ends the compact form: the label returns above the field.
      await tester.enterText(find.byType(StyledInput), 'pasta');
      await tester.pump();
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);
      expect(find.text(_sv.menuPromptHint), findsOneWidget);

      // Emptied again: compact again.
      await tester.enterText(find.byType(StyledInput), '');
      await tester.pump();
      expect(find.text(_sv.menuPromptHint), findsNothing);
      expect(find.text(_sv.menuPromptQuestion), findsOneWidget);
    },
  );

  testWidgetsOnMonday(
    'over the same dishes in Lista the prompt is the full form',
    (tester) async {
      h.seedWeek(3);
      await PersistenceService().setVeckomenyViewMode('lista');
      await openOnMonday(tester);

      expect(find.text(_sv.menuPromptHint), findsOneWidget);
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

      expect(find.text('Ingen planering än'), findsOneWidget);

      expect(find.byKey(generateKey), findsOneWidget);
    },
  );
}
