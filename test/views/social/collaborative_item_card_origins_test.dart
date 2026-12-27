import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/views/social/collaborative_shopping/collaborative_shopping_items/collaborative_item_card.dart';
import 'package:butlery/widgets/shopping/shopping_row.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

class _MockVm extends Mock implements CollaborativeShoppingViewModel {}

void main() {
  setUpAll(() {
    initializeDateFormatting('sv');
    registerFallbackValue(
      UnifiedShoppingItem(id: '', name: '', amount: 1, unit: '', category: ''),
    );
  });

  Future<List<String>> pump(
    WidgetTester tester,
    UnifiedShoppingItem item, {
    UnifiedShoppingList? list,
  }) async {
    final vm = _MockVm();
    when(() => vm.currentList).thenReturn(list);
    when(() => vm.currentUserId).thenReturn('me');
    when(() => vm.canView).thenReturn(true);
    when(() => vm.canEdit).thenReturn(false);
    when(() => vm.activeItems).thenReturn([item]);
    when(() => vm.completedItemsList).thenReturn(const []);
    final ticked = <String>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: CollaborativeItemCard(
          item: item,
          isCompleted: false,
          greyed: false,
          viewModel: vm,
          onToggleItem: ticked.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ticked;
  }

  UnifiedShoppingItem withOrigins({String? insteadOf}) => UnifiedShoppingItem(
    id: 'c1',
    name: 'Grädde',
    amount: 3,
    unit: 'dl',
    category: 'Mejeri',
    pantryMark: ShoppingRowPantryMark.checkDate,
    origins: ShoppingItemOrigins.of([
      ShoppingItemOrigin(
        recipeId: 'a',
        recipeName: 'Kycklinggryta',
        day: DayOfWeek.mon,
        meal: ShoppingOriginMeal.middag,
        amount: 3,
        unit: 'dl',
        insteadOf: insteadOf,
      ),
    ]),
  );

  testWidgets('shows row 2 and the badge, and row 2 opens the sheet', (
    tester,
  ) async {
    final ticked = await pump(tester, withOrigins());
    expect(find.text('3 dl · Kycklinggryta'), findsOneWidget);
    expect(find.text('Kolla datum'), findsOneWidget);

    await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
    await tester.pumpAndSettle();
    expect(ticked, isEmpty);
    expect(find.text('Till de här rätterna'), findsOneWidget);
    expect(find.text('Måndag · Middag'), findsOneWidget);
  });

  testWidgets('a swap is the one badge on a shared list too (V-104)', (
    tester,
  ) async {
    await pump(tester, withOrigins(insteadOf: 'crème fraiche'));
    expect(find.text('I stället för crème fraiche'), findsOneWidget);
    expect(find.text('Kolla datum'), findsNothing);
  });

  for (final (type, shown) in [
    (ListType.household, true),
    (ListType.collaborative, false),
  ]) {
    testWidgets('"Köp senare" on a ${type.name} list: '
        '${shown ? 'on the row and in its sheet' : 'never'}', (tester) async {
      final salmon = UnifiedShoppingItem(
        id: 'c3',
        name: 'Laxfilé',
        amount: 600,
        unit: 'g',
        category: 'Fisk',
        origins: ShoppingItemOrigins.of(const [
          ShoppingItemOrigin(
            recipeId: 'b',
            recipeName: 'Ugnslax',
            day: DayOfWeek.sat,
            meal: ShoppingOriginMeal.middag,
            amount: 600,
            unit: 'g',
          ),
        ]).withWeek('2026-W51'),
      );
      // Monday of the week the row is for.
      await withClock(Clock.fixed(DateTime(2026, 12, 14, 12)), () async {
        await pump(
          tester,
          salmon,
          list: UnifiedShoppingList(
            id: 'l',
            name: 'l',
            ownerId: 'me',
            ownerDisplayName: '',
            type: type,
            items: [salmon],
          ),
        );
        expect(
          find.text('Köp senare, till lördag'),
          shown ? findsOneWidget : findsNothing,
        );

        await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
        await tester.pumpAndSettle();
        expect(find.text('Till de här rätterna'), findsOneWidget);
        expect(
          find.textContaining('dagar i kylen'),
          shown ? findsOneWidget : findsNothing,
        );
      });
    });
  }

  testWidgets('the name still ticks off', (tester) async {
    final ticked = await pump(tester, withOrigins());
    await tester.tap(find.text('Grädde'));
    await tester.pumpAndSettle();
    expect(ticked, ['c1']);
    expect(find.text('Till de här rätterna'), findsNothing);
  });

  testWidgets('a row without origins is drawn as before', (tester) async {
    await pump(
      tester,
      UnifiedShoppingItem(
        id: 'c2',
        name: 'Mjölk',
        amount: 1,
        unit: 'l',
        category: 'Mejeri',
      ),
    );
    expect(find.text('Mjölk 1 l'), findsOneWidget);
    expect(find.byKey(ShoppingRow.detailsTapKey), findsNothing);
  });
}
