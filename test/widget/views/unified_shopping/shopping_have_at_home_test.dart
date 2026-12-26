// BUT-2491: the house on a shopping row ("Har hemma") and the snackbar with
// Ångra. The real UnifiedShoppingView over the real view model; the pantry
// seam is mocked.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/pantry_receipts.dart';
import '../../../views/design_states/state_harness.dart';

class _MockCategoryPreferences extends Mock
    implements CategoryPreferencesRepository {}

class _MockCheckoff extends Mock implements ShoppingCheckoffPantryService {}

final _sv = AppLocalizationsSv();

const _me = 'test-user-123';

UnifiedShoppingItem _row(String id, String name, {bool bought = false}) =>
    ShoppingListFactory.buildItem(
      id: id,
      name: name,
      category: 'Frukt & grönt',
      bought: bought,
    );

final _onion = _row('i1', 'Gul lök');
final _potato = _row('i2', 'Potatis');
final _bought = _row('i3', 'Morot', bought: true);

Finder _house(String name) => find.byKey(ValueKey('have-at-home-$name'));

void main() {
  late StateEnvironment environment;
  late MockUnifiedShoppingService service;
  late _MockCheckoff checkoff;
  late ListType type;

  String listId() => type == ListType.household
      ? UnifiedShoppingList.householdListId
      : 'list-vecka';

  void seed(List<UnifiedShoppingItem> items) => service.setShoppingState(
    lists: [
      ShoppingListFactory.build(
        id: listId(),
        name: 'Veckans inköp',
        ownerId: _me,
        type: type,
        items: items,
      ),
    ],
    activeListId: listId(),
    currentUserId: _me,
  );

  setUpAll(() {
    registerFallbackValue(_onion);
    registerFallbackValue(createdReceipt());
    registerFallbackValue(<UnifiedShoppingItem>[]);
  });

  setUp(() async {
    environment = await StateEnvironment.setUp(online: true);
    type = ListType.personal;
    service = MockUnifiedShoppingService();
    when(service.loadLists).thenAnswer((_) async {});
    when(service.initialize).thenAnswer((_) async {});
    when(() => service.householdTickCounted(any())).thenReturn(true);
    // The row leaves the service's state, as with the real one.
    when(() => service.removeItemsFrom(any(), any())).thenAnswer((_) async {
      seed([_potato, _bought]);
      service.emitState(const ShoppingStateLoading());
      return true;
    });
    when(
      () => service.restoreItemsTo(any(), any()),
    ).thenAnswer((_) async => true);
    final repository = _MockCategoryPreferences();
    when(repository.getPreferences).thenAnswer((_) async => null);
    when(
      () => service.categoryPreferences,
    ).thenReturn(ShoppingCategoryPreferencesModule(repository: repository));

    checkoff = _MockCheckoff();
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) async => createdReceipt());
    when(() => checkoff.takeBack(any(), any())).thenAnswer((_) async {});

    TestServiceLocator.registerMock<UnifiedShoppingService>(service);
    TestServiceLocator.registerMock<ShoppingCheckoffPantryService>(checkoff);
    TestServiceLocator.registerMock<UnifiedShoppingViewModel>(
      UnifiedShoppingViewModel(),
    );
  });

  tearDown(() async {
    await environment.tearDown();
  });

  Future<void> pump(
    WidgetTester tester, {
    ListType as = ListType.personal,
  }) async {
    type = as;
    seed([_onion, _potato, _bought]);
    setStateSurface(tester);
    await tester.pumpWidget(
      stateApp(mode: Brightness.light, home: const UnifiedShoppingView()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openBought(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('shopping-bought-header')));
    await tester.pumpAndSettle();
    // The positive control for "no house": the bought row is on screen.
    expect(find.textContaining('Morot'), findsOneWidget);
  }

  Future<void> pressHouse(WidgetTester tester) async {
    await tester.tap(_house('Gul lök'));
    await tester.pumpAndSettle();
  }

  for (final as in [ListType.personal, ListType.household]) {
    testWidgets('on a ${as.name} list every unbought row has the house and a '
        'bought row has none', (tester) async {
      await pump(tester, as: as);
      await openBought(tester);

      expect(_house('Gul lök'), findsOneWidget);
      expect(_house('Potatis'), findsOneWidget);
      expect(_house('Morot'), findsNothing);
      expect(find.text(_sv.tarJag), findsNothing);
    });
  }

  testWidgets('a list shared with others offers Tar jag and no house', (
    tester,
  ) async {
    await pump(tester, as: ListType.collaborative);

    expect(find.text(_sv.tarJag), findsNWidgets(2));
    expect(_house('Gul lök'), findsNothing);
    expect(_house('Potatis'), findsNothing);
  });

  testWidgets('the house is gone while rows are being selected', (
    tester,
  ) async {
    await pump(tester);
    expect(_house('Gul lök'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('shopping-select-enter')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Gul lök'), findsOneWidget);
    expect(_house('Gul lök'), findsNothing);
    expect(_house('Potatis'), findsNothing);
  });

  testWidgets('a screen reader hears which item is at home', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await pump(tester);

      expect(
        tester.getSemantics(find.bySemanticsLabel('Gul lök finns hemma')),
        isSemantics(isButton: true, hasTapAction: true),
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a tap marks the row once, takes it off and says where it went', (
    tester,
  ) async {
    await pump(tester);

    await pressHouse(tester);

    verify(
      () => checkoff.haveAtHome(
        _me,
        _onion,
        rows: any(named: 'rows'),
      ),
    ).called(1);
    verify(() => service.removeItemsFrom('list-vecka', ['i1'])).called(1);
    expect(_house('Gul lök'), findsNothing);
    expect(find.text(_sv.shoppingNowInPantry('Gul lök')), findsOneWidget);
    expect(find.text(_sv.commonUndo), findsOneWidget);
  });

  testWidgets('a double tap writes the pantry once', (tester) async {
    final write = Completer<PantryCheckoffReceipt>();
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) => write.future);
    await pump(tester);

    // No frame between the taps: the button has not yet drawn itself busy.
    await tester.tap(_house('Gul lök'));
    await tester.tap(_house('Gul lök'));
    write.complete(createdReceipt());
    await tester.pumpAndSettle();

    verify(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).called(1);
    verify(() => service.removeItemsFrom(any(), any())).called(1);
  });

  testWidgets("a household receipt names the household's pantry", (
    tester,
  ) async {
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) async => createdReceipt(household: true));
    await pump(tester, as: ListType.household);

    await pressHouse(tester);

    expect(
      find.text(_sv.shoppingNowInHouseholdPantry('Gul lök')),
      findsOneWidget,
    );
    expect(find.text(_sv.shoppingNowInPantry('Gul lök')), findsNothing);
  });

  testWidgets('a write that fails says so, offers no Ångra and keeps the row', (
    tester,
  ) async {
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) async => throw StateError('refused'));
    await pump(tester);

    await pressHouse(tester);

    expect(find.text(_sv.shoppingHaveAtHomeFailed('Gul lök')), findsOneWidget);
    expect(find.text(_sv.shoppingNowInPantry('Gul lök')), findsNothing);
    expect(find.text(_sv.commonUndo), findsNothing);
    expect(_house('Gul lök'), findsOneWidget);
  });

  group('Ångra', () {
    Future<void> markAndUndo(WidgetTester tester) async {
      await pump(tester);
      await pressHouse(tester);
      await tester.tap(find.text(_sv.commonUndo));
      await tester.pumpAndSettle();
      verify(() => service.restoreItemsTo('list-vecka', [_onion])).called(1);
      verify(() => checkoff.takeBack(_me, any())).called(1);
    }

    testWidgets('that goes through says nothing more', (tester) async {
      await markAndUndo(tester);

      expect(
        find.text(_sv.shoppingHaveAtHomeUndoChanged('Gul lök')),
        findsNothing,
      );
      expect(
        find.text(_sv.shoppingHaveAtHomeUndoFailed('Gul lök')),
        findsNothing,
      );
    });

    testWidgets('after someone else changed the pantry says that', (
      tester,
    ) async {
      when(() => checkoff.takeBack(any(), any())).thenAnswer(
        (_) async => throw const PantryRowChangedByOtherException(),
      );

      await markAndUndo(tester);

      expect(
        find.text(_sv.shoppingHaveAtHomeUndoChanged('Gul lök')),
        findsOneWidget,
      );
      expect(
        find.text(_sv.shoppingHaveAtHomeUndoFailed('Gul lök')),
        findsNothing,
      );
    });

    testWidgets('that fails says to look at both places', (tester) async {
      when(
        () => checkoff.takeBack(any(), any()),
      ).thenAnswer((_) async => throw StateError('offline'));

      await markAndUndo(tester);

      expect(
        find.text(_sv.shoppingHaveAtHomeUndoFailed('Gul lök')),
        findsOneWidget,
      );
      expect(
        find.text(_sv.shoppingHaveAtHomeUndoChanged('Gul lök')),
        findsNothing,
      );
    });
  });
}
