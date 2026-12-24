// lib/widgets/shopping/shopping_claim_trailing.dart
//
// Who takes a row on a shared list, drawn the same on the list's own view and
// on the Inköp tab.

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/collaborative_shopping/shopping_item_operations_manager.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

/// "Du tar", "Alex tar" or the "Tar jag" button; a bought row names the buyer.
/// A null [onClaim] offers no button.
Widget? shoppingClaimTrailing(
  BuildContext context,
  UnifiedShoppingItem item, {
  required String? currentUserId,
  VoidCallback? onClaim,
}) {
  final l10n = context.l10n;
  final String? who;
  if (item.bought) {
    who = knownStoredName(item.purchasedByDisplayName);
  } else if (item.assignedToUserId == null) {
    return onClaim == null
        ? null
        : ButleryTextButton(onPressed: onClaim, label: l10n.tarJag);
  } else if (item.assignedToUserId == currentUserId) {
    who = l10n.shoppingRowYouTake;
  } else {
    who = l10n.shoppingRowTakes(
      storedNameOr(item.assignedToDisplayName, l10n.shoppingUnknownUser),
    );
  }
  if (who == null) return null;
  // A long name wraps instead of squeezing the item's own name away.
  return ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width / 3,
    ),
    child: Text(
      who,
      textAlign: TextAlign.end,
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Runs a claim or a release and says when it did not go through. Offline the
/// write is queued and counts as through.
Future<void> runShoppingClaim(
  BuildContext context,
  Future<ClaimResult> Function() action,
) async {
  final result = await action();
  if (!context.mounted) return;
  if (result.outcome == ClaimOutcome.error) {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.errorCouldNotUpdateItem,
    );
    return;
  }
  if (result.outcome != ClaimOutcome.conflict) return;
  final name = storedNameOr(
    result.conflictingDisplayName,
    context.l10n.shoppingUnknownUser,
  );
  // Informs, never Ångra.
  SnackBarUtils.showInfo(context, context.l10n.nagonAnnanTogDen(name));
}
