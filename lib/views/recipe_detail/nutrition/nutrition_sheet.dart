import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_amount_sheet.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_food_picker.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_format.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_ingredient_lists.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_unreliable_section.dart';
import 'package:butlery/widgets/common/butlery_segment_switch.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/sheet_notice.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/settings/portion_size_tile.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

Future<void> showNutritionSheet(
  BuildContext context, {
  required NutritionViewModel viewModel,
  bool canAnswerFoods = false,
}) {
  return showButlerySheet<void>(
    context: context,
    builder: (_) => SheetNoticeHost(
      child: NutritionSheet(
        viewModel: viewModel,
        canAnswerFoods: canAnswerFoods,
      ),
    ),
  );
}

/// The full nutrition table for a recipe, per portion or for the whole recipe.
class NutritionSheet extends StatefulWidget {
  const NutritionSheet({
    super.key,
    required this.viewModel,
    this.canAnswerFoods = false,
  });

  final NutritionViewModel viewModel;

  /// Whether the reader may say what an unknown ingredient is; false on a
  /// recipe they have only been shown.
  final bool canAnswerFoods;

  @override
  State<NutritionSheet> createState() => _NutritionSheetState();
}

class _NutritionSheetState extends State<NutritionSheet> {
  bool _showSaved = false;
  String? _savedText;

  String get _savedMessage => _savedText ?? context.l10n.nutritionPickerSaved;

  NutritionViewModel get _vm => widget.viewModel;

  final FocusNode _contentFocus = FocusNode(debugLabel: 'nutrition-content');
  bool? _wasReliable;
  HouseholdAnswersViewModel? _answers;

  @override
  void initState() {
    super.initState();
    if (widget.canAnswerFoods) {
      _answers = HouseholdAnswersViewModel(
        lines: _vm.recipe.core.ingredients,
      );
      unawaited(_answers!.load());
    }
    _wasReliable = _vm.summary?.isReliable;
    _vm.addListener(_onSummaryChanged);
  }

  @override
  void dispose() {
    _vm.removeListener(_onSummaryChanged);
    _answers?.dispose();
    _contentFocus.dispose();
    super.dispose();
  }

