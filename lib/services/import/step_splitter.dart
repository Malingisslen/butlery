import 'package:butlery/models/recipe/recipe_line_limits.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/recipe_unified.dart';

/// Splits imported steps longer than the form saves into parts it accepts,
/// so a recipe page with one long paragraph per step can be saved as it
/// arrives. Steps within the limit are returned unchanged.
///
/// A long step is cut at sentence ends (". ", "! ", "? " before a capital
/// letter), packing whole sentences into each part. A sentence that is too
/// long alone is cut at the last space that fits, and a run with no space at
/// all at the limit.
///
/// [sections] is the heading per step (`RecipeCore.instructionSections`);
/// every part keeps its step's heading so the two lists stay aligned.
({List<String> steps, List<String>? sections}) splitLongSteps(
  List<String> steps, {
  List<String>? sections,
  int maxLength = RecipeLineLimits.step,
}) {
  final aligned = sections != null && sections.length == steps.length;
  final outSteps = <String>[];
  final outSections = <String>[];
  for (var i = 0; i < steps.length; i++) {
    final parts = steps[i].length > maxLength
        ? _split(steps[i].trim(), maxLength)
        : [steps[i]];
    outSteps.addAll(parts);
    if (aligned) {
      outSections.addAll(List.filled(parts.length, sections[i]));
    }
  }
  return (
    steps: outSteps,
    sections: aligned ? outSections : sections,
  );
}

/// [recipe] with a method written as one paragraph given one step per
/// sentence. Only a lone step of three sentences or more: with several steps
/// the author has already chosen where they part.
Recipe recipeWithParagraphSplit(Recipe recipe) {
  if (recipe.instructions.length != 1) return recipe;
  final sentences = recipe.instructions.single.trim().split(_sentenceEnd);
  if (sentences.length < 3) return recipe;
  final heading = recipe.core.instructionSections?.firstOrNull;
  return recipe.copyWith(
    instructions: sentences,
    instructionSections: heading == null
        ? null
        : List.filled(sentences.length, heading),
  );
}

final _sentenceEnd = RegExp(
  r'(?<=[.!?])(?<!(?:t\.ex|bl\.a|s\.k)\.)\s+(?=[A-ZÅÄÖÉ])',
);

List<String> _split(String text, int maxLength) {
  final parts = <String>[];
  var current = '';
  for (final sentence in text.split(_sentenceEnd)) {
    final joined = current.isEmpty ? sentence : '$current $sentence';
    if (joined.length <= maxLength) {
      current = joined;
      continue;
    }
    if (current.isNotEmpty) parts.add(current);
    current = sentence;
    while (current.length > maxLength) {
      final cut = current.lastIndexOf(' ', maxLength);
      final at = cut > 0 ? cut : maxLength;
      parts.add(current.substring(0, at).trimRight());
      current = current.substring(at).trimLeft();
    }
  }
  if (current.isNotEmpty) parts.add(current);
  return parts;
}

/// [recipe] with its long steps split, headings kept aligned.
Recipe recipeWithStepsSplit(Recipe recipe) {
  final split = splitLongSteps(
    recipe.instructions,
    sections: recipe.core.instructionSections,
  );
  if (split.steps.length == recipe.instructions.length) return recipe;
  return recipe.copyWith(
    instructions: split.steps,
    instructionSections: split.sections,
  );
}

/// [parsed] with its long steps split, so the parse snapshot kept for the
/// import review and diff-on-save matches the steps the form is given.
ParsedRecipe parsedWithStepsSplit(ParsedRecipe parsed) {
  final steps = parsed.instructions.value;
  if (steps == null) return parsed;
  final split = splitLongSteps(steps, sections: parsed.instructionSections);
  if (split.steps.length == steps.length) return parsed;
  return parsed.copyWith(
    instructionSections: split.sections,
    instructions: FieldResult(
      value: split.steps,
      confidence: parsed.instructions.confidence,
      failureReason: parsed.instructions.failureReason,
    ),
  );
}
