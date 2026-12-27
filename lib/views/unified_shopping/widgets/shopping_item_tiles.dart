// lib/views/unified_shopping/widgets/shopping_item_tiles.dart
//
// The personal list's rows: ShoppingRow with the item's actions behind a
// long-press sheet and a swipe.

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';
import 'package:butlery/widgets/shopping/shopping_claim_trailing.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/viewmodels/shopping/shopping_selection_manager.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';
import 'package:butlery/widgets/shopping/shopping_item_actions_sheet.dart';
import 'package:butlery/widgets/shopping/shopping_origins_sheet.dart';
import 'package:butlery/widgets/shopping/shopping_row.dart';
import 'package:butlery/widgets/shopping/shopping_row_extras.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';

/// What a row on a shared list needs to say and change who takes it.
class ShoppingRowClaim {
  const ShoppingRowClaim({
    required this.currentUserId,
    this.onClaim,
    this.onRelease,
  });

  final String? currentUserId;
  final VoidCallback? onClaim;

  /// Set only on a row the person takes; offered in the long-press sheet,
  /// since a swipe on this tab edits or deletes.
  final VoidCallback? onRelease;
}

/// Static API surface for shopping item tiles.
///
/// Delegates to [ShoppingItemTile], one [ShoppingRow] per item.
///
/// BUT-403 identifier scheme:
///  - `item-toggle-{index}` on each item row for browser a11y queries
///  - `test-shopping-item-{index}` ValueKey for Flutter widget tests
class ShoppingItemTiles {
  /// Builds the row for [item].
  static Widget buildItemTile(
    BuildContext context,
    UnifiedShoppingItem item,
    bool isCompleted,
    Function(UnifiedShoppingItem) onItemTap,
    Function(UnifiedShoppingItem) onEditItem,
    Function(UnifiedShoppingItem) onDeleteItem, {
    VoidCallback? onMoveToCategory,
    int? visualIndex,
    String? week,
    bool showBoughtBy = false,
    ShoppingRowClaim? claim,
    Future<void> Function()? onHaveAtHome,
  }) {
    return ShoppingItemTile(
      key: ValueKey('shopping-item-${item.id}'),
      item: item,
      isCompleted: isCompleted,
      onItemTap: onItemTap,
      onEditItem: onEditItem,
      onDeleteItem: onDeleteItem,
      onMoveToCategory: onMoveToCategory,
      visualIndex: visualIndex,
      week: week,
      showBoughtBy: showBoughtBy,
      claim: claim,
      onHaveAtHome: onHaveAtHome,
    );
  }

