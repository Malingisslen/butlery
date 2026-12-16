// "Egna saker": while the household list exists, the default personal list is
// shown under that name; the stored name is untouched.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_list_display_name.dart';

import '../../../infrastructure/factories/shopping_list_factory.dart';

void main() {
  final l10n = AppLocalizationsSv();
  final household = ShoppingListFactory.build(
    id: UnifiedShoppingList.householdListId,
    name: 'Hushållets lista',
    type: ListType.household,
  );
  final defaultList = ShoppingListFactory.build(id: 'p', name: 'Inköpslista');
  final other = ShoppingListFactory.build(id: 'o', name: 'Fest på lördag');

  test('default personal list reads Egna saker beside a household list', () {
    expect(
      shoppingListDisplayName(l10n, defaultList, [household, defaultList]),
      'Egna saker',
    );
    expect(defaultList.name, 'Inköpslista');
  });

  test('without a household list the name is unchanged', () {
    expect(
      shoppingListDisplayName(l10n, defaultList, [defaultList]),
      'Inköpslista',
    );
  });

  test('other personal lists and the household list keep their names', () {
    final all = [household, defaultList, other];
    expect(shoppingListDisplayName(l10n, other, all), 'Fest på lördag');
    expect(shoppingListDisplayName(l10n, household, all), 'Hushållets lista');
  });
}
