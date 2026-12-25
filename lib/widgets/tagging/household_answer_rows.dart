// lib/widgets/tagging/household_answer_rows.dart
//
// The ingredients the app does not know, in "Om receptet": what the household
// says they are, and the way to say, change or take back an answer (BUT-2483).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/tagging/household_answer_sheet.dart';

class HouseholdAnswerRows extends StatelessWidget {
  const HouseholdAnswerRows({
    required this.viewModel,
    required this.unexplained,
    super.key,
  });

  /// Null where nothing is asked: the names are then listed only.
  final HouseholdAnswersViewModel? viewModel;

  /// Every name nobody has explained. One on a line that cannot have an
  /// answer, such as a line that says "eller", is listed without a button.
  final List<String> unexplained;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewModel = this.viewModel;
    return ListenableBuilder(
      listenable: viewModel ?? const AlwaysStoppedAnimation(null),
      builder: (context, _) {
        if (viewModel != null && !viewModel.isRead) {
          return const SizedBox.shrink();
        }
        final lines = viewModel?.lines ?? const [];
        return ButlerySheetCard(
          margin: false,
          rows: [
            if (viewModel != null)
              for (final line in lines)
                HouseholdAnswerRow(
                  key: ValueKey('household-answer-row-${line.key}'),
                  viewModel: viewModel,
                  line: line,
                ),
            for (final name in unexplained)
              if (!lines.any((l) => _isNameOf(l, name)))
                _FoodRow(name: name, status: l10n.foodUnknown),
          ],
        );
      },
    );
  }

  /// Whether the unknown [name] was read from [line]. Whole names only: part
  /// of one is another food, as "olja" is beside "chiliolja", and a food
  /// listed twice does less harm than one left out.
  static bool _isNameOf(AnswerableLine line, String name) =>
      HouseholdMeaningKey.of(name) == line.key ||
      IngredientLineParts.of(line.rawLine).any((p) => p.normalized == name);
}

/// One line the household can answer for. "Näringsvärden" draws the same row.
class HouseholdAnswerRow extends StatelessWidget {
  const HouseholdAnswerRow({
    required this.viewModel,
    required this.line,
    super.key,
  });

  final HouseholdAnswersViewModel viewModel;
  final AnswerableLine line;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final current = line.current;
    final saving = viewModel.isSaving(line);
    return _FoodRow(
      name: line.name,
      status: saving
          ? l10n.foodSaving
          : current == null
          ? l10n.foodUnknown
          : l10n.foodHouseholdSays(current.swedish),
      live: saving,
      action: !viewModel.canAnswer
          ? null
          : (
              label: current == null ? l10n.foodSayWhat : l10n.nutritionChange,
              spoken: current == null
                  ? l10n.a11yFoodSayWhat(line.name)
                  : l10n.a11yFoodChange(line.name),
              onPressed: saving
                  ? null
                  : () => askWhatFoodIs(
                      context,
                      viewModel: viewModel,
                      line: line,
                    ),
            ),
    );
  }
}

class _FoodRow extends StatelessWidget {
  const _FoodRow({
    required this.name,
    required this.status,
    this.live = false,
    this.action,
  });

  final String name;
  final String status;
  final bool live;
  final ({String label, String spoken, VoidCallback? onPressed})? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final action = this.action;
    final words = Semantics(
      container: true,
      liveRegion: live,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
            ),
            Text(
              status,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
    final button = action == null
        ? null
        : Semantics(
            label: action.spoken,
            button: true,
            enabled: action.onPressed != null,
            excludeSemantics: true,
            onTap: action.onPressed,
            child: ButleryTextButton(
              label: action.label,
              onPressed: action.onPressed,
            ),
          );
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      // The button goes to a line of its own when the name needs the width.
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        children: [words, ?button],
      ),
    );
  }
}
