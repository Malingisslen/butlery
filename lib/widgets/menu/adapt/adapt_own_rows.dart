/// "Välj själv": a row per food of the dish, and the amount of a swapped one.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/by_food_sheet.dart';

/// The rows of one card; the caller listens to [vm].
class AdaptOwnRows extends StatelessWidget with ButleryFullBleedRow {
  const AdaptOwnRows({required this.vm, super.key});

  final AdaptDishViewModel vm;

  @override
  Widget build(BuildContext context) {
    final rows = vm.rows;
    if (rows == null) return ButleryItemRow(title: context.l10n.adaptReading);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows) ...[
          _foodRow(context, row),
          if (vm.ownOn(row.index) != null && vm.canStep(row.index))
            _amountRow(context, row),
        ],
      ],
    );
  }

  Widget _foodRow(BuildContext context, SwappableRow row) {
    final own = vm.ownOn(row.index);
    final original = vm.recipe.core.ingredients[row.index];
    final written = own == null ? original : vm.partAt(row.index, original);
    final now = own == null ? written : vm.partAt(row.index, own.row);
    return ButleryItemRow(
      key: ValueKey('adapt-own-row-${row.index}'),
      title: now,
      subtitle: own == null
          ? null
          : context.l10n.weeklyMenuChoiceNote('', lowered(written)).trim(),
      showChevron: true,
      semanticLabel: '${context.l10n.a11yAdaptSwapFood(row.food)}, $now',
      excludeTitleSemantics: true,
      onTap: () => showByFoodSheet(context, vm: vm, row: row),
    );
  }

  Widget _amountRow(BuildContext context, SwappableRow row) {
    final l10n = context.l10n;
    final own = vm.ownOn(row.index)!;
    final shown = vm.partAt(row.index, own.row);
    final food = foodNameOfLine(shown) ?? own.name;
    // As the row writes it, so the two never differ ("2 ½ dl").
    final at = shown.indexOf(food);
    final amount = at <= 0 ? '' : shown.substring(0, at).trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        0,
        AppDimensions.space16,
        AppDimensions.space8,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppDimensions.space8,
        runSpacing: AppDimensions.space4,
        children: [
          Text(l10n.adaptAmount, style: AppTextStyles.bodyMedium),
          BoxedStepper(
            fewerKey: ValueKey('adapt-fewer-${row.index}'),
            moreKey: ValueKey('adapt-more-${row.index}'),
            value: Text(amount, style: AppTextStyles.bodyBold),
            fewerLabel: l10n.a11yAdaptFewer(food),
            moreLabel: l10n.a11yAdaptMore(food),
            onFewer: vm.canStepDown(row.index)
                ? () => vm.stepAmount(row.index, up: false)
                : null,
            onMore: () => vm.stepAmount(row.index, up: true),
          ),
        ],
      ),
    );
  }
}
