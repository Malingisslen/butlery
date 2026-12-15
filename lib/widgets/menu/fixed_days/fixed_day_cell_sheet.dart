// "Fasta dagar": the sheet one cell opens, from the table and from "Gör fast
// varje vecka" on a day in the week menu.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_text.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/recurring_day_rules/fixed_day_apply.dart';
import 'package:butlery/viewmodels/recurring_day_rules_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_field.dart';

/// Opens the sheet for [day]. With [meal] null the sheet asks which meal and
/// starts on middag. The model is passed in because a sheet route sits above
/// the view's providers.
Future<void> showFixedDayCellSheet(
  BuildContext context, {
  required RecurringDayRulesViewModel viewModel,
  required DayOfWeek day,
  MealSlot? meal,
}) {
  return showButlerySheet<void>(
    context: context,
    builder: (_) => FixedDayCellSheet(
      viewModel: viewModel,
      hostContext: context,
      day: day,
      meal: meal,
    ),
  );
}

class FixedDayCellSheet extends StatefulWidget {
  const FixedDayCellSheet({
    required this.viewModel,
    required this.hostContext,
    required this.day,
    this.meal,
    super.key,
  });

  final RecurringDayRulesViewModel viewModel;

  /// The screen under the sheet, which owns the snackbars.
  final BuildContext hostContext;
  final DayOfWeek day;
  final MealSlot? meal;

  @override
  State<FixedDayCellSheet> createState() => _FixedDayCellSheetState();
}

class _FixedDayCellSheetState extends State<FixedDayCellSheet> {
  late MealSlot _meal = widget.meal ?? MealSlot.middag;
  final TextEditingController _text = TextEditingController();
  Set<String> _need = {};
  FixedDayIssue? _issue;
  bool _busy = false;

  RecurringDayRulesViewModel get _vm => widget.viewModel;
  RecurringDayRule? get _rule => _vm.ruleAt(widget.day, _meal);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  // The group phrase is left out of the field: the picker shows the keys.
  void _load() {
    final rule = _rule;
    final phrase = RegExp(
      '(?:,\\s*)?${FixedDayReader.groupPhrase}',
      caseSensitive: false,
    );
    _text.text = rule == null
        ? ''
        : rule.text.replaceAll(phrase, '').replaceFirst(RegExp(r'^[,\s]+'), '');
    _need = {...?rule?.need};
    _issue = null;
  }

  Future<void> _save() async {
    if (_busy) return;
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    final result = await _vm.saveCell(
      widget.day,
      _meal,
      _text.text,
      need: _need,
    );
    if (!mounted) return;
    if (result.saved) {
      nav.pop();
      return;
    }
    setState(() {
      _busy = false;
      _issue = result.issues.firstOrNull;
    });
    if (result.issues.isEmpty) {
      SnackBarUtils.showFailure(
        context,
        what: _vm.error ?? context.l10n.recurringRuleSaveFailed,
      );
    }
  }

  Future<void> _togglePause(RecurringDayRule rule) async {
    final nav = Navigator.of(context);
    final host = widget.hostContext;
    final ok = await _vm.setPaused(rule, !rule.paused);
    if (mounted) nav.pop();
    if (!ok && host.mounted) {
      SnackBarUtils.showFailure(
        host,
        what: _vm.error ?? host.l10n.recurringRuleSaveFailed,
      );
    }
  }

  // A modal sheet's barrier sits above the screen's snackbars, so the Ångra
  // snackbar waits until the sheet is closed.
  Future<void> _delete(RecurringDayRule rule) async {
    final nav = Navigator.of(context);
    final host = widget.hostContext;
    final before = _vm.rules;
    final ok = await _vm.deleteCell(rule);
    if (mounted) nav.pop();
    if (!host.mounted) return;
    if (!ok) {
      SnackBarUtils.showFailure(
        host,
        what: _vm.error ?? host.l10n.recurringRuleSaveFailed,
      );
      return;
    }
    SnackBarUtils.showUndo(
      host,
      host.l10n.recurringRuleDeleted,
      onUndo: () => unawaited(_vm.restore(before)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final rule = _rule;
    final reading = _vm.reading(_text.text, _meal, need: _need);
    final showNeedNote =
        _vm.group &&
        (_need.isNotEmpty ||
            (reading?.constraint.allergenFree.isNotEmpty ?? false));
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppDimensions.space16,
          0,
          AppDimensions.space16,
          AppDimensions.space16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.fixedDaysSheetTitle(
                l.recurringRuleDayLong(widget.day.name).toLowerCase(),
                l.fixedDaysMeal(_meal.name),
              ),
              style: AppTextStyles.titleSmall.copyWith(color: cs.onSurface),
            ),
            if (widget.meal == null) ...[
              const SizedBox(height: AppDimensions.space12),
              Wrap(
                spacing: AppDimensions.space8,
                runSpacing: AppDimensions.space8,
                children: [
                  for (final meal in MealSlot.values)
                    ButleryFilterChip(
                      key: ValueKey('fixed-day-meal-${meal.name}'),
                      label: l.fixedDaysMeal(meal.name),
                      selected: meal == _meal,
                      onSelected: (_) => setState(() {
                        _meal = meal;
                        _load();
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppDimensions.space12),
            StyledInput(
              key: const ValueKey('fixed-day-cell-text'),
              label: l.fixedDaysCellTextLabel,
              hint: l.fixedDaysFieldHint,
              controller: _text,
              enabled: !_busy,
              maxLength: FixedDayText.maxLength,
              counterText: '',
              onChanged: (_) => setState(() => _issue = null),
              onSubmitted: (_) => unawaited(_save()),
            ),
            if (_vm.group) ...[
              const SizedBox(height: AppDimensions.space12),
              Text(
                l.fixedDaysCustomDiet,
                style: AppTextStyles.bodySmall.copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: AppDimensions.space8),
              Wrap(
                spacing: AppDimensions.space8,
                runSpacing: AppDimensions.space8,
                children: [
                  for (final key in AllergenPreferenceOptions.allergens.keys)
                    ButleryFilterChip(
                      key: ValueKey('fixed-day-need-$key'),
                      label: allergenLabel(l, key),
                      selected: _need.contains(key),
                      onSelected: (on) => setState(() {
                        _issue = null;
                        on ? _need.add(key) : _need.remove(key);
                      }),
                    ),
                ],
              ),
            ],
            if (showNeedNote)
              Padding(
                key: const ValueKey('fixed-day-need-note'),
                padding: const EdgeInsets.only(top: AppDimensions.space12),
                child: Text(
                  l.fixedDaysGroupNeedNote,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            if (_issue != null)
              Padding(
                padding: const EdgeInsets.only(top: AppDimensions.space8),
                child: FieldErrorLine(fixedDayIssueMessage(l, _issue!)),
              ),
            const SizedBox(height: AppDimensions.space16),
            FormButton(
              key: const ValueKey('fixed-day-cell-save'),
              label: l.commonSave,
              expand: true,
              busy: _busy,
              onPressed: _text.text.trim().isEmpty && _need.isEmpty
                  ? null
                  : () => unawaited(_save()),
            ),
            if (rule != null)
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  ButleryTextButton(
                    key: const ValueKey('fixed-day-pause'),
                    label: rule.paused ? l.fixedDaysResume : l.fixedDaysPause,
                    onPressed: () => unawaited(_togglePause(rule)),
                  ),
                  ButleryTextButton(
                    key: const ValueKey('fixed-day-delete'),
                    label: l.commonRemove,
                    tone: ButleryTextButtonTone.danger,
                    onPressed: () => unawaited(_delete(rule)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
