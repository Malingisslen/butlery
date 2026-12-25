/// Bottom sheet for building or editing a personal tag automation rule.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/butlery_segment_switch.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/models/tagging/personal_tag_rule.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/tagging/rule_condition_card.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

/// Bottom sheet that allows creating or editing a [PersonalTagRule].
///
/// Returns the created/edited rule via [Navigator.pop] or null if cancelled.
class RuleBuilderSheet extends StatefulWidget {
  final PersonalTag tag;
  final PersonalTagRule? existingRule;

  /// Counts the saved recipes a draft rule would tag, on the device. Null
  /// result or no callback: no counter is shown.
  final Future<int?> Function(PersonalTagRule draft)? countMatches;

  const RuleBuilderSheet({
    super.key,
    required this.tag,
    this.existingRule,
    this.countMatches,
  });

  @override
  State<RuleBuilderSheet> createState() => _RuleBuilderSheetState();
}

class _RuleBuilderSheetState extends State<RuleBuilderSheet> {
  final _nameController = TextEditingController();
  MatchMode _matchMode = MatchMode.all;
  List<RuleCondition> _conditions = [];

  /// One id per condition, so a card keeps its own text when a row above it
  /// is removed.
  List<int> _conditionIds = [];
  int _nextConditionId = 0;
  bool _isEnabled = true;

  int? _matchCount;
  Timer? _countTimer;

  /// Tells a late answer for an older draft from the current one.
  int _countRun = 0;

  bool get _isEditing => widget.existingRule != null;

  @override
  void initState() {
    super.initState();
    if (widget.existingRule != null) {
      final rule = widget.existingRule!;
      _nameController.text = rule.name;
      _matchMode = rule.matchMode;
      _conditions = List.from(rule.conditions);
      _conditionIds = [for (final _ in _conditions) _nextConditionId++];
      _isEnabled = rule.isEnabled;
    } else {
      _conditions = [
        const RuleCondition(
          type: ConditionType.ingredient,
          operator: ConditionOperator.contains,
          value: '',
        ),
      ];
      _conditionIds = [_nextConditionId++];
    }
    _scheduleCount();
  }

  @override
  void dispose() {
    _countTimer?.cancel();
    _nameController.dispose();
    super.dispose();
  }

  bool _conditionComplete(RuleCondition c) =>
      c.type.isNumeric ? c.numericValue != 0 : c.stringValue.trim().isNotEmpty;

  // Typing fires this on every key, and a count walks every saved recipe, so
  // it waits for a pause.
  void _scheduleCount() {
    _countTimer?.cancel();
    final count = widget.countMatches;
    if (count == null || !_conditions.every(_conditionComplete)) {
      _countRun++;
      if (_matchCount != null) setState(() => _matchCount = null);
      return;
    }
    final run = ++_countRun;
    _countTimer = Timer(AppDimensions.inputDebounce, () async {
      final draft = _buildRule(_nameController.text.trim());
      final result = await count(draft);
      if (!mounted || run != _countRun) return;
      setState(() => _matchCount = result);
    });
  }

  PersonalTagRule _buildRule(String name) {
    if (_isEditing) {
      return widget.existingRule!.copyWith(
        name: name,
        conditions: _conditions,
        matchMode: _matchMode,
        isEnabled: _isEnabled,
      );
    }
    return PersonalTagRule.create(
      tagId: widget.tag.id,
      name: name,
      conditions: _conditions,
      matchMode: _matchMode,
      isEnabled: _isEnabled,
    );
  }

  void _addCondition() {
    setState(() {
      _conditionIds.add(_nextConditionId++);
      _conditions.add(
        const RuleCondition(
          type: ConditionType.ingredient,
          operator: ConditionOperator.contains,
          value: '',
        ),
      );
    });
    _scheduleCount();
  }

  void _removeCondition(int index) {
    if (_conditions.length > 1) {
      setState(() {
        _conditions.removeAt(index);
        _conditionIds.removeAt(index);
      });
      _scheduleCount();
    }
  }

  void _updateCondition(
    int index, {
    ConditionType? type,
    ConditionOperator? operator,
    String? value,
  }) {
    setState(() {
      _conditions[index] = _conditions[index].copyWith(
        type: type,
        operator: operator,
        value: value,
      );
    });
    _scheduleCount();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      SnackBarUtils.showFailure(context, what: context.l10n.ruleNameRequired);
      return;
    }

