import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/collaborative_shopping/shopping_item_operations_manager.dart'
    show ClaimOutcome, ClaimResult;
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';
import 'package:butlery/widgets/shopping/shopping_origins_sheet.dart';
import 'package:butlery/widgets/shopping/shopping_row.dart';
import 'package:butlery/widgets/shopping/shopping_row_extras.dart';
import 'package:flutter/material.dart';

class CollaborativeItemCard extends StatelessWidget {
  final UnifiedShoppingItem item;
  final bool isCompleted;
  final bool greyed;
  final CollaborativeShoppingViewModel viewModel;
  final Function(String itemId) onToggleItem;

  /// "Välj": the row is picked instead of ticked, and offers no claim.
  final bool selectionMode;
  final bool selected;
  final ValueChanged<String>? onSelect;

  const CollaborativeItemCard({
    super.key,
    required this.item,
    required this.isCompleted,
    required this.greyed,
    required this.viewModel,
    required this.onToggleItem,
    this.selectionMode = false,
    this.selected = false,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final uid = viewModel.currentUserId;
    final isMine =
        item.assignedToUserId != null &&
        item.assignedToUserId == uid &&
        !isCompleted;
    final isClaimableByMe =
        !isCompleted && item.assignedToUserId == null && viewModel.canEdit;
    final canRelease = isMine && viewModel.canEdit;
    final extras = ShoppingRowExtras.of(context, item);

    return KeyedSubtree(
      key: ValueKey('collab-item-${item.id}'),
      child: _maybeWrapSwipe(
        context: context,
        isClaimableByMe: isClaimableByMe && !selectionMode,
        canRelease: canRelease && !selectionMode,
        child: ShoppingRow(
          extras: extras,
          onShowDetails: extras == null
              ? null
              : () => showShoppingOriginsSheet(context, item),
          name: item.name,
          amount: item.quantityText,
          note: item.note,
          checked: item.bought,
          muted: greyed,
          below: shoppingDietaryHintsBelow(
            context,
            item,
            completed: item.bought,
          ),
          selectionMode: selectionMode,
          selected: selected,
          onTap: selectionMode
              ? () => onSelect?.call(item.id)
              : viewModel.canView
              ? () => onToggleItem(item.id)
              : null,
          semanticLabel: item.displayText,
          trailing: _buildTrailing(context),
        ),
      ),
    );
  }

  /// Wrap the tile in a Dismissible for swipe-right-to-claim on mobile.
  /// confirmDismiss returns false so the row snaps back; we trigger the
  /// claim/unclaim call via the confirm hook.
  Widget _maybeWrapSwipe({
    required BuildContext context,
    required bool isClaimableByMe,
    required bool canRelease,
    required Widget child,
  }) {
    if (!isClaimableByMe && !canRelease) return child;
    final cs = Theme.of(context).colorScheme;
    final label = canRelease ? context.l10n.lamnaTillbaka : context.l10n.tarJag;
    final background = Container(
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space16),
      color: cs.primaryContainer,
      child: Text(label, style: AppTextStyles.bodyBold),
    );
    return Dismissible(
      key: ValueKey('swipe-${item.id}'),
      direction: DismissDirection.startToEnd,
      background: background,
      confirmDismiss: (_) async {
        await _handleClaimAction(context, release: canRelease);
        return false;
      },
      child: child,
    );
  }

  /// Who takes the row, or the offer to. A bought row names who bought it.
  Widget? _buildTrailing(BuildContext context) {
    final l10n = context.l10n;
    final String? who;
    if (item.bought) {
      who = knownStoredName(item.purchasedByDisplayName);
    } else if (item.assignedToUserId == null) {
      return viewModel.canEdit && !selectionMode
          ? ButleryTextButton(
              onPressed: () => _handleClaimAction(context, release: false),
              label: l10n.tarJag,
            )
          : null;
    } else if (item.assignedToUserId == viewModel.currentUserId) {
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

  Future<void> _handleClaimAction(
    BuildContext context, {
    required bool release,
  }) async {
    final result = release
        ? await viewModel.unclaimItem(item.id)
        : await viewModel.claimItem(item.id);
    if (!context.mounted) return;
    _maybeShowSnackBar(context, result);
  }

  void _maybeShowSnackBar(BuildContext context, ClaimResult result) {
    if (result.outcome != ClaimOutcome.conflict) return;
    final name = storedNameOr(
      result.conflictingDisplayName,
      context.l10n.shoppingUnknownUser,
    );
    // Informs, never Ångra.
    SnackBarUtils.showInfo(context, context.l10n.nagonAnnanTogDen(name));
  }
}
