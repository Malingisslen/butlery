// lib/widgets/tagging/household_answer_sheet.dart
//
// "Vad är sambal badjak?": the household says once what an ingredient the app
// does not know is (BUT-2483, sketch 3). One tap answers. Each food says what
// it contains before it is chosen.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/food_allergens.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/sheets/sheet_notice.dart';
import 'package:butlery/widgets/common/feedback/partial_outcome.dart';

/// Asks what [line] is and stores the answer, saying how it went where the
/// question was asked. The answer goes on being stored if that place closes.
Future<void> askWhatFoodIs(
  BuildContext context, {
  required HouseholdAnswersViewModel viewModel,
  required AnswerableLine line,
}) async {
  final place = NoticePlace.capture(context);
  final l10n = context.l10n;
  final before = line.current;
  final choice = await showButlerySheet<({IngredientData? food})>(
    context: context,
    maxHeightFraction: 0.9,
    builder: (_) => HouseholdAnswerSheet(viewModel: viewModel, line: line),
  );
  if (choice == null || choice.food?.id == before?.id) return;
  final food = choice.food;
  final failure = await viewModel.answer(line, food);
  if (failure != null) {
    place.failure(_failureText(l10n, failure));
    return;
  }
  place.undoable(
    food == null
        ? l10n.foodAnswerRemoved
        : l10n.foodAnswerSaved(line.name, food.swedish),
    onUndo: () async {
      final failure = await viewModel.answer(line, before);
      if (failure != null) place.failure(_failureText(l10n, failure));
    },
  );
}

String _failureText(AppLocalizations l10n, AnswerFailure failure) =>
    switch (failure) {
      AnswerFailure.offline => l10n.foodSaveOffline,
      AnswerFailure.full => l10n.foodSaveFull,
      AnswerFailure.adultsOnly => l10n.foodSaveAdultsOnly,
      AnswerFailure.failed => l10n.foodSaveFailed,
    };

/// Closes with the chosen food, or with none when the household's answer is to
/// be taken away. Null when nothing was chosen.
class HouseholdAnswerSheet extends StatefulWidget {
  const HouseholdAnswerSheet({
    required this.viewModel,
    required this.line,
    super.key,
  });

  final HouseholdAnswersViewModel viewModel;
  final AnswerableLine line;

  @override
  State<HouseholdAnswerSheet> createState() => _HouseholdAnswerSheetState();
}

class _HouseholdAnswerSheetState extends State<HouseholdAnswerSheet> {
  List<IngredientData> _suggestions = const [];
  List<IngredientData> _hits = const [];
  String _typed = '';

  /// The words [_hits] answer, so "no matches" is never said of a search that
  /// is still running.
  String _searched = '';
  Timer? _pause;

  @override
  void initState() {
    super.initState();
    unawaited(_suggest());
  }

  @override
  void dispose() {
    _pause?.cancel();
    super.dispose();
  }

  Future<void> _suggest() async {
    final found = await widget.viewModel.suggestions(widget.line);
    if (mounted) setState(() => _suggestions = found);
  }

  void _onTyped(String text) {
    _pause?.cancel();
    setState(() => _typed = text.trim());
    if (_typed.isEmpty) return;
    _pause = Timer(AppDimensions.inputDebounce, _runSearch);
  }

  Future<void> _runSearch() async {
    final query = _typed;
    final found = await widget.viewModel.search(query);
    if (!mounted || query != _typed) return;
    setState(() {
      _hits = found;
      _searched = query;
    });
  }

  void _choose(IngredientData? food) => Navigator.of(context).pop((food: food));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final helper = AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant);
    final holds = widget.line.holds;
    final searching = _typed.isNotEmpty;
    return ButlerySheetFrame(
      title: l10n.foodSheetTitle(widget.line.name),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySearchBox(
            hintText: l10n.foodSearchHint,
            onChanged: _onTyped,
          ),
          const SizedBox(height: AppDimensions.space8),
          Text(l10n.foodAppliesTo, style: helper),
          if (holds.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space4),
            Text(
              l10n.foodAlreadyHolds(
                PartialOutcome.joinNames([
                  for (final food in holds) food.swedish,
                ], l10n.partialOutcomeListAnd),
              ),
              style: helper,
            ),
          ],
          const SizedBox(height: AppDimensions.space16),
          if (searching && _searched == _typed && _hits.isEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.foodNoHits(_typed),
                style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
              ),
            )
          else if (searching)
            _card(l10n, _hits)
          else if (_suggestions.isNotEmpty) ...[
            SectionHeading(l10n.foodSuggestions),
            _card(l10n, _suggestions),
          ],
          if (widget.line.current != null) ...[
            const SizedBox(height: AppDimensions.space8),
            ActionButtons.textButton(
              context,
              label: l10n.foodRemoveAnswer,
              onPressed: () => _choose(null),
            ),
          ],
        ],
      ),
    );
  }

  Widget _card(AppLocalizations l10n, List<IngredientData> foods) =>
      ButlerySheetCard(
        margin: false,
        rows: [
          for (final food in foods)
            ButleryItemRow(
              key: ValueKey('household-answer-${food.id}'),
              title: food.swedish,
              subtitle: _contents(l10n, food),
              selected: food.id == widget.line.current?.id,
              showCheck: true,
              onTap: () => _choose(food),
            ),
        ],
      );

  /// What the registry says the food contains. Nothing is said of a food with
  /// no known allergen: the app has no "free of" to promise here.
  static String? _contents(AppLocalizations l10n, IngredientData food) {
    final allergens = FoodAllergens.of(food);
    final parts = [
      if (allergens.isNotEmpty)
        l10n.recipeAllergenRowContains(
          PartialOutcome.joinNames([
            for (final key in allergens) allergenLabel(l10n, key).toLowerCase(),
          ], l10n.partialOutcomeListAnd),
        ),
      if (FoodAllergens.readPackage(food)) l10n.foodReadPackage,
    ];
    return parts.isEmpty ? null : parts.join('. ');
  }
}
