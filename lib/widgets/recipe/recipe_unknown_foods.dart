// lib/widgets/recipe/recipe_unknown_foods.dart
//
// The ingredients on one recipe the app does not know, or knows only through
// the household, in "Om receptet" (BUT-2483).
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/widgets/tagging/household_answer_rows.dart';

class RecipeUnknownFoods extends StatefulWidget {
  const RecipeUnknownFoods({
    required this.recipe,
    required this.canAnswer,
    super.key,
  });

  final Recipe recipe;

  /// False on a recipe the reader has only been shown: the names are listed
  /// and nothing is asked.
  final bool canAnswer;

  static bool appliesTo(Recipe recipe) {
    final result = recipe.tagResult;
    return result != null &&
        !result.hasFailed &&
        (result.unknownIngredients.isNotEmpty || result.household != null);
  }

  /// The names nobody has explained: those the tagger missed, less the ones
  /// the household's answers cover today.
  static List<String> unexplained(Recipe recipe) {
    final result = recipe.tagResult;
    if (result == null) return const [];
    final reading = result.household;
    final answers = reading != null && HouseholdAnswers.allCurrent(reading)
        ? reading.answers
        : const <String, String>{};
    return [
      for (final name in result.unknownIngredients)
        if (!answers.containsKey(HouseholdMeaningKey.of(name))) name,
    ];
  }

  @override
  State<RecipeUnknownFoods> createState() => _RecipeUnknownFoodsState();
}

class _RecipeUnknownFoodsState extends State<RecipeUnknownFoods> {
  HouseholdAnswersViewModel? _viewModel;

  @override
  void initState() {
    super.initState();
    if (!widget.canAnswer) return;
    final viewModel = _viewModel = HouseholdAnswersViewModel(
      lines: widget.recipe.core.ingredients,
    );
    unawaited(viewModel.load());
  }

  @override
  void didUpdateWidget(RecipeUnknownFoods oldWidget) {
    super.didUpdateWidget(oldWidget);
    final lines = widget.recipe.core.ingredients;
    if (!listEquals(oldWidget.recipe.core.ingredients, lines)) {
      unawaited(_viewModel?.updateLines(lines));
    }
  }

  @override
  void dispose() {
    _viewModel?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HouseholdAnswerRows(
    viewModel: _viewModel,
    unexplained: RecipeUnknownFoods.unexplained(widget.recipe),
  );
}
