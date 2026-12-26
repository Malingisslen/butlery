// The household's shared list has no list document: it offers no rename,
// delete, convert, share-with-friends or restore, names who bought a ticked
// row, and says what lands in it when empty.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_app_bar.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_content.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_header.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

class _MockVm extends Mock implements UnifiedShoppingViewModel {}

UnifiedShoppingList _household(List<UnifiedShoppingItem> items) =>
    ShoppingListFactory.build(
      id: UnifiedShoppingList.householdListId,
      name: 'Hushållets lista',
      type: ListType.household,
      items: items,
    );

UnifiedShoppingItem _item(
  String id,
  String name, {
  bool bought = false,
  String? boughtBy,
}) => UnifiedShoppingItem(
  id: id,
  name: name,
  amount: 1,
  unit: 'st',
  category: 'Mejeri',
  bought: bought,
  purchasedByDisplayName: boughtBy,
  addedAt: DateTime(2026, 12, 1),
);

Future<void> _pumpContent(WidgetTester tester, UnifiedShoppingList list) async {
  final vm = _MockVm();
  when(() => vm.isLoading).thenReturn(false);
  when(() => vm.hasError).thenReturn(false);
  when(() => vm.error).thenReturn(null);
  when(() => vm.activeList).thenReturn(list);
  when(() => vm.items).thenReturn(list.items);
  when(() => vm.hasItems).thenReturn(list.items.isNotEmpty);
  when(
    () => vm.boughtItems,
  ).thenReturn(list.items.where((i) => i.bought).length);
  when(() => vm.totalItems).thenReturn(list.items.length);
  when(() => vm.categoryOrder).thenReturn(['Mejeri']);
  when(() => vm.canEditActiveList).thenReturn(true);
  when(() => vm.canMarkAtHome(list)).thenReturn(true);
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => ShoppingListContent.build(
          context,
          vm,
          (_) {},
          (_) {},
          (_) {},
          () {},
          () {},
        ),
      ),
    ),
  );
}

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDown(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('root bar menu', () {
    Future<void> pumpMenu(WidgetTester tester, UnifiedShoppingList list) async {
      final vm = _MockVm();
      when(() => vm.hasItems).thenReturn(true);
      when(() => vm.boughtItems).thenReturn(0);
      when(() => vm.activeList).thenReturn(list);
      when(() => vm.canEditActiveList).thenReturn(true);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(
                actions: ShoppingAppBar.buildHeaderActions(
                  context,
                  vm,
                  () {},
                  () {},
                  () {},
                  () {},
                  onRestoreItems: () {},
                  onRenameList: () {},
                  onConvertList: () {},
                  onDeleteList: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('shopping-root-more')));
      await tester.pumpAndSettle();
    }

    testWidgets('household list hides list-level actions, keeps export', (
      tester,
    ) async {
      final removed = ShoppingRowSnapshot(
        id: 'gone',
        name: 'Mjölk',
        amount: 1,
        unit: 'liter',
        category: 'Mejeri',
        at: DateTime.now(),
      );
      final list = _household([
        _item('a', 'Smör'),
      ]).copyWith(recentlyRemoved: [removed]);
      await pumpMenu(tester, list);

      expect(find.text('Byt namn på lista'), findsNothing);
      expect(find.text('Radera listan'), findsNothing);
      expect(find.text('Dela med vänner'), findsNothing);
      expect(find.text('Återställ varor'), findsNothing);
      expect(
        find.text(AppLocalizationsSv().shoppingConvertToCollaborative),
        findsNothing,
      );
      expect(
        find.text(AppLocalizationsSv().shoppingConvertToPersonal),
        findsNothing,
      );
      expect(
        find.text(AppLocalizationsSv().shoppingShareExternally),
        findsOneWidget,
      );
    });

    testWidgets('a personal list still offers rename and delete', (
      tester,
    ) async {
      await pumpMenu(
        tester,
        ShoppingListFactory.build(items: [_item('a', 'Smör')]).copyWith(
          recentlyRemoved: [
            ShoppingRowSnapshot(
              id: 'gone',
              name: 'Mjölk',
              amount: 1,
              unit: 'liter',
              category: 'Mejeri',
              at: DateTime.now(),
            ),
          ],
        ),
      );

      expect(
        find.text(AppLocalizationsSv().shoppingRenameList),
        findsOneWidget,
      );
      expect(
        find.text(AppLocalizationsSv().shoppingDeleteList),
        findsOneWidget,
      );
      expect(find.text('Dela med vänner'), findsOneWidget);
      expect(find.text('Återställ varor'), findsOneWidget);
      expect(
        find.text(AppLocalizationsSv().shoppingConvertToCollaborative),
        findsOneWidget,
      );
    });
  });

  testWidgets('list option subtitle reads "2 av 3 klara"', (tester) async {
    late ButleryDropdownOptionProbe option;
    final list = _household([
      _item('a', 'A', bought: true),
      _item('b', 'B', bought: true),
      _item('c', 'C'),
    ]);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) {
            final o = ShoppingListHeader.listOption(context, list);
            option = ButleryDropdownOptionProbe(o.subtitle, o.subtitleSuffix);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(option.subtitle, '2 av 3 klara');
    expect(option.suffix, 'Delas av alla i hushållet');
  });

  group('who bought', () {
    testWidgets('a ticked household row says "Köpt av Anna"', (tester) async {
      await _pumpContent(
        tester,
        _household([_item('a', 'Mjölk', bought: true, boughtBy: 'Anna')]),
      );
      final boughtHeader = find.byKey(
        const ValueKey('shopping-bought-header'),
      );
      await tester.ensureVisible(boughtHeader);
      await tester.tap(boughtHeader);
      await tester.pumpAndSettle();
      expect(find.textContaining('Köpt av Anna'), findsOneWidget);
    });

    testWidgets('an unticked household row does not', (tester) async {
      await _pumpContent(
        tester,
        _household([_item('a', 'Mjölk', boughtBy: 'Anna')]),
      );
      expect(find.textContaining('Köpt av'), findsNothing);
    });

    testWidgets('a personal list never says it', (tester) async {
      await _pumpContent(
        tester,
        ShoppingListFactory.build(
          items: [_item('a', 'Mjölk', bought: true, boughtBy: 'Anna')],
        ),
      );
      expect(find.textContaining('Köpt av'), findsNothing);
    });
  });

  testWidgets('the earlier purchase of a food stands above the later', (
    tester,
  ) async {
    UnifiedShoppingItem chicken(String id, String dish, int part) =>
        _item(id, 'Kycklingfilé').copyWith(
          origins: ShoppingItemOrigins.of([
            ShoppingItemOrigin(
              recipeId: dish,
              recipeName: dish,
              amount: 1,
              unit: 'st',
            ),
          ]).withWeek('2026-W53').withPart(part),
        );
    await _pumpContent(
      tester,
      _household([
        chicken('a', 'Lördagsgrytan', 2),
        _item('b', 'Smör'),
        chicken('c', 'Tisdagswoken', 1),
      ]),
    );
    double top(String text) => tester.getTopLeft(find.textContaining(text)).dy;
    expect(top('Tisdagswoken'), lessThan(top('Smör')));
    expect(top('Smör'), lessThan(top('Lördagsgrytan')));
  });

  testWidgets('on a person\'s own list a purchase for the list\'s own week '
      'stands above the one for the next', (tester) async {
    UnifiedShoppingItem chicken(String id, String dish, String? week) =>
        _item(id, 'Kycklingfilé').copyWith(
          origins: ShoppingItemOrigins.of([
            ShoppingItemOrigin(
              recipeId: dish,
              recipeName: dish,
              amount: 1,
              unit: 'st',
            ),
          ]).withWeek(week),
        );
    await _pumpContent(
      tester,
      UnifiedShoppingList(
        id: 'l',
        name: 'l',
        ownerId: 'me',
        ownerDisplayName: '',
        items: [
          chicken('a', 'Lördagsgrytan', '2027-W01'),
          chicken('b', 'Tisdagswoken', null),
        ],
        menuItemIds: const ['a', 'b'],
        generatedForWeek: '2026-W53',
      ),
    );
    double top(String text) => tester.getTopLeft(find.textContaining(text)).dy;
    expect(top('Tisdagswoken'), lessThan(top('Lördagsgrytan')));
  });

  for (final (type, shown) in [
    (ListType.personal, true),
    (ListType.household, true),
    (ListType.collaborative, false),
  ]) {
    testWidgets('"Köp senare" on a ${type.name} list: '
        '${shown ? 'on the row' : 'never'}', (tester) async {
      final salmon = UnifiedShoppingItem(
        id: 'lax',
        name: 'Laxfilé',
        amount: 600,
        unit: 'g',
        category: 'Mejeri',
        origins: ShoppingItemOrigins.of(const [
          ShoppingItemOrigin(
            recipeId: 'b',
            recipeName: 'Ugnslax',
            day: DayOfWeek.sat,
            meal: ShoppingOriginMeal.middag,
            amount: 600,
            unit: 'g',
          ),
          // Only the household's rows carry the week themselves.
        ]).withWeek(type == ListType.household ? '2026-W51' : null),
      );
      // Monday of the week the row is for.
      await withClock(
        Clock.fixed(DateTime(2026, 12, 14, 12)),
        () => _pumpContent(
          tester,
          UnifiedShoppingList(
            id: 'l',
            name: 'l',
            ownerId: 'me',
            ownerDisplayName: '',
            type: type,
            items: [salmon],
            menuItemIds: [salmon.id],
            generatedForWeek: type == ListType.household ? null : '2026-W51',
          ),
        ),
      );
      expect(find.textContaining('Ugnslax'), findsOneWidget);
      expect(
        find.text('Köp senare, till lördag'),
        shown ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('an empty household list says what lands in it', (tester) async {
    await _pumpContent(tester, _household([]));
    expect(
      find.text('Veckans varor hamnar här när ni har en meny.'),
      findsOneWidget,
    );
  });

  testWidgets('an empty personal list keeps the usual copy', (tester) async {
    await _pumpContent(tester, ShoppingListFactory.build());
    expect(
      find.text('Veckans varor hamnar här när ni har en meny.'),
      findsNothing,
    );
    expect(find.text(AppLocalizationsSv().shoppingEmptyBody), findsOneWidget);
  });
}

class ButleryDropdownOptionProbe {
  ButleryDropdownOptionProbe(this.subtitle, this.suffix);
  final String? subtitle;
  final String? suffix;
}
