import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_strip.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';

/// The recipe detail's nutrition entry point: the optional strip under the fact
/// row, or the "Näringsvärden" link in that row when there is no strip. Follows
/// the portion scaler through [portions].
class RecipeNutritionSection extends StatefulWidget {
  const RecipeNutritionSection({
    super.key,
    required this.recipe,
    required this.portions,
    required this.factRow,
    this.viewModel,
  });

  final Recipe recipe;
  final int portions;

  /// Builds the fact row around the link, null when the strip is drawn.
  final Widget Function(Widget? nutritionLink) factRow;

  /// Injected by tests; the section owns and disposes its own otherwise.
  final NutritionViewModel? viewModel;

  @override
  State<RecipeNutritionSection> createState() => _RecipeNutritionSectionState();
}

class _RecipeNutritionSectionState extends State<RecipeNutritionSection> {
  late final NutritionViewModel _vm;
  late final OwnProfileReader _userService;
  late PortionSize _portionSize;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.get<OwnProfileReader>();
    _portionSize = _currentPortionSize;
    _userService.addListener(_onProfileChanged);
    _vm =
        widget.viewModel ??
        NutritionViewModel(
          recipe: widget.recipe,
          currentPortions: widget.portions,
        );
    _vm.load();
  }

  @override
  void didUpdateWidget(RecipeNutritionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _vm.updatePortions(widget.portions);
    final before = oldWidget.recipe;
    final after = widget.recipe;
    final changed =
        before.id != after.id ||
        before.portions != after.portions ||
        !listEquals(before.ingredients, after.ingredients);
    if (changed) _vm.updateRecipe(after);
  }

  PortionSize get _currentPortionSize =>
      _userService.currentUserProfile?.portionSize ?? PortionSize.normal;

  // The summary reads the portion size when it is computed, so a change made
  // in settings or in the open sheet recomputes it.
  void _onProfileChanged() {
    final now = _currentPortionSize;
    if (now == _portionSize) return;
    _portionSize = now;
    _vm.refresh();
  }

  @override
  void dispose() {
    _userService.removeListener(_onProfileChanged);
    if (widget.viewModel == null) _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_vm, _userService]),
      builder: (context, _) {
        final showStrip =
            _userService.currentUserProfile?.showNutritionStrip ?? false;
        // R-53: the strip when there are figures, else the link in the fact
        // row, so the full values are always one tap away.
        final drawStrip = showStrip && NutritionStrip.draws(_vm);
        final link = drawStrip
            ? null
            : ButleryFactButton(
                style: ButleryFactButtonStyle.open,
                label: context.l10n.nutritionButton,
                semanticLabel: context.l10n.nutritionButton,
                onPressed: () => showNutritionSheet(context, viewModel: _vm),
              );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            widget.factRow(link),
            if (drawStrip)
              NutritionStrip(
                viewModel: _vm,
                onTap: () => showNutritionSheet(context, viewModel: _vm),
              ),
          ],
        );
      },
    );
  }
}
