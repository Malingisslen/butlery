import 'package:butlery/services/import/parsers/recipe_section_detector.dart';

/// What a line under a post says it is by its shape.
abstract final class PostLines {
  static bool isHeading(String line) =>
      isListHeading(line) || isStepsHeading(line);

  /// A heading over ingredients. A picture before the word is no part of it.
  static bool isListHeading(String line) =>
      line.trim().length < _headingLength &&
      RecipeSectionDetector.isIngredientHeader(
        line.toLowerCase().replaceFirst(_leadingSigns, ''),
      );

  static bool isStepsHeading(String line) =>
      line.trim().length < _headingLength &&
      RecipeSectionDetector.isInstructionHeader(line.trim().toLowerCase());

  static const _headingLength = 45;

  static final _leadingSigns = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);

  static final opensWithAmount = RegExp(
    r'^[^\p{L}\p{N}]*\p{N}',
    unicode: true,
  );
}
