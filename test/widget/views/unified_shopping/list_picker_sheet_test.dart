// "Listan är rubriken": the open list's name opens this sheet, which lists the
// lists with their count and the user's permission, ticks the open one and
// ends in "Ny lista".

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/views/unified_shopping/widgets/list_picker_sheet.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

class _MockUnifiedShoppingViewModel extends Mock
    implements UnifiedShoppingViewModel {}

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDown(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<(List<String>, List<String>)> openSheet(
    WidgetTester tester,
    List<UnifiedShoppingList> lists,
    UnifiedShoppingList active,
  ) async {
    final viewModel = _MockUnifiedShoppingViewModel();
    when(() => viewModel.activeList).thenReturn(active);
    when(() => viewModel.lists).thenReturn(lists);
    final picked = <String>[];
    final created = <String>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => ShoppingListPickerSheet.show(
              context,
              viewModel,
              onCreateList: () => created.add('new'),
              onPicked: picked.add,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (picked, created);
  }

  testWidgets('shows each list with its count and picks the tapped one', (
    tester,
  ) async {
    final sv = AppLocalizationsSv();
    final a = ShoppingListFactory.build(
      id: 'a',
      name: 'Veckans inköp',
      items: [ShoppingListFactory.buildItem(id: 'i1')],
    );
    final b = ShoppingListFactory.build(id: 'b', name: 'Fest på lördag');
    final (picked, _) = await openSheet(tester, [a, b], a);

    expect(find.text('Veckans inköp'), findsOneWidget);
    expect(find.textContaining(sv.shoppingItemCount(1)), findsOneWidget);

    await tester.tap(find.text('Fest på lördag'));
    await tester.pumpAndSettle();

    expect(picked, ['b']);
    expect(find.text('Fest på lördag'), findsNothing);
  });

  testWidgets('ticks the open list and only that one', (tester) async {
    final a = ShoppingListFactory.build(id: 'a', name: 'Veckans inköp');
    final b = ShoppingListFactory.build(id: 'b', name: 'Fest på lördag');
    await openSheet(tester, [a, b], b);

    Finder tickIn(String name) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(InkWell)),
      matching: find.byWidgetPredicate(
        (w) => w is ButleryIcon && w.icon == ButleryIcons.check,
      ),
    );
    expect(tickIn('Fest på lördag'), findsOneWidget);
    expect(tickIn('Veckans inköp'), findsNothing);
  });

  testWidgets('beside the household list the default personal list reads '
      'Egna saker', (tester) async {
    final sv = AppLocalizationsSv();
    final household = ShoppingListFactory.build(
      id: UnifiedShoppingList.householdListId,
      name: 'Hushållets lista',
      type: ListType.household,
    );
    final personal = ShoppingListFactory.build(id: 'p', name: 'Inköpslista');
    await openSheet(tester, [household, personal], household);

    expect(find.text(sv.shoppingOwnItemsListName), findsOneWidget);
    expect(find.text('Hushållets lista'), findsOneWidget);
    expect(find.text('Inköpslista'), findsNothing);
    expect(
      find.textContaining(sv.shoppingHouseholdListShared),
      findsOneWidget,
    );
  });

  testWidgets('without a household list the default name stays', (
    tester,
  ) async {
    final personal = ShoppingListFactory.build(id: 'p', name: 'Inköpslista');
    await openSheet(tester, [personal], personal);

    expect(find.text('Inköpslista'), findsOneWidget);
    expect(
      find.text(AppLocalizationsSv().shoppingOwnItemsListName),
      findsNothing,
    );
  });

  testWidgets('ends in Ny lista, which closes the sheet and creates', (
    tester,
  ) async {
    final a = ShoppingListFactory.build(id: 'a', name: 'Veckans inköp');
    final (_, created) = await openSheet(tester, [a], a);

    await tester.tap(find.text(AppLocalizationsSv().shoppingNewList));
    await tester.pumpAndSettle();

    expect(created, ['new']);
    expect(find.byType(ShoppingListPickerSheet), findsNothing);
  });

  testWidgets('the permission follows the count on a list shared with me', (
    tester,
  ) async {
    final sv = AppLocalizationsSv();
    final me = ServiceLocator.get<PermissionService>().currentUser!.uid;
    final shared = ShoppingListFactory.build(
      id: 'delad',
      name: 'Midsommar',
      ownerId: 'u-owner',
      type: ListType.collaborative,
      memberPermissions: {
        'u-owner': SharedListPermission.admin,
        me: SharedListPermission.edit,
      },
    );
    await openSheet(tester, [shared], shared);

    expect(
      find.textContaining(sv.shoppingPermissionEdit),
      findsOneWidget,
    );
  });

  testWidgets(
    'the count and the permission stay on screen at 320 dp and 200 % text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final sv = AppLocalizationsSv();
      final me = ServiceLocator.get<PermissionService>().currentUser!.uid;
      final shared = ShoppingListFactory.build(
        id: 'delad',
        name: 'Midsommar',
        ownerId: 'u-owner',
        type: ListType.collaborative,
        memberPermissions: {
          'u-owner': SharedListPermission.admin,
          me: SharedListPermission.edit,
        },
        items: [
          ShoppingListFactory.buildItem(id: 'i1'),
          ShoppingListFactory.buildItem(id: 'i2'),
        ],
      );

      final layoutErrors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = layoutErrors.add;
      try {
        await openSheet(tester, [shared], shared);
      } finally {
        FlutterError.onError = previousOnError;
      }

      expect(layoutErrors, isEmpty);
      expect(find.textContaining(sv.shoppingItemCount(2)), findsOneWidget);
      expect(find.textContaining(sv.shoppingPermissionEdit), findsOneWidget);
    },
  );
}
