import 'dart:async';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:flutter/widgets.dart';

/// What "Lägg till vara" gives back: the item to add and, when the app put a
/// slip in its name right, the item as it was typed.
typedef AddedShoppingItem = ({
  UnifiedShoppingItem item,
  UnifiedShoppingItem? typed,
});

/// The receipt after an add, for the personal and the shared list alike:
/// 'La till "mjölk"', where Ångra removes the row, or '"mjökl" blev Mjölk',
/// where Ångra puts back what was typed (mockup approved by Malin
/// 2026-12-24).
abstract final class AddedItemNotice {
  static void show(
    BuildContext context,
    AddedShoppingItem added, {
    required Future<bool> Function() remove,
    required Future<bool> Function(UnifiedShoppingItem typed) putBack,
  }) {
    final (:item, :typed) = added;
    final l10n = context.l10n;
    // The view can be gone when the undo has failed.
    final notices = CapturedSnackBars.capture(context);
    final failure = typed == null
        ? l10n.shoppingItemRemoveError(item.name)
        : l10n.shoppingCouldNotUpdateItem(item.name);
    SnackBarUtils.showUndo(
      context,
      typed == null
          ? l10n.shoppingItemAdded(item.name)
          : l10n.itemNameCorrected(typed.name, item.name),
      onUndo: () => unawaited(
        (typed == null ? remove() : putBack(typed)).then((ok) {
          if (!ok) notices.showFailure(what: failure);
        }),
      ),
    );
  }
}
