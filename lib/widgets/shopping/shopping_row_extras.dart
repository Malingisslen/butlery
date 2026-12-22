// lib/widgets/shopping/shopping_row_extras.dart
//
// What a shopping row says under its name (BUT-2485): row 2, the grey
// `amount · dishes`, and row 3, the badge row. The grammar is the plan's
// section 1; this file is the one place it is decided, so the personal and
// the shared list cannot drift apart.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// The one badge of row 3: a glyph and a short label.
@immutable
class ShoppingRowBadge {
  const ShoppingRowBadge({
    required this.icon,
    required this.label,
    this.warning = false,
  });

  final IconData icon;
  final String label;

  /// The warning tone for a badge that asks the user to act; the default is
  /// the pantry's tertiary tone.
  final bool warning;
}

@immutable
class ShoppingRowExtras {
  const ShoppingRowExtras({required this.line, this.badge});

  /// Row 2, never empty.
  final String line;
  final ShoppingRowBadge? badge;

  /// Null for a row that does not know its dishes: it is drawn as it was
  /// before BUT-2485.
  ///
  /// [showBoughtBy] adds "Köpt av {name}" last in the line when the row knows
  /// who bought it; a row with no dishes then still gets a line.
  static ShoppingRowExtras? of(
    BuildContext context,
    UnifiedShoppingItem item, {
    bool showBoughtBy = false,
  }) {
    final origins = item.origins;
    final l10n = context.l10n;
    final buyer = showBoughtBy
        ? knownStoredName(item.purchasedByDisplayName)
        : null;
    final hasOrigins = origins != null && origins.entries.isNotEmpty;
    if (!hasOrigins && buyer == null) return null;
    final line = [
      item.quantityText,
      if (hasOrigins) shoppingDishLine(l10n, origins),
      if (buyer != null) l10n.shoppingBoughtBy(buyer),
    ].where((part) => part.isNotEmpty).join(' · ');
    return ShoppingRowExtras(line: line, badge: _badgeFor(l10n, item));
  }

  /// At most one badge: what the row is bought instead of goes ahead of the
  /// pantry mark.
  static ShoppingRowBadge? _badgeFor(
    AppLocalizations l10n,
    UnifiedShoppingItem item,
  ) {
    if (item.origins?.insteadOf case final original?) {
      return item.bought
          ? null
          : ShoppingRowBadge(
              icon: ButleryIcons.swapHorizontal,
              label: l10n.shoppingRowInsteadOf(original),
            );
    }
    return switch (item.pantryMark) {
      ShoppingRowPantryMark.maybeAtHome => ShoppingRowBadge(
        icon: ButleryIcons.house,
        label: l10n.shoppingMergeMarkMaybeHome,
      ),
      ShoppingRowPantryMark.checkDate => ShoppingRowBadge(
        icon: ButleryIcons.clock,
        label: l10n.shoppingMergeMarkCheckDate,
        warning: true,
      ),
      null => null,
    };
  }
}

/// The dishes of [origins] for row 2: one or two by name, from three the
/// first two and how many more. Counted by dish, so a dish on two days is
/// one, and a name is never cut.
String shoppingDishLine(AppLocalizations l10n, ShoppingItemOrigins origins) {
  final names = <String>[];
  final seen = <String>{};
  for (final entry in origins.entries) {
    if (seen.add(entry.recipeId)) names.add(entry.recipeName);
  }
  final total = origins.dishCount > names.length
      ? origins.dishCount
      : names.length;
  if (total <= 2) return names.join(', ');
  return l10n.shoppingRowDishesMore(names.take(2).join(', '), total - 2);
}

/// Row 2 and row 3 as text. Wraps whole words and has no line cap and no
/// ellipsis: the amount and the names are what the row is for.
class ShoppingRowDetailLines extends StatelessWidget {
  const ShoppingRowDetailLines({
    required this.extras,
    this.decoration = TextDecoration.none,
    super.key,
  });

  final ShoppingRowExtras extras;
  final TextDecoration decoration;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = AppTextStyles.captionBase.copyWith(
      color: cs.onSurfaceVariant,
      decoration: decoration,
    );
    final badge = extras.badge;
    final badgeColor = badge == null
        ? cs.onSurfaceVariant
        : badge.warning
        ? AppModeColors.textWarning(cs.brightness)
        : cs.tertiary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WholeWordText(extras.line, style: style),
        if (badge != null)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ButleryIcon(
                  badge.icon,
                  size: MediaQuery.textScalerOf(
                    context,
                  ).scale(AppDimensions.iconSizeS),
                  color: badgeColor,
                ),
                const SizedBox(width: AppDimensions.space4),
                Expanded(
                  child: WholeWordText(
                    badge.label,
                    style: style.copyWith(
                      color: badgeColor,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
