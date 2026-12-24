import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_format.dart';
import 'package:butlery/widgets/common/buttons/butlery_fact_button.dart';

/// The recipe detail's nutrition entry point, the last fact of the fact row:
/// the calories, or "Näringsvärden" when there are no figures. Follows the
/// portion scaler through [portions].
class RecipeNutritionSection extends StatefulWidget {
  const RecipeNutritionSection({
    super.key,
    required this.recipe,
    required this.portions,
    required this.factRow,
    this.viewModel,
    this.canAnswerFoods = false,
  });

  final Recipe recipe;
  final int portions;

  /// Builds the fact row around the nutrition fact.
  final Widget Function(Widget nutritionFact) factRow;

  /// See [NutritionSheet.canAnswerFoods].
  final bool canAnswerFoods;

  /// Injected by tests; the section owns and disposes its own otherwise.
  final NutritionViewModel? viewModel;

  static const kcalKey = ValueKey('nutrition-fact');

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
    CorrectionTrust.changes.addListener(_onAnswersChanged);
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

  // A household answer about an unknown ingredient decides what it counts as.
  // Before the first summary there is nothing to correct.
  void _onAnswersChanged() {
    if (_vm.summary != null) _vm.refresh();
  }

  void _openSheet() => showNutritionSheet(
    context,
    viewModel: _vm,
    canAnswerFoods: widget.canAnswerFoods,
  );

  @override
  void dispose() {
    CorrectionTrust.changes.removeListener(_onAnswersChanged);
    _userService.removeListener(_onProfileChanged);
    if (widget.viewModel == null) _vm.dispose();
    super.dispose();
  }

  // Null while there is nothing trustworthy to say in a number.
  String? _kcalLabel(BuildContext context) {
    final summary = _vm.summary;
    final values = _vm.stripValues;
    if (summary == null ||
        summary.countableLines == 0 ||
        !summary.isReliable ||
        values == null) {
      return null;
    }
    final kcal = NutritionFormat.number(context, values.kcal, kcal: true);
    return _vm.stripBasis == NutritionBasis.perPortion
        ? context.l10n.nutritionFactKcal(kcal)
        : context.l10n.nutritionFactKcalWhole(kcal);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final l10n = context.l10n;
        final kcal = _kcalLabel(context);
        return widget.factRow(
          ButleryFactButton(
            key: kcal == null ? null : RecipeNutritionSection.kcalKey,
            style: ButleryFactButtonStyle.open,
            label: kcal ?? l10n.nutritionButton,
            semanticLabel: kcal == null
                ? l10n.nutritionButton
                : l10n.a11yNutritionFact(
                    NutritionFormat.basisPhrase(context, _vm.stripBasis),
                  ),
            onPressed: _openSheet,
          ),
        );
      },
    );
  }
}
