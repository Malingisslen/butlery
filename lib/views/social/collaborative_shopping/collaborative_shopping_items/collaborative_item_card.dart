import 'package:butlery/services/shopping/buy_later.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/shopping/shopping_claim_trailing.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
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
    // The household's list is drawn here too; a friends' list gives no week.
    final week = BuyLater.weekOfRow(viewModel.currentList, item);
    final extras = ShoppingRowExtras.of(context, item, week: week);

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
              : () => showShoppingOriginsSheet(context, item, week: week),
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

  Widget? _buildTrailing(BuildContext context) => shoppingClaimTrailing(
    context,
    item,
    currentUserId: viewModel.currentUserId,
    onClaim: viewModel.canEdit && !selectionMode
        ? () => _handleClaimAction(context, release: false)
        : null,
  );

  Future<void> _handleClaimAction(
    BuildContext context, {
    required bool release,
  }) => runShoppingClaim(
    context,
    () =>
        release ? viewModel.unclaimItem(item.id) : viewModel.claimItem(item.id),
  );
}
