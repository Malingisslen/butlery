// "Har hemma" on a shopping row (BUT-2491): the answer, and the snackbar with
// Ångra that says which pantry the item went to.
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';

/// [context] must outlive the row, which leaves the list on success.
Future<void> markRowAtHome(
  BuildContext context,
  UnifiedShoppingViewModel viewModel,
  UnifiedShoppingItem item,
  String listId,
) async {
  final l10n = context.l10n;
  final undo = UndoSnackBar.capture(context);
  final notices = CapturedSnackBars.capture(context);
  final marked = await viewModel.markAtHome(item.id, listId: listId);
  if (marked == null) {
    notices.showFailure(what: l10n.shoppingHaveAtHomeFailed(item.name));
    return;
  }
  undo.show(
    marked.receipt.household
        ? l10n.shoppingNowInHouseholdPantry(item.name)
        : l10n.shoppingNowInPantry(item.name),
    onUndo: () => unawaited(
      viewModel.undoMarkAtHome(marked).then((outcome) {
        switch (outcome) {
          case PantryUndoOutcome.done:
            break;
          case PantryUndoOutcome.changedByOther:
            notices.showFailure(
              what: l10n.shoppingHaveAtHomeUndoChanged(item.name),
            );
          case PantryUndoOutcome.failed:
            notices.showFailure(
              what: l10n.shoppingHaveAtHomeUndoFailed(item.name),
            );
        }
      }),
    ),
  );
}
