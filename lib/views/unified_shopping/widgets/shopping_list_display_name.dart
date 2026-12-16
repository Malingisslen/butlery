// lib/views/unified_shopping/widgets/shopping_list_display_name.dart

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';

/// The name a list is shown under. While the household's shared list exists,
/// the person's default personal list (stored under the app's generic
/// "Inköpslista" name) reads "Egna saker" so the two are not confused. The
/// stored name stays as it is.
String shoppingListDisplayName(
  AppLocalizations l10n,
  UnifiedShoppingList list,
  Iterable<UnifiedShoppingList> allLists,
) {
  if (!list.isPersonal || !allLists.any((l) => l.isHousehold)) {
    return list.name;
  }
  final isDefaultName =
      list.name.trim().toLowerCase() == l10n.shoppingList.toLowerCase();
  return isDefaultName ? l10n.shoppingOwnItemsListName : list.name;
}
