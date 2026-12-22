/// Pantry item list tile used inside each section of [PantryView], plus
/// its expiry status badge.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/badges/unified_badge.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/pantry/pantry_selection_manager.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/add_pantry_item_sheet.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

class PantryItemCard extends StatelessWidget {
  const PantryItemCard({super.key, required this.item, this.compact = false});

  final PantryItem item;

  /// The one-line row inside "Går ut snart": name and amount, with the
  /// expiry text at the end. It behaves as the full row does.
  final bool compact;

  static const stapleBadgeKey = ValueKey('pantry-staple-badge');

  /// When the row was last changed, per content-style-guide.md:34-36:
  /// relative only for the latest days (`nu` · `5 min sedan` · `i dag 14:02`
  /// · `i går`), then the date (`9 juli`, with the year when it is not this
  /// year). Clock times are 24-hour with a colon (content-style-guide.md:30).
  static String changedLabel(
    AppLocalizations l10n,
    DateTime changedAt,
    DateTime now,
  ) {
    final at = changedAt.toLocal();
    final local = now.toLocal();
    final age = local.difference(at);
    if (age.inMinutes < 1) return l10n.pantryItemChangedNow;
    if (age.inHours < 1) return l10n.pantryItemChangedMinutesAgo(age.inMinutes);
    final today = DateTime(local.year, local.month, local.day);
    final day = DateTime(at.year, at.month, at.day);
    if (day == today) {
      final time =
          '${at.hour.toString().padLeft(2, '0')}:'
          '${at.minute.toString().padLeft(2, '0')}';
      return l10n.pantryItemChangedToday(time);
    }
    if (day == today.subtract(const Duration(days: 1))) {
      return l10n.pantryItemChangedYesterday;
    }
    final date = at.year == local.year
        ? DateFormat.MMMMd(l10n.localeName).format(at)
        : DateFormat.yMMMMd(l10n.localeName).format(at);
    return l10n.pantryItemChangedOn(date);
  }

  // An unknown amount says "har hemma" (Q5-03 = B, produktbeslut 2026-09-24),
  // never a unit on its own, with or without a change time.
  String _amount(BuildContext context) => item.isStaple
      ? context.l10n.pantryStapleAmount
      : item.quantity == null
      ? context.l10n.pantryItemAmountUnknown
      : '${item.formattedQuantity} ${item.unit}'.trim();

