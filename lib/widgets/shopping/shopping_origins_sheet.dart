// lib/widgets/shopping/shopping_origins_sheet.dart
//
// "Till de här rätterna" (BUT-2485): the dishes a shopping row is for, one
// line per placement. The recipe name is text only: no access-checked way to
// open a recipe from a list row exists yet, and on a shared list the recipe
// may be someone else's.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/buy_later.dart';
import 'package:butlery/widgets/shopping/shopping_row_extras.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// Opens the sheet for [item]; does nothing for a row without dishes. [week]
/// is the week the row is for, as the row itself was given it.
Future<void> showShoppingOriginsSheet(
  BuildContext context,
  UnifiedShoppingItem item, {
  String? week,
}) {
  final origins = item.origins;
  if (origins == null || origins.entries.isEmpty) return Future.value();
  return showButlerySheet<void>(
    context: context,
    builder: (_) => ShoppingOriginsSheet(
      name: item.name,
      origins: origins,
      later: BuyLater.of(item, week: week, today: clock.now()),
    ),
  );
}

class ShoppingOriginsSheet extends StatelessWidget {
  const ShoppingOriginsSheet({
    required this.name,
    required this.origins,
    this.later,
    super.key,
  });

  final String name;
  final ShoppingItemOrigins origins;

  /// Set only when the food should wait: the sheet then says why and when.
  final BuyLater? later;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final later = this.later;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySheetHeader(
            title: l10n.shoppingOriginsSheetTitle,
            subtitle: l10n.shoppingOriginsSheetSubtitle(
              toBeginningOfSentenceCase(name),
              origins.dishCount,
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
          if (later != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space16,
                0,
                AppDimensions.space16,
                AppDimensions.space12,
              ),
              child: Text(
                _advice(l10n, later),
                style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
              ),
            ),
          ButlerySheetCard(
            rows: [
              for (final entry in origins.entries)
                ButleryItemRow(
                  title: entry.recipeName,
                  subtitle: _when(l10n, entry),
                  trailing: _amount(entry.amount, entry.unit),
                ),
              for (final extra in origins.extraAmounts)
                ButleryItemRow(
                  title: l10n.shoppingOriginsExtraAmount,
                  trailing: _amount(extra.amount, extra.unit),
                ),
            ],
          ),
          if (origins.more > 0)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
                vertical: AppDimensions.space12,
              ),
              child: Text(
                l10n.shoppingOriginsMore(origins.more),
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: AppDimensions.space16),
        ],
      ),
    );
  }

  static String _advice(AppLocalizations l10n, BuyLater later) {
    final day = shoppingDayText(l10n, later.buyFrom, clock.now());
    final buy = later.freezes
        ? l10n.shoppingOriginsBuyFromOrFreeze(day)
        : l10n.shoppingOriginsBuyFrom(day);
    return '${l10n.shoppingOriginsKeeps(later.days)} $buy';
  }

  static Widget? _amount(double? amount, String unit) {
    if (amount == null) return null;
    final text = UnifiedShoppingItem(
      name: '',
      amount: amount,
      unit: unit,
      category: '',
    ).quantityText;
    return text.isEmpty ? null : Text(text);
  }

  String _when(AppLocalizations l10n, ShoppingItemOrigin entry) {
    final day = entry.day;
    if (day == null) return l10n.shoppingOriginsNoDay;
    final dayName =
        _laterDate(day, entry.week ?? origins.week, l10n.localeName) ??
        _dayName(day, l10n.localeName);
    return switch (entry.meal) {
      ShoppingOriginMeal.lunchbox => l10n.shoppingOriginsDayLunchbox(dayName),
      ShoppingOriginMeal.lunch => l10n.shoppingOriginsDayMeal(
        dayName,
        l10n.weeklyMenuListMealLunch,
      ),
      ShoppingOriginMeal.middag => l10n.shoppingOriginsDayMeal(
        dayName,
        l10n.weeklyMenuListMealMiddag,
      ),
      ShoppingOriginMeal.ovrigt => l10n.shoppingOriginsDayMeal(
        dayName,
        l10n.shoppingOriginsMealOther,
      ),
      null => dayName,
    };
  }

  /// The date where the weekday alone would be read as the week before: a dish
  /// in a later week than the first one sent to the list with it.
  String? _laterDate(DayOfWeek day, String? week, String locale) {
    final first = origins.sent?.from;
    if (week == null || first == null || week.compareTo(first) <= 0) {
      return null;
    }
    final monday = IsoWeekUtils.weekStartOfKey(week);
    if (monday == null) return null;
    return _capitalised(
      ContextualTimeFormatter.shortDateWithWeekday(
        DateTime(monday.year, monday.month, monday.day + day.index),
        localeName: locale,
      ),
    );
  }

  // 2024-01-01 was a Monday.
  static String _dayName(DayOfWeek day, String locale) => _capitalised(
    DateFormat.EEEE(locale).format(DateTime(2024, 1, 1 + day.index)),
  );

  static String _capitalised(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}
