import 'dart:async';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:flutter/widgets.dart';

/// What "Lägg till vara" in the pantry gives back: the row that was added and,
/// when the app put a slip in its name right, the name as it was typed.
typedef AddedPantryItem = ({PantryItem item, String? typed});

/// The receipt after an add, the same as the shopping list's (mockup approved
/// by Malin 2026-12-24): Ångra removes the row, or puts back what was typed.
abstract final class PantryAddedNotice {
  static void show(
    BuildContext context,
    PantryViewModel viewModel,
    AddedPantryItem added,
  ) {
    final (:item, :typed) = added;
    final l10n = context.l10n;
    // The view can be gone when the undo has failed.
    final notices = CapturedSnackBars.capture(context);
    final failure = typed == null
        ? l10n.pantryRemoveItemFailed
        : l10n.pantryItemUpdateFailed;
    Future<void> undo() async {
      final ok = typed == null
          ? await viewModel.undoAdd(item)
          : await viewModel.putBackName(item, typed);
      if (!ok) notices.showFailure(what: failure);
    }

    SnackBarUtils.showUndo(
      context,
      typed == null
          ? l10n.shoppingItemAdded(item.ingredientName)
          : l10n.itemNameCorrected(typed, item.ingredientName),
      onUndo: () => unawaited(undo()),
    );
  }
}
