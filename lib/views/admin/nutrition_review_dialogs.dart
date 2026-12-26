import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/models/tagging/nutrition_verdict.dart';
import 'package:butlery/services/nutrition/nutrition_row_rules.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/admin/nutrition_review_viewmodel.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

/// "Fel …": a comment saying what is wrong. Resolves to true once queued.
Future<bool?> showNutritionWrongDialog(
  BuildContext context, {
  required NutritionReviewViewModel viewModel,
  required NutritionReviewRow row,
}) => showButleryDialog<bool>(
  context: context,
  builder: (_) => _WrongDialog(viewModel: viewModel, row: row),
);

class _WrongDialog extends StatefulWidget {
  const _WrongDialog({required this.viewModel, required this.row});

  final NutritionReviewViewModel viewModel;
  final NutritionReviewRow row;

  @override
  State<_WrongDialog> createState() => _WrongDialogState();
}

class _WrongDialogState extends State<_WrongDialog> {
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    final snackBars = CapturedSnackBars.capture(context);
    final ok = await widget.viewModel.reportWrong(widget.row, _comment.text);
    if (!ok) return;
    snackBars.showConfirmation(l10n.adminNutritionWrongQueued);
    navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge([_comment, widget.viewModel]),
      builder: (context, _) {
        final vm = widget.viewModel;
        final clean = NutritionReviewViewModel.cleanComment(_comment.text);
        return ButleryDialog(
          title: l10n.adminNutritionWrongTitle(widget.row.name),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StyledInput.multiline(
                  key: const ValueKey('nutrition-wrong-comment'),
                  controller: _comment,
                  label: l10n.adminNutritionCommentLabel,
                  helperText: l10n.adminNutritionCommentHelp,
                  semanticLabel: l10n.adminNutritionCommentLabel,
                  minLines: 3,
                  maxLines: 6,
                ),
                if (vm.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppDimensions.space8),
                    child: Text(
                      vm.error!,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            DialogCancelButton(enabled: !vm.isLoading),
            ButleryDialogPrimary(
              key: const ValueKey('nutrition-wrong-save'),
              label: l10n.adminProposalSave,
              busy: vm.isLoading,
              onPressed: clean.isEmpty ? null : _save,
            ),
          ],
        );
      },
    );
  }
}

