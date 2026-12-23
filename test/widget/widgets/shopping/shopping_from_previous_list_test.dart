// "Från en tidigare lista" on an empty shopping list: the sheet lists the user's
// other lists that have rows, and picking one puts a fresh, unticked copy of
// its rows on the open list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/shopping/shopping_from_previous_list.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockShopping extends Mock implements UnifiedShoppingService {}

class _MockVm extends Mock implements UnifiedShoppingViewModel {}

UnifiedShoppingList _list(
  String id,
  String name,
  List<UnifiedShoppingItem> items, {
  DateTime? updatedAt,
}) => UnifiedShoppingList(
  id: id,
  name: name,
  ownerId: 'me',
  ownerDisplayName: 'Malin',
  items: items,
  updatedAt: updatedAt,
);

void main() {
  late _MockShopping shopping;

  final weekly = _list('weekly', 'Veckans inköp', [
    UnifiedShoppingItem(
      id: 'w1',
      name: 'Havremjölk',
      amount: 2,
      unit: 'l',
      category: 'Mejeri',
      bought: true,
      note: 'Barista',
    ),
    UnifiedShoppingItem.basic(name: 'Bröd', amount: 1),
  ], updatedAt: DateTime(2026, 12, 8));
  final older = _list('older', 'Midsommar', [
    UnifiedShoppingItem.basic(name: 'Sill', amount: 3),
  ], updatedAt: DateTime(2026, 6, 1));
  final empty = _list('empty', 'Tom', const []);
  final active = _list('active', 'Aktiv', const []);

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() async {
    await TestServiceLocator.initialize();
    shopping = _MockShopping();
    when(
      () =>
          shopping.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
  });

  tearDown(TestServiceLocator.reset);

  Future<void> open(
    WidgetTester tester, {
    bool canEdit = true,
    List<UnifiedShoppingList>? lists,
  }) async {
    final vm = _MockVm();
    when(() => vm.activeList).thenReturn(active);
    when(() => vm.canEditActiveList).thenReturn(canEdit);
    when(() => vm.lists).thenReturn(lists ?? [older, active, empty, weekly]);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => copyPreviousListToEmptyList(context, vm),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the sheet offers other lists with rows, latest first', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Välj lista'), findsOneWidget);
    expect(find.text('Aktiv'), findsNothing, reason: 'the open list itself');
    expect(find.text('Tom'), findsNothing, reason: 'a list with no rows');
    expect(find.text('2 varor'), findsOneWidget);
    final first = tester.getTopLeft(find.text('Veckans inköp')).dy;
    final second = tester.getTopLeft(find.text('Midsommar')).dy;
    expect(first, lessThan(second));
  });

  testWidgets('picking a list copies its rows fresh and unticked', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('previous-list-weekly')));
    await tester.pumpAndSettle();

    final captured = verify(
      () => shopping.addItemsBatchTo(
        'active',
        captureAny(),
        source: captureAny(named: 'source'),
      ),
    ).captured;
    final copied = captured[0] as List<UnifiedShoppingItem>;
    expect(captured[1], 'previous_list');
    expect(copied.map((i) => i.name), ['Havremjölk', 'Bröd']);
    expect(copied.first.amount, 2);
    expect(copied.first.unit, 'l');
    expect(copied.first.category, 'Mejeri');
    expect(copied.first.note, 'Barista');
    expect(copied.every((i) => !i.bought), isTrue);
    final sourceIds = weekly.items.map((i) => i.id).toSet();
    expect(
      copied.where((i) => sourceIds.contains(i.id)),
      isEmpty,
      reason: 'a copy must not share ids with the list it came from',
    );
  });

  testWidgets('with no other list the sheet says so', (tester) async {
    await open(tester, lists: [active]);

    expect(find.text('Du har inga andra listor med varor.'), findsOneWidget);
  });

  testWidgets('a list the user cannot edit opens no sheet and says why', (
    tester,
  ) async {
    await open(tester, canEdit: false);

    expect(find.text('Välj lista'), findsNothing);
    expect(
      find.text('Du har inte behörighet att redigera denna inköpslista'),
      findsOneWidget,
    );
    verifyNever(
      () =>
          shopping.addItemsBatchTo(any(), any(), source: any(named: 'source')),
    );
  });
}
