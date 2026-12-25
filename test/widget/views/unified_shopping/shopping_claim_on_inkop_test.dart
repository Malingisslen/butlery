// Inköp shows who takes a row on a shared list, with the same part as the
// list's own view, and offers "Tar jag" and "Lämna tillbaka". Other lists have
// none of it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/viewmodels/collaborative_shopping/shopping_item_operations_manager.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_content.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

class _MockVm extends Mock implements UnifiedShoppingViewModel {}

UnifiedShoppingItem _item(
  String id,
  String name, {
  String? takenBy,
  String? takenByName,
}) => UnifiedShoppingItem(
  id: id,
  name: name,
  amount: 1,
  unit: 'st',
  category: 'Mejeri',
  assignedToUserId: takenBy,
  assignedToDisplayName: takenByName,
  addedAt: DateTime(2026, 12, 1),
);

_MockVm _vm(UnifiedShoppingList list, {bool canEdit = true}) {
  final vm = _MockVm();
  when(() => vm.isLoading).thenReturn(false);
  when(() => vm.hasError).thenReturn(false);
  when(() => vm.error).thenReturn(null);
  when(() => vm.activeList).thenReturn(list);
  when(() => vm.items).thenReturn(list.items);
  when(() => vm.hasItems).thenReturn(list.items.isNotEmpty);
  when(() => vm.boughtItems).thenReturn(0);
  when(() => vm.totalItems).thenReturn(list.items.length);
  when(() => vm.categoryOrder).thenReturn(['Mejeri']);
  when(() => vm.canEditActiveList).thenReturn(canEdit);
  when(() => vm.currentUserId).thenReturn('me');
  when(
    () => vm.canMarkAtHome(list),
  ).thenReturn(!list.isCollaborative && canEdit);
  return vm;
}

UnifiedShoppingList _list(
  List<UnifiedShoppingItem> items, {
  ListType type = ListType.collaborative,
}) => ShoppingListFactory.build(id: 'shared', type: type, items: items);

Widget _app(UnifiedShoppingViewModel vm) => createLocalizedTestApp(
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
);

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDown(() async {
    await BaseUnitTest.teardownUnit();
  });

  testWidgets('a shared list says who takes each row', (tester) async {
    await tester.pumpWidget(
      _app(
        _vm(
          _list([
            _item('a', 'Mjölk', takenBy: 'me', takenByName: 'Jag Själv'),
            _item('b', 'Smör', takenBy: 'alex', takenByName: 'Alex'),
            _item('c', 'Ost'),
          ]),
        ),
      ),
    );

    expect(find.text('Du tar'), findsOneWidget);
    expect(find.text('Alex tar'), findsOneWidget);
    expect(find.text('Tar jag'), findsOneWidget);
  });

  testWidgets('a list that is not shared has none of it', (tester) async {
    for (final type in [ListType.personal, ListType.household]) {
      await tester.pumpWidget(
        _app(
          _vm(
            _list([
              _item('a', 'Mjölk', takenBy: 'me'),
              _item('c', 'Ost'),
            ], type: type),
          ),
        ),
      );

      expect(find.text('Du tar'), findsNothing);
      expect(find.text('Tar jag'), findsNothing);
    }
  });

  testWidgets('someone who may not edit sees names but no button', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        _vm(
          _list([
            _item('b', 'Smör', takenBy: 'alex', takenByName: 'Alex'),
            _item('c', 'Ost'),
          ]),
          canEdit: false,
        ),
      ),
    );

    expect(find.text('Alex tar'), findsOneWidget);
    expect(find.text('Tar jag'), findsNothing);
  });

  testWidgets('Tar jag claims the row on this list and says who was first', (
    tester,
  ) async {
    final vm = _vm(_list([_item('c', 'Ost')]));
    when(() => vm.claimItem('c', listId: 'shared')).thenAnswer(
      (_) async => const ClaimResult(
        ClaimOutcome.conflict,
        conflictingDisplayName: 'Alex',
      ),
    );
    await tester.pumpWidget(_app(vm));

    await tester.tap(find.text('Tar jag'));
    await tester.pump();

    verify(() => vm.claimItem('c', listId: 'shared')).called(1);
    expect(find.textContaining('Alex tog den'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('a claim that did not go through says so', (tester) async {
    final vm = _vm(_list([_item('c', 'Ost')]));
    when(
      () => vm.claimItem('c', listId: 'shared'),
    ).thenAnswer((_) async => const ClaimResult(ClaimOutcome.error));
    await tester.pumpWidget(_app(vm));

    await tester.tap(find.text('Tar jag'));
    await tester.pump();

    expect(find.textContaining('Kunde inte uppdatera varan'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets('a long press gives my own row back', (tester) async {
    final vm = _vm(_list([_item('a', 'Mjölk', takenBy: 'me')]));
    when(
      () => vm.unclaimItem('a', listId: 'shared'),
    ).thenAnswer((_) async => const ClaimResult(ClaimOutcome.unclaimed));
    await tester.pumpWidget(_app(vm));

    await tester.longPress(find.byKey(const ValueKey('shopping-item-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lämna tillbaka'));
    await tester.pumpAndSettle();

    verify(() => vm.unclaimItem('a', listId: 'shared')).called(1);
  });

  testWidgets('someone else\'s row cannot be given back', (tester) async {
    await tester.pumpWidget(
      _app(
        _vm(
          _list([_item('b', 'Smör', takenBy: 'alex', takenByName: 'Alex')]),
        ),
      ),
    );

    await tester.longPress(find.byKey(const ValueKey('shopping-item-b')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('shopping-item-action-edit')),
      findsOneWidget,
    );
    expect(find.text('Lämna tillbaka'), findsNothing);
  });

  testWidgets('a row someone takes while the tab is open shows it', (
    tester,
  ) async {
    final vm = _vm(_list([_item('c', 'Ost')]));
    var changes = 0;
    late StateSetter rebuild;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            changes++;
            return ShoppingListContent.build(
              context,
              vm,
              (_) {},
              (_) {},
              (_) {},
              () {},
              () {},
            );
          },
        ),
      ),
    );
    expect(find.text('Alex tar'), findsNothing);

    final taken = _list([
      _item('c', 'Ost', takenBy: 'alex', takenByName: 'Alex'),
    ]);
    when(() => vm.activeList).thenReturn(taken);
    when(() => vm.items).thenReturn(taken.items);
    when(() => vm.canMarkAtHome(taken)).thenReturn(false);
    rebuild(() {});
    await tester.pump();

    expect(changes, greaterThan(1));
    expect(find.text('Alex tar'), findsOneWidget);
  });
}
