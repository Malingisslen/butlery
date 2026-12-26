/// The "Anpassa" cards (BUT-2488): a dish is called free only when it is known
/// to be, and "Välj själv" hands on what was picked.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/adapt/adapt_cards.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

import 'adapt_harness.dart';

void main() {
  Map<int, String>? used;
  Set<int>? back;

  Future<AdaptDishViewModel> pump(
    WidgetTester tester,
    FakeAdaptations adaptations,
  ) async {
    used = null;
    back = null;
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vm = viewModelFor(adaptations);
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      adaptApp(
        AdaptCards(
          vm: vm,
          onUse: (swaps, b, {portionFor}) {
            used = swaps;
            back = b;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return vm;
  }

  Finder use(String keys) => find.byKey(ValueKey('adapt-use-$keys'));

  testWidgets('a free card is named Mjölkfri and uses its first options', (
    tester,
  ) async {
    await pump(tester, FakeAdaptations());

    expect(find.text('ANPASSA'), findsOneWidget);
    expect(find.text('Mjölkfri'), findsOneWidget);
    expect(find.text('Havregrädde'), findsOneWidget);
    expect(
      find.text('Enligt ingredienslistan. Läs alltid förpackningen.'),
      findsOneWidget,
    );
    await tester.tap(use('mjölk'));
    expect(used, {0: '2 dl havregrädde'});
    expect(back, isEmpty);
  });

  testWidgets('an unchecked card never says free, to the eye or the ear', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      FakeAdaptations(
        first: const [
          DishAdaptation(
            keys: {'mjölk'},
            rows: [cream],
            verdict: AdaptedVerdict.unchecked,
          ),
        ],
      ),
    );

    expect(find.text('Byt ut mjölken'), findsOneWidget);
    expect(find.textContaining('Ej kontrollerat'), findsOneWidget);
    expect(find.textContaining('fri'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('fri')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Använd: Byt ut mjölken')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a food nothing can stand in for has no Använd', (tester) async {
    await pump(
      tester,
      FakeAdaptations(
        first: const [
          DishAdaptation(
            keys: {'gluten'},
            rows: [],
            verdict: AdaptedVerdict.contains,
            blocked: ['vetemjöl'],
          ),
        ],
      ),
    );

    expect(find.text('Byt ut glutenet'), findsOneWidget);
    expect(find.text('Inget bra byte för vetemjöl'), findsOneWidget);
    expect(use('gluten'), findsNothing);
  });

  testWidgets('while a picked option is read, Använd is off and nothing is '
      'called free', (tester) async {
    final adaptations = FakeAdaptations();
    await pump(tester, adaptations);

    await tester.tap(find.text('Mjölkfri'));
    await tester.pumpAndSettle();
    expect(
      find.text('2 dl havregrädde i stället för 2 dl vispgrädde'),
      findsOneWidget,
    );
    expect(find.text('finns hemma'), findsOneWidget);
    await tester.tap(find.text('Sojagrädde'));
    await tester.pump();

    expect(find.text('Byt ut mjölken'), findsOneWidget);
    expect(find.textContaining('Läser bytet'), findsOneWidget);
    expect(tester.widget<ButleryTextButton>(use('mjölk')).onPressed, isNull);

    adaptations.judging!.complete(AdaptedVerdict.contains);
    await tester.pumpAndSettle();
    expect(find.text('Inget bra byte'), findsOneWidget);
    expect(use('mjölk'), findsNothing);
  });

  testWidgets('the rest sit behind Fler', (tester) async {
    await pump(
      tester,
      FakeAdaptations(
        more: const [
          DishAdaptation(
            keys: {'gluten'},
            rows: [],
            verdict: AdaptedVerdict.contains,
            blocked: ['vetemjöl'],
          ),
        ],
      ),
    );

    expect(find.text('Välj själv'), findsNothing);
    // A card that cannot make the dish free is not named free, or at all.
    expect(find.textContaining('Glutenfri'), findsNothing);
    expect(find.text('Byt vilken vara du vill'), findsOneWidget);
    // The rest opens in place, so the row says it is closed.
    expect(
      tester
          .widget<ButleryItemRow>(find.byKey(const ValueKey('adapt-more')))
          .expanded,
      isFalse,
    );
    await tester.tap(find.text('Fler'));
    await tester.pumpAndSettle();
    expect(find.text('Byt ut glutenet'), findsOneWidget);
    expect(find.text('Välj själv'), findsOneWidget);
  });

  testWidgets('with nothing more to show Välj själv is there beside the card', (
    tester,
  ) async {
    await pump(tester, FakeAdaptations());

    expect(find.text('Mjölkfri'), findsOneWidget);
    expect(find.text('Fler'), findsNothing);
    expect(find.text('Välj själv'), findsOneWidget);
  });

  testWidgets('with no card at all Välj själv shows at once', (tester) async {
    await pump(tester, FakeAdaptations(first: const []));

    expect(find.text('Fler'), findsNothing);
    expect(find.text('Välj själv'), findsOneWidget);
  });

  testWidgets('a failed read is said calmly', (tester) async {
    await pump(tester, FakeAdaptations(broken: true));

    expect(find.text('Anpassa'.toUpperCase()), findsNothing);
    expect(find.text('Bytena kunde inte läsas.'), findsOneWidget);
  });

  testWidgets(
    'Välj själv searches any food, steps its amount and hands it on',
    (
      tester,
    ) async {
      await pump(tester, FakeAdaptations(first: const []));
      await tester.tap(find.text('Välj själv'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('adapt-use-own')), findsNothing);

      await tester.tap(find.text('2 dl vispgrädde'));
      await tester.pumpAndSettle();
      expect(find.text('Byt vispgrädde mot'), findsOneWidget);
      expect(find.text('FÖRSLAG'), findsOneWidget);
      expect(find.text('Som i receptet'), findsNothing);

      await tester.enterText(find.byType(TextField), 'räk');
      await tester.pumpAndSettle();
      expect(find.text('TRÄFFAR'), findsOneWidget);
      expect(find.textContaining('Innehåller kräftdjur'), findsOneWidget);
      await tester.tap(find.text('Räkor'));
      await tester.pumpAndSettle();

      expect(find.text('2 dl räkor'), findsOneWidget);
      expect(find.text('i stället för 2 dl vispgrädde'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('adapt-more-0')));
      await tester.pumpAndSettle();
      expect(find.text('2 ½ dl räkor'), findsOneWidget);
      expect(find.text('2 ½ dl'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('adapt-use-own')));
      expect(used, {0: '2 ½ dl räkor'});
    },
  );

  testWidgets('Som i receptet takes a chosen food back', (tester) async {
    await pump(tester, FakeAdaptations(first: const []));
    await tester.tap(find.text('Välj själv'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 dl vispgrädde'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sojagrädde'));
    await tester.pumpAndSettle();
    expect(find.text('2 dl sojagrädde'), findsOneWidget);

    await tester.tap(find.text('2 dl sojagrädde'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Som i receptet'));
    await tester.pumpAndSettle();
    expect(find.text('2 dl vispgrädde'), findsOneWidget);
  });
}
