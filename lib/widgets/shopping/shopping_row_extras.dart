// lib/widgets/shopping/shopping_row_extras.dart
//
// What a shopping row says under its name (BUT-2485): row 2, the grey
// `amount · dishes`, and row 3, the badge row. The grammar is the plan's
// section 1; this file is the one place it is decided, so the personal and
// the shared list cannot drift apart.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/buy_later.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// The one badge of row 3: a short label, with a glyph for all but advice.
@immutable
class ShoppingRowBadge {
  const ShoppingRowBadge({
    required this.label,
    this.icon,
    this.warning = false,
  });

  /// Null for advice: the label alone, in the text's own colour (BUT-2545).
  final IconData? icon;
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
  ///
  /// [week] is the week the row is for (see [BuyLater.weekOfRow]); without one
  /// there is no "buy later" badge.
  static ShoppingRowExtras? of(
    BuildContext context,
    UnifiedShoppingItem item, {
    String? week,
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
    return ShoppingRowExtras(line: line, badge: _badgeFor(l10n, item, week));
  }

  /// At most one badge: what the row is bought instead of goes ahead of the
  /// pantry mark, and that ahead of "buy later".
  static ShoppingRowBadge? _badgeFor(
    AppLocalizations l10n,
    UnifiedShoppingItem item,
    String? week,
  ) {
    if (item.origins?.insteadOf case final original?) {
      return item.bought
          ? null
          : ShoppingRowBadge(
              icon: ButleryIcons.swapHorizontal,
              label: l10n.shoppingRowInsteadOf(original),
            );
    }
    // A row saved with the old "Kanske hemma" mark shows no badge for it.
    if (item.pantryMark == ShoppingRowPantryMark.checkDate) {
      return ShoppingRowBadge(
        icon: ButleryIcons.clock,
        label: l10n.shoppingMergeMarkCheckDate,
        warning: true,
      );
    }
    final today = clock.now();
    final later = BuyLater.of(item, week: week, today: today);
    return later == null
        ? null
        : ShoppingRowBadge(
            label: l10n.shoppingRowBuyLater(
              shoppingDayText(l10n, later.first, today),
            ),
          );
  }
}

/// A day ahead of [today] as the "buy later" texts name it: the weekday
/// within six days, from there with the date, since the day a week ahead has
/// today's weekday.
String shoppingDayText(AppLocalizations l10n, DateTime day, DateTime today) {
  final away = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  return away < 7
      ? DateFormat.EEEE(l10n.localeName).format(day)
      : ContextualTimeFormatter.shortDateWithWeekday(
          day,
          localeName: l10n.localeName,
        );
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
    final icon = badge?.icon;
    final badgeStyle = badge != null && icon == null
        ? AppTextStyles.captionBold
        : AppTextStyles.captionBase;
    final badgeColor = badge == null || icon == null
        ? cs.onSurface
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
                if (icon != null) ...[
                  ButleryIcon(
                    icon,
                    size: MediaQuery.textScalerOf(
                      context,
                    ).scale(AppDimensions.iconSizeS),
                    color: badgeColor,
                  ),
                  const SizedBox(width: AppDimensions.space4),
                ],
                Expanded(
                  child: WholeWordText(
                    badge.label,
                    style: badgeStyle.copyWith(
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