  // A fill-in can swap the table for the band or back. The button that was
  // tapped may be gone, so focus moves to the content and the change is spoken.
  void _onSummaryChanged() {
    final reliable = _vm.summary?.isReliable;
    final before = _wasReliable;
    _wasReliable = reliable ?? before;
    if (reliable == null || before == null || reliable == before) return;
    final l10n = context.l10n;
    SemanticsService.sendAnnouncement(
      View.of(context),
      reliable
          ? l10n.a11yNutritionBecameReliable
          : l10n.a11yNutritionBecameUnreliable,
      Directionality.of(context),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _contentFocus.requestFocus();
    });
  }

  void _announceBasis(NutritionBasis basis) {
    final l10n = context.l10n;
    final message = basis == NutritionBasis.perPortion
        ? l10n.a11yNutritionBasisPerPortion
        : (_vm.summary?.basePortions ?? 0) > 0
        ? l10n.a11yNutritionBasisWhole(_vm.currentPortions)
        : l10n.a11yNutritionBasisWholeNoPortions;
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }

  Future<void> _pick(NutritionLine line) async {
    final saved = await showNutritionFoodPicker(
      context,
      viewModel: _vm,
      line: line,
    );
    if (!mounted || saved != true) return;
    setState(() {
      _showSaved = true;
      _savedText = null;
    });
    SemanticsService.sendAnnouncement(
      View.of(context),
      context.l10n.nutritionPickerSaved,
      Directionality.of(context),
    );
  }

  Future<void> _enterAmount(NutritionLine line) async {
    final saved = await showNutritionAmountSheet(
      context,
      viewModel: _vm,
      line: line,
    );
    if (!mounted || saved == null) return;
    final message = saved
        ? context.l10n.nutritionAmountSaved
        : context.l10n.nutritionAmountRemoved;
    setState(() {
      _showSaved = true;
      _savedText = message;
    });
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }

  Future<void> _portionSizeChanged(PortionSize size) async {
    final l10n = context.l10n;
    SemanticsService.sendAnnouncement(
      View.of(context),
      l10n.nutritionPortionSizeChosen(portionSizeLabel(l10n, size)),
      Directionality.of(context),
    );
    await _vm.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Breakpoints.mobileLarge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ButlerySheetHeader(
              title: l10n.nutritionSheetTitle,
            ),
            Flexible(
              child: ListenableBuilder(
                listenable: Listenable.merge([_vm, _answers]),
                builder: (context, _) => _body(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final summary = _vm.summary;
    final values = _vm.values;
    if (summary == null || values == null) {
      return ButlerySheetBody(
        top: AppDimensions.space24,
        child: _vm.hasError
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_vm.error!, textAlign: TextAlign.center),
                  ButleryTextButton(
                    onPressed: _vm.load,
                    label: l10n.commonRetry,
                  ),
                ],
              )
            : SizedBox(
                height: 200,
                child: StateWidget.loading(message: l10n.nutritionLoading),
              ),
      );
    }
    final basis = _vm.basis;
    final reliable = summary.isReliable;
    if (!reliable) _vm.noteUnreliableShown();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: Focus(
        focusNode: _contentFocus,
        skipTraversal: true,
        includeSemantics: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!reliable) ...[
              NutritionUnreliableSection(
                missing: summary.missing,
                answers: _answers,
                notIncluded: summary.notIncluded,
                tooMuchNotIncluded: summary.tooMuchNotIncluded,
                reason: summary.hiddenReason ?? NutritionHiddenReason.missing,
                onPick: _pick,
                onEnterAmount: _enterAmount,
              ),
              if (_showSaved) _savedLine(cs),
              if (summary.hasPortionSizedLines)
                NutritionPortionSizeSection(onChanged: _portionSizeChanged),
              const SizedBox(height: AppDimensions.space8),
              _sourceLine(cs),
            ] else ...[
              ButlerySegmentSwitch<NutritionBasis>(
                choices: [
                  (NutritionBasis.perPortion, l10n.nutritionBasisPerPortion),
                  (NutritionBasis.wholeRecipe, l10n.nutritionBasisWhole),
                ],
                selected: basis,
                disabledValues: {
                  if (!_vm.hasPerPortion) NutritionBasis.perPortion,
                },
                onChanged: (picked) {
                  _vm.setBasis(picked);
                  _announceBasis(picked);
                },
              ),
              if (!_vm.hasPerPortion)
                Padding(
                  padding: const EdgeInsets.only(top: AppDimensions.space8),
                  child: Text(
                    l10n.nutritionNoPortions,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
              const SizedBox(height: AppDimensions.space8),
              ButlerySheetCard(
                margin: false,
                rows: _tableRows(context, values),
              ),
              const SizedBox(height: AppDimensions.space8),
              Text(
                summary.estimatedLines > 0
                    ? l10n.nutritionCoverageWithEstimates(
                        summary.countedLines,
                        summary.countableLines,
                        summary.estimatedLines,
                      )
                    : l10n.nutritionCoverage(
                        summary.countedLines,
                        summary.countableLines,
                      ),
                style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
              ),
              if (_showSaved) _savedLine(cs),
              const SizedBox(height: AppDimensions.space16),
              NutritionMissingList(
                lines: summary.missing,
                answers: _answers,
                onPick: _pick,
                onEnterAmount: _enterAmount,
              ),
              if (summary.notIncluded.isNotEmpty) ...[
                if (summary.missing.isNotEmpty)
                  const SizedBox(height: AppDimensions.space16),
                NutritionNotIncludedSection(lines: summary.notIncluded),
                const SizedBox(height: AppDimensions.space8),
              ],
              NutritionIngredientsSection(
                lines: summary.lines,
                onChange: _pick,
                onChangeAmount: _enterAmount,
              ),
              if (summary.hasPortionSizedLines)
                NutritionPortionSizeSection(onChanged: _portionSizeChanged),
              const SizedBox(height: AppDimensions.space8),
              _sourceLine(cs),
            ],
          ],
        ),
      ),
    );
  }

  Widget _savedLine(ColorScheme cs) => Padding(
    padding: const EdgeInsets.only(top: AppDimensions.space8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        _savedMessage,
        style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
      ),
    ),
  );

  Widget _sourceLine(ColorScheme cs) => Text(
    context.l10n.nutritionSource((_vm.table?.version).orEmpty()),
    style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
  );

  List<Widget> _tableRows(BuildContext context, NutrientValues v) {
    final l10n = context.l10n;
    String g(double x) => l10n.nutritionValueGrams(
      NutritionFormat.number(context, x),
    );
    String spoken(double x) => NutritionFormat.spokenGrams(context, x);
    return [
      _NutrientRow(
        label: l10n.nutritionEnergy,
        value: l10n.nutritionValueKcal(
          NutritionFormat.number(context, v.kcal, kcal: true),
        ),
        spoken: NutritionFormat.spokenKcal(context, v),
      ),
      _NutrientRow(
        label: l10n.nutritionFat,
        value: g(v.fat),
        spoken: spoken(v.fat),
      ),
      _NutrientRow(
        label: l10n.nutritionSaturatedFat,
        value: g(v.satFat),
        spoken: spoken(v.satFat),
        subItem: true,
      ),
      _NutrientRow(
        label: l10n.nutritionCarbs,
        value: g(v.carbs),
        spoken: spoken(v.carbs),
      ),
      _NutrientRow(
        label: l10n.nutritionSugars,
        value: g(v.sugar),
        spoken: spoken(v.sugar),
        subItem: true,
      ),
      _NutrientRow(
        label: l10n.nutritionFiber,
        value: g(v.fiber),
        spoken: spoken(v.fiber),
      ),
      _NutrientRow(
        label: l10n.nutritionProtein,
        value: g(v.protein),
        spoken: spoken(v.protein),
      ),
      _NutrientRow(
        label: l10n.nutritionSalt,
        value: g(v.salt),
        spoken: spoken(v.salt),
      ),
    ];
  }
}

class _NutrientRow extends StatelessWidget {
  const _NutrientRow({
    required this.label,
    required this.value,
    required this.spoken,
    this.subItem = false,
  });

  final String label;
  final String value;
  final String spoken;
  final bool subItem;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = subItem
        ? AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant)
        : AppTextStyles.labelLarge.copyWith(color: cs.onSurface);
    return Semantics(
      container: true,
      label: '$label $spoken',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsetsDirectional.only(
          start: subItem ? AppDimensions.space16 : 0,
          top: AppDimensions.space12,
          bottom: AppDimensions.space12,
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: style)),
            Text(value, style: style),
          ],
        ),
      ),
    );
  }
}