  static Widget buildEmptyState({
    required BuildContext context,
    required String title,
    required String message,
    required IconData icon,
  }) {
    final cs = Theme.of(context).colorScheme;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ButleryIcon(
            icon,
            size: AppDimensions.iconSizeXXXl,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(height: AppDimensions.space16),
          Text(
            title,
            style: AppTextStyles.titleMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppDimensions.space8),
          Text(
            message,
            style: AppTextStyles.bodySmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// One item of the personal list: the shared row, with the item's own
/// actions behind a long-press sheet and a swipe (right edits, left deletes).
class ShoppingItemTile extends StatelessWidget {
  const ShoppingItemTile({
    super.key,
    required this.item,
    required this.isCompleted,
    required this.onItemTap,
    required this.onEditItem,
    required this.onDeleteItem,
    this.onMoveToCategory,
    this.visualIndex,
    this.week,
    this.showBoughtBy = false,
    this.claim,
    this.onHaveAtHome,
  });

  final UnifiedShoppingItem item;
  final bool isCompleted;
  final Function(UnifiedShoppingItem) onItemTap;
  final Function(UnifiedShoppingItem) onEditItem;
  final Function(UnifiedShoppingItem) onDeleteItem;
  final VoidCallback? onMoveToCategory;

  /// BUT-403 — 0-based row index within the visible list, used to build
  /// stable a11y identifiers (`item-toggle-{index}`).
  final int? visualIndex;

  /// The week the row is for; null where "buy later" is never said.
  final String? week;

  /// The household list names who bought a ticked row, last in the grey line.
  final bool showBoughtBy;

  /// Null on lists where nobody takes rows.
  final ShoppingRowClaim? claim;

  /// "Har hemma" (BUT-2491). Null on lists shared with others.
  final Future<void> Function()? onHaveAtHome;

  @override
  Widget build(BuildContext context) {
    // Nullable: a tile rendered outside a selection context (e.g. in isolation
    // tests) simply isn't selectable — it degrades to the plain check-off tile.
    final selection = context.watch<ShoppingSelectionManager?>();
    final selectionMode = selection?.isSelectionMode ?? false;
    final selected = selection?.isSelected(item.id) ?? false;
    final extras = ShoppingRowExtras.of(
      context,
      item,
      week: week,
      showBoughtBy: showBoughtBy && isCompleted,
    );
    final hasOrigins = item.origins?.entries.isNotEmpty == true;

    final row = ShoppingRow(
      extras: extras,
      onShowDetails: extras == null || !hasOrigins
          ? null
          : () => showShoppingOriginsSheet(context, item, week: week),
      name: item.name,
      amount: item.quantityText,
      note: item.note,
      checked: isCompleted,
      below: shoppingDietaryHintsBelow(context, item, completed: isCompleted),
      selectionMode: selectionMode,
      selected: selected,
      semanticIdentifier: visualIndex != null
          ? 'item-toggle-$visualIndex'
          : null,
      tapKey: visualIndex != null
          ? ValueKey('test-shopping-item-$visualIndex')
          : null,
      // BUT-948 exception: long-press opens the item's actions; selecting
      // several is Välj in the top bar. In selection mode tap toggles
      // selection, otherwise it checks the item off.
      onTap: selectionMode
          ? () => selection!.toggleSelection(item.id)
          : () => onItemTap(item),
      onLongPress: selectionMode ? null : () => _openActions(context, extras),
      trailing: _trailing(context, selectionMode),
    );
    return Dismissible(
      key: ValueKey('shopping-swipe-${item.id}'),
      direction: selectionMode
          ? DismissDirection.none
          : DismissDirection.horizontal,
      // The row never leaves the tree here: the callbacks change the list and
      // the list rebuilds without it, so a swipe only triggers the action.
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onEditItem(item);
        } else {
          onDeleteItem(item);
        }
        return false;
      },
      background: const _SwipeBackground(
        alignment: AlignmentDirectional.centerStart,
        icon: ButleryIcons.pencil,
        edit: true,
      ),
      secondaryBackground: const _SwipeBackground(
        alignment: AlignmentDirectional.centerEnd,
        icon: ButleryIcons.trash2,
        edit: false,
      ),
      child: selectionMode
          ? row
          : Semantics(
              customSemanticsActions: {
                CustomSemanticsAction(
                  label: context.l10n.a11yShoppingItemMoreOptions(item.name),
                ): () =>
                    _openActions(context, extras),
              },
              child: row,
            ),
    );
  }

  Widget? _trailing(BuildContext context, bool selectionMode) {
    final claim = this.claim;
    final who = claim == null
        ? null
        : shoppingClaimTrailing(
            context,
            item,
            currentUserId: claim.currentUserId,
            onClaim: selectionMode ? null : claim.onClaim,
          );
    final dot = selectionMode || item.priority <= 3
        ? null
        : _PriorityDot(priority: item.priority);
    final onHaveAtHome = this.onHaveAtHome;
    final house = selectionMode || isCompleted || onHaveAtHome == null
        ? null
        : _HaveAtHomeButton(name: item.name, onPressed: onHaveAtHome);
    // The house keeps the far edge of the row.
    final parts = [?dot, ?who, ?house];
    if (parts.length < 2) return parts.firstOrNull;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppDimensions.space8,
      children: parts,
    );
  }

  Future<void> _openActions(
    BuildContext context,
    ShoppingRowExtras? extras,
  ) async {
    final action = await showShoppingItemActionsSheet(
      context,
      itemName: item.name,
      canMove: onMoveToCategory != null && !isCompleted,
      hasOrigins: item.origins?.entries.isNotEmpty == true,
      canRelease: claim?.onRelease != null,
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case ShoppingItemAction.showOrigins:
        await showShoppingOriginsSheet(context, item, week: week);
      case ShoppingItemAction.release:
        claim?.onRelease?.call();
      case ShoppingItemAction.edit:
        onEditItem(item);
      case ShoppingItemAction.move:
        onMoveToCategory?.call();
      case ShoppingItemAction.delete:
        onDeleteItem(item);
    }
  }
}

/// The house at the end of a row. Busy while the answer is written, so a
/// second tap cannot write it twice.
class _HaveAtHomeButton extends StatefulWidget {
  const _HaveAtHomeButton({required this.name, required this.onPressed});

  final String name;
  final Future<void> Function() onPressed;

  @override
  State<_HaveAtHomeButton> createState() => _HaveAtHomeButtonState();
}

class _HaveAtHomeButtonState extends State<_HaveAtHomeButton> {
  bool _busy = false;

  Future<void> _press() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onPressed();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AppIconButton(
    key: ValueKey('have-at-home-${widget.name}'),
    icon: ButleryIcons.house,
    semanticLabel: context.l10n.a11yShoppingHaveAtHome(widget.name),
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    busy: _busy,
    onPressed: _press,
  );
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.alignment,
    required this.icon,
    required this.edit,
  });

  final AlignmentGeometry alignment;
  final IconData icon;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: edit ? cs.primary : cs.error,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space24),
      child: ButleryIcon(icon, color: edit ? cs.onPrimary : cs.onError),
    );
  }
}

class _PriorityDot extends StatelessWidget {
  const _PriorityDot({required this.priority});

  final int priority;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppDimensions.space4),
      child: ButleryDisc(
        size: AppDimensions.statusDotSize,
        color: priority >= 4 ? cs.onSurface : cs.onSurfaceVariant,
      ),
    );
  }
}