    for (final condition in _conditions) {
      if (condition.type.isNumeric) {
        if (condition.numericValue == 0) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.ruleAllConditionsNeedValue,
          );
          return;
        }
      } else {
        if (condition.stringValue.trim().isEmpty) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.ruleAllConditionsNeedValue,
          );
          return;
        }
      }
    }

    Navigator.of(context).pop(_buildRule(name));
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            _buildHeader(),
            const ButleryDivider(spacing: 1),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(AppDimensions.space24),
                children: [
                  _buildNameField(),
                  const SizedBox(height: AppDimensions.space24),
                  _buildMatchModeSelector(),
                  const SizedBox(height: AppDimensions.space24),
                  _buildConditionsHeader(),
                  const SizedBox(height: AppDimensions.space8),
                  _buildConditionsList(),
                  const SizedBox(height: AppDimensions.space8),
                  if (_matchCount != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppDimensions.space8,
                      ),
                      child: Text(
                        context.l10n.ruleMatchCount(_matchCount!),
                        key: const ValueKey('rule-match-count'),
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppDimensions.space16),
                  _buildEnabledSwitch(),
                  const SizedBox(height: AppDimensions.spacingXxl),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.all(AppDimensions.space24),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _isEditing
                  ? context.l10n.ruleEditTitle
                  : context.l10n.ruleNewTitle,
              style: AppTextStyles.titleLarge,
            ),
          ),
          Flexible(
            fit: FlexFit.loose,
            child: ButleryTextButton(
              onPressed: () => Navigator.pop(context),
              label: context.l10n.commonCancel,
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          Flexible(
            fit: FlexFit.loose,
            child: ActionButtons.primaryButton(
              context,
              onPressed: _save,
              label: _isEditing
                  ? context.l10n.commonSave
                  : context.l10n.commonCreate,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNameField() {
    return StyledInput(
      label: context.l10n.ruleNameLabel,
      controller: _nameController,
      hint: context.l10n.ruleNameHint,
      textCapitalization: TextCapitalization.sentences,
    );
  }

  Widget _buildMatchModeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.l10n.ruleMatchModeLabel, style: AppTextStyles.labelLarge),
        const SizedBox(height: AppDimensions.space8),
        ButlerySegmentSwitch<MatchMode>(
          choices: [
            (MatchMode.all, context.l10n.ruleMatchModeAllShort),
            (MatchMode.any, context.l10n.ruleMatchModeAnyShort),
          ],
          selected: _matchMode,
          onChanged: (picked) {
            setState(() => _matchMode = picked);
            _scheduleCount();
          },
        ),
      ],
    );
  }

  Widget _buildConditionsHeader() {
    return Row(
      children: [
        Text(context.l10n.ruleConditionsLabel, style: AppTextStyles.labelLarge),
        const Spacer(),
        Flexible(
          fit: FlexFit.loose,
          child: ButleryTextButton(
            onPressed: _addCondition,
            icon: ButleryIcons.plus,
            label: context.l10n.commonAdd,
          ),
        ),
      ],
    );
  }

  Widget _buildConditionsList() {
    return Column(
      children: List.generate(_conditions.length, (index) {
        return Column(
          children: [
            if (index > 0) const ButleryDivider(spacing: AppDimensions.space24),
            RuleConditionCard(
              key: ValueKey('condition_${_conditionIds[index]}'),
              condition: _conditions[index],
              canDelete: _conditions.length > 1,
              onTypeChanged: (type) => _updateCondition(index, type: type),
              onOperatorChanged: (op) => _updateCondition(index, operator: op),
              onValueChanged: (value) => _updateCondition(index, value: value),
              onDelete: () => _removeCondition(index),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildEnabledSwitch() {
    return ButleryListRow.toggle(
      label: context.l10n.ruleEnabledTitle,
      subtitle: _isEnabled
          ? context.l10n.ruleEnabledNewRecipes
          : context.l10n.rulePausedSubtitle,
      checked: _isEnabled,
      onChanged: (value) => setState(() => _isEnabled = value),
    );
  }
}
