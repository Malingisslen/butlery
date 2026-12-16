/// Del 4: household members read and write the household's list; its
/// sharing is not managed in the app.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/permissions/shopping_permission_module.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _me = 'member-1';

UnifiedShoppingList _list(String id, ListType type, {String owner = 'hh1'}) =>
    UnifiedShoppingList(
      id: id,
      name: id,
      ownerId: owner,
      ownerDisplayName: '',
      type: type,
    );

void main() {
  late MockUnifiedShoppingService shopping;
  String? userId;

  ShoppingPermissionModule module() => ShoppingPermissionModule(
    shoppingService: shopping,
    getCurrentUserId: () => userId,
  );

  setUp(() {
    userId = _me;
    shopping = MockUnifiedShoppingService();
    shopping.setShoppingState(
      lists: [
        _list(UnifiedShoppingList.householdListId, ListType.household),
        _list('someone-elses', ListType.personal, owner: 'other'),
      ],
    );
  });

  test('a signed-in member can view and edit the household list although '
      'they own nothing on it', () {
    final m = module();

    expect(m.canViewShoppingList(UnifiedShoppingList.householdListId), isTrue);
    expect(m.canEditShoppingList(UnifiedShoppingList.householdListId), isTrue);
  });

  test('nobody manages the household list\'s sharing', () {
    expect(
      module().canManageShoppingList(UnifiedShoppingList.householdListId),
      isFalse,
    );
  });

  test('the household grant does not leak to another person\'s list', () {
    final m = module();

    expect(m.canViewShoppingList('someone-elses'), isFalse);
    expect(m.canEditShoppingList('someone-elses'), isFalse);
  });

  test('a stored list typed household under another id does not give a '
      'view-only member the edit button', () {
    const forgedId = 'forged-household';
    shopping.setShoppingState(
      lists: [
        UnifiedShoppingList(
          id: forgedId,
          name: forgedId,
          ownerId: 'other',
          ownerDisplayName: '',
          type: ListType.household,
          memberPermissions: const {_me: SharedListPermission.view},
        ),
      ],
    );
    final m = module();

    expect(m.canEditShoppingList(forgedId), isFalse);

    userId = 'other';
    expect(m.canEditShoppingList(forgedId), isTrue);
  });

  test('a signed-out person gets nothing, the household list included', () {
    userId = null;
    final m = module();

    expect(m.canViewShoppingList(UnifiedShoppingList.householdListId), isFalse);
    expect(m.canEditShoppingList(UnifiedShoppingList.householdListId), isFalse);
  });

  test('a household list the service no longer holds grants nothing', () {
    shopping.setShoppingState(lists: const []);

    expect(
      module().canEditShoppingList(UnifiedShoppingList.householdListId),
      isFalse,
    );
  });
}
