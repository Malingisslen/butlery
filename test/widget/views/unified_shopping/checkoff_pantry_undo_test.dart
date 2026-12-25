// H-39: a check-off that puts something in the pantry says so, with Ångra.
// These tests drive the real UnifiedShoppingView over the real view model;
// the pantry seam is mocked.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/design_states/state_harness.dart';
import '../../../test_support/pantry_receipts.dart';

class _MockCategoryPreferences extends Mock
    implements CategoryPreferencesRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockCheckoffPantryService extends Mock
    implements ShoppingCheckoffPantryService {}

final _sv = AppLocalizationsSv();

const _listId = 'list-vecka';
const _ownerId = 'test-user-123';
final _receipt = createdReceipt();
final _householdReceipt = createdReceipt(household: true);

UserProfile _profile() => UserProfile(
  uid: _ownerId,
  displayName: 'Test User',
  email: 't@example.com',
  joinedAt: DateTime(2024, 1, 1),
  lastActiveAt: DateTime(2024, 1, 1),
);

void _seed(
  MockUnifiedShoppingService service, {
  required bool bought,
  bool household = false,
}) {
  final id = household ? UnifiedShoppingList.householdListId : _listId;
  service.setShoppingState(
    lists: [
      ShoppingListFactory.build(
        id: id,
        name: 'Veckans inköp',
        ownerId: _ownerId,
        type: household ? ListType.household : ListType.personal,
        items: [
          ShoppingListFactory.buildItem(
            id: 'i1',
            name: 'Gul lök',
            category: 'Frukt & grönt',
            bought: bought,
          ),
        ],
      ),
    ],
    activeListId: id,
    currentUserId: _ownerId,
  );
}

void main() {
  late StateEnvironment environment;
  late MockUnifiedShoppingService service;
  late _MockUserService userService;
  late _MockCheckoffPantryService checkoff;
  late bool household;
  late bool bought;

  setUpAll(() {
    registerFallbackValue(ShoppingListFactory.buildItem());
    registerFallbackValue(_receipt);
  });

  setUp(() async {
    environment = await StateEnvironment.setUp(online: true);

    service = MockUnifiedShoppingService();
    household = false;
    bought = false;
    _seed(service, bought: false);
    when(service.loadLists).thenAnswer((_) async {});
    when(service.initialize).thenAnswer((_) async {});
    when(() => service.householdTickCounted(any())).thenReturn(true);
    // The tick lands in the service's state, as the real one does, so the
    // view model sees the row as bought when Ångra comes.
    when(() => service.toggleItemBoughtIn(any(), any())).thenAnswer((_) async {
      bought = !bought;
      _seed(service, bought: bought, household: household);
      return true;
    });
    final repository = _MockCategoryPreferences();
    when(repository.getPreferences).thenAnswer((_) async => null);
    when(
      () => service.categoryPreferences,
    ).thenReturn(ShoppingCategoryPreferencesModule(repository: repository));

    userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(_profile());

    checkoff = _MockCheckoffPantryService();
    when(
      () => checkoff.onItemCheckedOff(
        any(),
        any(),
        wasBought: any(named: 'wasBought'),
      ),
    ).thenAnswer(
      // As the real service: un-ticking (wasBought) puts nothing in.
      (inv) async => inv.namedArguments[#wasBought] == true
          ? null
          : (household ? _householdReceipt : _receipt),
    );
    when(() => checkoff.takeBack(any(), any())).thenAnswer((_) async {});

    TestServiceLocator.registerMock<UnifiedShoppingService>(service);
    TestServiceLocator.registerMock<UserService>(userService);
    TestServiceLocator.registerMock<ShoppingCheckoffPantryService>(checkoff);
    TestServiceLocator.registerMock<UnifiedShoppingViewModel>(
      UnifiedShoppingViewModel(),
    );
  });

  tearDown(() async {
    await environment.tearDown();
  });

  Future<void> tick(WidgetTester tester) async {
    _seed(service, bought: false, household: household);
    setStateSurface(tester);
    await tester.pumpWidget(
      stateApp(mode: Brightness.light, home: const UnifiedShoppingView()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.textContaining('Gul lök'));
    await tester.pumpAndSettle();
  }

  Future<void> tapUndo(WidgetTester tester) async {
    await tester.tap(find.text(_sv.commonUndo));
    await tester.pumpAndSettle();
  }

  testWidgets('a check-off that put something in the pantry says so', (
    tester,
  ) async {
    await tick(tester);

    expect(find.text(_sv.shoppingAddedToPantry), findsOneWidget);
    expect(find.text(_sv.shoppingAddedToHouseholdPantry), findsNothing);
    expect(find.text(_sv.commonUndo), findsOneWidget);
  });

  testWidgets("on the household list it names the household's pantry", (
    tester,
  ) async {
    household = true;

    await tick(tester);

    expect(find.text(_sv.shoppingAddedToHouseholdPantry), findsOneWidget);
    expect(find.text(_sv.shoppingAddedToPantry), findsNothing);
  });

  testWidgets('a check-off that added nothing shows no notice', (tester) async {
    when(
      () => checkoff.onItemCheckedOff(
        any(),
        any(),
        wasBought: any(named: 'wasBought'),
      ),
    ).thenAnswer((_) async => null);

    await tick(tester);

    verify(
      () => checkoff.onItemCheckedOff(
        any(),
        any(that: isA<UnifiedShoppingItem>()),
        wasBought: false,
      ),
    ).called(1);
    expect(find.text(_sv.shoppingAddedToPantry), findsNothing);
    expect(find.text(_sv.commonUndo), findsNothing);
  });

  testWidgets('Ångra takes the item back out and un-ticks the row', (
    tester,
  ) async {
    await tick(tester);

    await tapUndo(tester);

    verify(() => checkoff.takeBack(_ownerId, _receipt)).called(1);
    expect(bought, isFalse);
    expect(find.text(_sv.pantryRestoreChangedByOther), findsNothing);
    expect(find.text(_sv.shoppingPantryUndoFailed), findsNothing);
  });

  testWidgets('a refused Ångra says someone else has changed the pantry and '
      'keeps the tick', (tester) async {
    when(() => checkoff.takeBack(any(), any())).thenAnswer(
      (_) async => throw const PantryRowChangedByOtherException(),
    );
    await tick(tester);

    await tapUndo(tester);

    expect(find.text(_sv.pantryRestoreChangedByOther), findsOneWidget);
    expect(find.text(_sv.shoppingPantryUndoFailed), findsNothing);
    expect(bought, isTrue);
  });

  testWidgets('a failed Ångra says the item is still in the pantry and keeps '
      'the tick', (tester) async {
    when(
      () => checkoff.takeBack(any(), any()),
    ).thenAnswer((_) async => throw StateError('offline'));
    await tick(tester);

    await tapUndo(tester);

    expect(find.text(_sv.shoppingPantryUndoFailed), findsOneWidget);
    expect(find.text(_sv.pantryRestoreChangedByOther), findsNothing);
    expect(bought, isTrue);
  });
}