/// "Ändra …": food, state, grams per dl and units. Resolves to true once
/// queued.
Future<bool?> showNutritionEditDialog(
  BuildContext context, {
  required NutritionReviewViewModel viewModel,
  required NutritionReviewRow row,
}) => showButleryDialog<bool>(
  context: context,
  builder: (_) => _EditDialog(viewModel: viewModel, row: row),
);

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.viewModel, required this.row});

  final NutritionReviewViewModel viewModel;
  final NutritionReviewRow row;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final TextEditingController _gPerDl = TextEditingController(
    text: widget.row.gPerDl,
  );
  late final TextEditingController _units = TextEditingController(
    text: widget.row.units,
  );
  final _comment = TextEditingController();
  late String _foodId = widget.row.foodId;
  late String _food = widget.row.food;
  late String _state = widget.row.state;

  @override
  void dispose() {
    _gPerDl.dispose();
    _units.dispose();
    _comment.dispose();
    super.dispose();
  }

  NutritionRowEdit get _edit => NutritionRowEdit(
    foodId: _foodId,
    state: _state,
    gPerDl: _gPerDl.text.trim(),
    units: _units.text.trim(),
  );

  bool get _changed {
    final r = widget.row;
    final e = _edit;
    return e.foodId != r.foodId ||
        e.state != r.state ||
        e.gPerDl != r.gPerDl ||
        e.units != r.units;
  }

  Future<void> _pickFood() async {
    final picked = await showNutritionFoodPickerDialog(
      context,
      viewModel: widget.viewModel,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _foodId = picked.id.toString();
      _food = picked.name;
    });
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    final snackBars = CapturedSnackBars.capture(context);
    final ok = await widget.viewModel.saveEdit(
      widget.row,
      _edit,
      _comment.text,
    );
    if (!ok) return;
    snackBars.showConfirmation(l10n.adminNutritionEditQueued);
    navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _gPerDl,
        _units,
        _comment,
        widget.viewModel,
      ]),
      builder: (context, _) {
        final vm = widget.viewModel;
        final issues = vm.editIssues(widget.row, _edit);
        final canSave = issues.isEmpty && _changed && _foodId.isNotEmpty;
        return ButleryDialog(
          title: l10n.adminNutritionEditTitle(widget.row.name),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.adminNutritionFieldFood,
                    style: AppTextStyles.labelMedium,
                  ),
                  Text(_food, style: AppTextStyles.bodyMedium),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ButleryChoiceChip(
                      key: const ValueKey('nutrition-pick-food'),
                      label: l10n.adminNutritionPickFood,
                      selected: false,
                      onSelected: (_) => _pickFood(),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space12),
                  Text(
                    l10n.adminNutritionFieldState,
                    style: AppTextStyles.labelMedium,
                  ),
                  Wrap(
                    spacing: AppDimensions.space8,
                    runSpacing: AppDimensions.space8,
                    children: [
                      for (final s in NutritionRowRules.states)
                        ButleryChoiceChip(
                          key: ValueKey('nutrition-state-$s'),
                          label: s,
                          selected: _state == s,
                          onSelected: (_) => setState(() => _state = s),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppDimensions.space12),
                  StyledInput.text(
                    key: const ValueKey('nutrition-gperdl'),
                    controller: _gPerDl,
                    label: l10n.adminNutritionFieldGPerDl,
                    semanticLabel: l10n.adminNutritionFieldGPerDl,
                    errorText: issues.contains(NutritionRowIssue.gPerDl)
                        ? l10n.adminNutritionIssueGPerDl
                        : null,
                  ),
                  const SizedBox(height: AppDimensions.space8),
                  StyledInput.text(
                    key: const ValueKey('nutrition-units'),
                    controller: _units,
                    label: l10n.adminNutritionFieldUnits,
                    semanticLabel: l10n.adminNutritionFieldUnits,
                    errorText: issues.contains(NutritionRowIssue.unit)
                        ? l10n.adminNutritionIssueUnits
                        : null,
                  ),
                  const SizedBox(height: AppDimensions.space8),
                  StyledInput.multiline(
                    key: const ValueKey('nutrition-edit-comment'),
                    controller: _comment,
                    label: l10n.adminNutritionCommentLabel,
                    semanticLabel: l10n.adminNutritionCommentLabel,
                    minLines: 2,
                    maxLines: 4,
                  ),
                  if (!_changed)
                    Padding(
                      padding: const EdgeInsets.only(top: AppDimensions.space8),
                      child: Text(
                        l10n.adminNutritionNothingChanged,
                        style: AppTextStyles.bodySmall,
                      ),
                    ),
                  if (vm.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppDimensions.space8),
                      child: Text(
                        vm.error!,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            DialogCancelButton(enabled: !vm.isLoading),
            ButleryDialogPrimary(
              key: const ValueKey('nutrition-edit-save'),
              label: l10n.adminProposalSave,
              busy: vm.isLoading,
              onPressed: canSave ? _save : null,
            ),
          ],
        );
      },
    );
  }
}

/// A small search over the app's own food table. Resolves to the pick.
Future<NutritionFood?> showNutritionFoodPickerDialog(
  BuildContext context, {
  required NutritionReviewViewModel viewModel,
}) => showButleryDialog<NutritionFood>(
  context: context,
  builder: (_) => _FoodPickerDialog(viewModel: viewModel),
);

class _FoodPickerDialog extends StatefulWidget {
  const _FoodPickerDialog({required this.viewModel});

  final NutritionReviewViewModel viewModel;

  @override
  State<_FoodPickerDialog> createState() => _FoodPickerDialogState();
}

class _FoodPickerDialogState extends State<_FoodPickerDialog> {
  final _search = TextEditingController();
  List<NutritionFood> _results = const [];
  int _ticket = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _onChanged(String text) async {
    final mine = ++_ticket;
    List<NutritionFood> found = const [];
    if (text.trim().isNotEmpty) {
      try {
        found = await widget.viewModel.searchFoods(text);
      } catch (_) {
        found = const [];
      }
    }
    if (!mounted || mine != _ticket) return;
    setState(() => _results = found);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryDialog(
      title: l10n.adminNutritionPickFood,
      content: SizedBox(
        width: 480,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StyledInput.text(
              key: const ValueKey('nutrition-food-search'),
              controller: _search,
              hint: l10n.adminNutritionFoodSearchHint,
              semanticLabel: l10n.adminNutritionFoodSearchHint,
              onChanged: _onChanged,
            ),
            const SizedBox(height: AppDimensions.space8),
            Expanded(
              child: _results.isEmpty
                  ? Text(
                      l10n.adminNutritionFoodNone,
                      style: AppTextStyles.bodySmall,
                    )
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ButlerySheetListCard(
                        margin: false,
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _results.length,
                          separatorBuilder: (_, _) =>
                              const ButleryDivider(spacing: 1),
                          itemBuilder: (context, i) => ButleryListRow(
                            key: ValueKey('nutrition-food-${_results[i].id}'),
                            label: _results[i].name,
                            onTap: () => Navigator.of(context).pop(_results[i]),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: const [DialogCancelButton()],
    );
  }
}