  /// The line under the name: the amount, and when the row last changed.
  String _metaLine(BuildContext context) {
    final amount = _amount(context);
    final changedAt = item.updatedAt;
    if (changedAt == null) return amount;
    final changed = changedLabel(context.l10n, changedAt, clock.now());
    return amount.isEmpty ? changed : '$amount · $changed';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final viewModel = context.read<PantryViewModel>();
    final selection = context.watch<PantrySelectionManager>();
    final selectionMode = selection.isSelectionMode;
    final selected = selection.isSelected(item.id);

    // Captured BEFORE dismissal: onDismissed fires after the row's element
    // is deactivated, so context lookups there would hit a dead element.
    final undo = UndoSnackBar.capture(context);
    final removedMessage = context.l10n.pantryItemRemovedUndoMessage(
      item.ingredientName,
    );

    // BUT-948: in selection mode tap toggles and long-press is a no-op (already
    // selecting); otherwise tap edits and long-press enters selection.
    final tappable = Semantics(
      label: selectionMode
          ? context.l10n.a11yPantrySelectItem
          : context.l10n.a11yPantryEditItem,
      button: true,
      selected: selectionMode ? selected : null,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: selected ? PressSurface.raised : PressSurface.base,
          child: InkWell(
            onTap: selectionMode
                ? () => selection.toggleSelection(item.id)
                : () => _showEditSheet(context, viewModel),
            onLongPress: selectionMode
                ? null
                : () => selection.enterSelectionMode(item.id),
            child: Ink(
              color: selected ? cs.primaryContainer : null,
              child: compact
                  ? _buildCompactRow(
                      context,
                      cs,
                      selectionMode: selectionMode,
                      selected: selected,
                    )
                  : _buildRow(
                      context,
                      cs,
                      selectionMode: selectionMode,
                      selected: selected,
                    ),
            ),
          ),
        ),
      ),
    );

    // No swipe-to-delete while selecting — the bulk bar owns deletion then.
    if (selectionMode) return tappable;

    return Dismissible(
      key: ValueKey('pantry-${item.id}'),
      direction: DismissDirection.endToStart,
      // BUT-954: pantry rows are the reversible-destructive class — a row is
      // trivially recreatable, so swipe deletes without a confirm dialog and
      // the snackbar's "Ångra" restores it. (Rule: ui-conventions.md →
      // "Destructive-action confirmation".)
      onDismissed: (_) => _removeWithUndo(
        viewModel,
        undo: undo,
        message: removedMessage,
      ),
      background: Container(
        color: cs.error,
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space24,
        ),
        child: ButleryIcon(ButleryIcons.trash2, color: cs.onError),
      ),
      child: tappable,
    );
  }

  Widget _buildRow(
    BuildContext context,
    ColorScheme cs, {
    required bool selectionMode,
    required bool selected,
  }) {
    final stackBadge = isLargeText(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space24,
        vertical: AppDimensions.space16,
      ),
      // A chosen row is surface.selected, never a 12 % ink tint, and the
      // hairline is border.subtle itself, never faded (enhet-3 valda
      // tonplattor pantry_item_card.dart:102; tokens.json:40-53). The
      // primaryContainer / outlineVariant slots carry those tokens in both
      // schemes.
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant,
            width: AppDimensions.borderWidthStandard,
          ),
        ),
      ),
      child: Row(
        children: [
          if (selectionMode) ..._selectionMark(cs, selected),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.ingredientName,
                  style: AppTextStyles.bodyLargeBold,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppDimensions.space4),
                Text(
                  _metaLine(context),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                // Large text: the badge sits under the amount, where it
                // cannot squeeze the amount into a column a letter wide.
                if (_hasBadge && stackBadge) ...[
                  const SizedBox(height: AppDimensions.space8),
                  _badge(context),
                ],
              ],
            ),
          ),
          if (_hasBadge && !stackBadge) ...[
            const SizedBox(width: AppDimensions.space8),
            _badge(context),
          ],
        ],
      ),
    );
  }

  List<Widget> _selectionMark(ColorScheme cs, bool selected) => [
    ButleryIcon(
      selected ? ButleryIcons.circleCheck : ButleryIcons.circle,
      color: selected ? cs.onSurface : cs.onSurfaceVariant,
      size: AppDimensions.iconSizeM,
    ),
    const SizedBox(width: AppDimensions.space16),
  ];

  Widget _buildCompactRow(
    BuildContext context,
    ColorScheme cs, {
    required bool selectionMode,
    required bool selected,
  }) {
    final name = Wrap(
      spacing: AppDimensions.space4,
      children: [
        Text(item.ingredientName, style: AppTextStyles.bodyLarge),
        Text(_amount(context), style: AppTextStyles.bodyLarge),
      ],
    );
    final expired = item.expiryStatus == PantryExpiryStatus.expired;
    final expiry = item.isStaple
        ? _badge(context)
        : item.expiryDate == null
        ? null
        : Text(
            _ExpiryBadge(item: item).statusOf(context).$2,
            textAlign: isLargeText(context) ? null : TextAlign.end,
            style: AppTextStyles.bodyMedium.copyWith(
              color: expired ? cs.error : cs.onSurfaceVariant,
            ),
          );
    return Container(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      child: Row(
        children: [
          if (selectionMode) ..._selectionMark(cs, selected),
          if (expiry == null)
            Expanded(child: name)
          // Large text: the expiry goes under the name, so neither is
          // squeezed into a column a letter wide.
          else if (isLargeText(context))
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  const SizedBox(height: AppDimensions.space4),
                  expiry,
                ],
              ),
            )
          else ...[
            Expanded(child: name),
            const SizedBox(width: AppDimensions.space8),
            Flexible(child: expiry),
          ],
        ],
      ),
    );
  }

  bool get _hasBadge => item.isStaple || item.expiryDate != null;

  // A staple is never deducted or bought, so its date would say nothing.
  Widget _badge(BuildContext context) => item.isStaple
      ? UnifiedBadge.status(
          key: PantryItemCard.stapleBadgeKey,
          label: context.l10n.pantryStapleBadge,
          tone: BadgeTone.neutral,
        )
      : _ExpiryBadge(item: item);

  Future<void> _removeWithUndo(
    PantryViewModel viewModel, {
    required UndoSnackBar undo,
    required String message,
  }) async {
    await viewModel.removeItem(item.id);
    // A failed delete leaves the row in place; Ångra would restore a copy.
    if (viewModel.hasError) return;
    undo.show(message, onUndo: () => viewModel.restoreItem(item));
  }

  void _showEditSheet(BuildContext context, PantryViewModel viewModel) {
    showButlerySheet<void>(
      context: context,
      builder: (sheetContext) => ChangeNotifierProvider<PantryViewModel>.value(
        value: viewModel,
        child: AddPantryItemSheet(existingItem: item),
      ),
    );
  }
}

class _ExpiryBadge extends StatelessWidget {
  const _ExpiryBadge({required this.item});

  final PantryItem item;

  @override
  Widget build(BuildContext context) {
    final (tone, text) = statusOf(context);
    return UnifiedBadge.status(label: text, tone: tone);
  }

  (BadgeTone, String) statusOf(BuildContext context) {
    final l10n = context.l10n;
    return switch (item.expiryStatus) {
      PantryExpiryStatus.expired => (
        BadgeTone.danger,
        l10n.pantryExpiryExpired,
      ),
      PantryExpiryStatus.expiringSoon => (
        BadgeTone.warning,
        _expiringSoonLabel(context, item.daysUntilExpiry ?? 0),
      ),
      PantryExpiryStatus.fresh => (
        BadgeTone.success,
        _freshLabel(context, item.expiryDate!),
      ),
    };
  }

  String _expiringSoonLabel(BuildContext context, int days) {
    final l10n = context.l10n;
    if (days <= 0) return l10n.pantryExpiryToday;
    return l10n.pantryExpiryInDays(days);
  }

  String _freshLabel(BuildContext context, DateTime date) {
    final day = DateFormat.MMMMd(context.l10n.localeName).format(date);
    return '${context.l10n.pantryExpiryLabel} $day';
  }
}
