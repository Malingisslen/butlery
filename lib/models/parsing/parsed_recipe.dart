import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';

/// A parsed recipe with per-field confidence tracking.
///
/// This model enables smart merging of results from multiple parsing tiers
/// and targeted LLM patching of only low-confidence fields.
class ParsedRecipe {
  /// Recipe title.
  final FieldResult<String> title;

  /// Number of portions/servings.
  final FieldResult<int> portions;

  /// What the recipe makes when it is not counted in servings ("20 bullar").
  final String? yieldText;

  /// Parsed ingredients.
  final FieldResult<List<ParsedIngredient>> ingredients;

  /// Cooking instructions.
  final FieldResult<List<String>> instructions;

  /// Same order as the steps. Empty strings mean a step has no heading.
  final List<String>? instructionSections;

  /// Total cooking time.
  final FieldResult<Duration> totalTime;

  /// Separate prep time.
  final FieldResult<Duration> prepTime;

  /// Separate cook time.
  final FieldResult<Duration> cookTime;

  /// Extracted cuisine (e.g., "Italian", "Thai").
  final FieldResult<String> cuisine;

  /// Meal category (maps to mealType).
  final FieldResult<String> category;

  /// Difficulty level.
  final FieldResult<String> difficulty;

  /// Structured nutrition data.
  final FieldResult<NutritionInfo> nutrition;

  /// Parsing metadata.
  final ParseMetadata metadata;

  /// Recipe image URL, if found.
  final String? imageUrl;

  /// Recipe description, if found.
  final String? description;

  /// Indices of the recipe's ingredient lines that look crossed out on the
  /// photo they were read from (BUT-2602). For the form to show only, so it is
  /// left out of [toJson] and [toRecipeData].
  final Set<int> struckRows;

  const ParsedRecipe({
    required this.title,
    required this.portions,
    this.yieldText,
    required this.ingredients,
    required this.instructions,
    this.instructionSections,
    required this.totalTime,
    this.prepTime = const FieldResult(confidence: ParseConfidence.failed),
    this.cookTime = const FieldResult(confidence: ParseConfidence.failed),
    this.cuisine = const FieldResult(confidence: ParseConfidence.failed),
    this.category = const FieldResult(confidence: ParseConfidence.failed),
    this.difficulty = const FieldResult(confidence: ParseConfidence.failed),
    this.nutrition = const FieldResult(confidence: ParseConfidence.failed),
    required this.metadata,
    this.imageUrl,
    this.description,
    this.struckRows = const {},
  });

  /// Creates an empty recipe with failed fields.
  factory ParsedRecipe.empty({required ParseMetadata metadata}) => ParsedRecipe(
    title: FieldResult.failed('No title'),
    portions: FieldResult.failed('No portions'),
    ingredients: FieldResult.failed('No ingredients'),
    instructions: FieldResult.failed('No instructions'),
    totalTime: FieldResult.failed('No time'),
    metadata: metadata,
  );

  /// Overall quality score (0.0-1.0) based on field confidence.
  ///
  /// Weighted:
  /// - Title: 15%
  /// - Portions: 10%
  /// - Ingredients: 40%
  /// - Instructions: 30%
  /// - Time: 5%
  double get overallQuality {
    final yieldScore = _knowsYield
        ? ParseConfidence.high.score
        : portions.confidenceScore;
    const weights = {
      'title': 0.15,
      'portions': 0.10,
      'ingredients': 0.40,
      'instructions': 0.30,
      'totalTime': 0.05,
    };

    return (title.confidenceScore * weights['title']!) +
        (yieldScore * weights['portions']!) +
        (ingredients.confidenceScore * weights['ingredients']!) +
        (instructions.confidenceScore * weights['instructions']!) +
        (totalTime.confidenceScore * weights['totalTime']!);
  }

  /// "20 bullar" answers the servings question, so nothing is left to ask for.
  bool get _knowsYield => !portions.hasValue && yieldText != null;

  /// Whether this recipe is complete (all essential fields have values).
  bool get isComplete =>
      title.hasValue && ingredients.hasValue && instructions.hasValue;

  /// Whether this recipe needs user review.
  bool get needsReview =>
      title.needsReview || ingredients.needsReview || instructions.needsReview;

  /// List of fields that have low confidence and may need LLM patching.
  List<String> get fieldsNeedingImprovement {
    final fields = <String>[];
    if (title.confidenceScore < 0.5) fields.add('title');
    if (portions.confidenceScore < 0.5 && !_knowsYield) {
      fields.add('portions');
    }
    if (ingredients.confidenceScore < 0.5) fields.add('ingredients');
    if (instructions.confidenceScore < 0.5) fields.add('instructions');
    if (totalTime.confidenceScore < 0.5) fields.add('totalTime');
    return fields;
  }

  /// Count of structured ingredients (with quantity or unit).
  int get structuredIngredientCount {
    if (!ingredients.hasValue) return 0;
    return ingredients.value!.where((i) => i.isStructured).length;
  }

  /// Ratio of structured to total ingredients.
  double get ingredientStructureRatio {
    if (!ingredients.hasValue || ingredients.value!.isEmpty) return 0.0;
    return structuredIngredientCount / ingredients.value!.length;
  }

  /// Creates a copy with updated fields.
  ///
  /// Pass null to keep the existing value.
  ParsedRecipe copyWith({
    FieldResult<String>? title,
    FieldResult<int>? portions,
    String? yieldText,
    FieldResult<List<ParsedIngredient>>? ingredients,
    FieldResult<List<String>>? instructions,
    List<String>? instructionSections,
    FieldResult<Duration>? totalTime,
    FieldResult<Duration>? prepTime,
    FieldResult<Duration>? cookTime,
    FieldResult<String>? cuisine,
    FieldResult<String>? category,
    FieldResult<String>? difficulty,
    FieldResult<NutritionInfo>? nutrition,
    ParseMetadata? metadata,
    String? imageUrl,
    String? description,
    Set<int>? struckRows,
  }) => ParsedRecipe(
    title: title ?? this.title,
    portions: portions ?? this.portions,
    yieldText: yieldText ?? this.yieldText,
    ingredients: ingredients ?? this.ingredients,
    instructions: instructions ?? this.instructions,
    instructionSections:
        instructionSections ??
        (instructions == null ? this.instructionSections : null),
    totalTime: totalTime ?? this.totalTime,
    prepTime: prepTime ?? this.prepTime,
    cookTime: cookTime ?? this.cookTime,
    cuisine: cuisine ?? this.cuisine,
    category: category ?? this.category,
    difficulty: difficulty ?? this.difficulty,
    nutrition: nutrition ?? this.nutrition,
    metadata: metadata ?? this.metadata,
    imageUrl: imageUrl ?? this.imageUrl,
    description: description ?? this.description,
    struckRows: struckRows ?? this.struckRows,
  );

  /// Converts to a simple Map for storage or conversion to Recipe model.
  Map<String, dynamic> toRecipeData() => {
    if (title.hasValue) 'title': title.value,
    if (portions.hasValue) 'portions': portions.value,
    if (_knowsYield) 'yieldText': yieldText,
    if (ingredients.hasValue)
      'ingredients': ingredients.value!.map((i) => i.originalLine).toList(),
    // BUT-1228: both lists derive from the same ParsedIngredient list, so
    // entry i's `raw` equals ingredients[i] — the alignment invariant
    // Recipe.structuredIngredients validates before serving the data.
    if (ingredients.hasValue)
      'structuredIngredients': ingredients.value!
          .map((i) => RecipeIngredient.fromParsed(i).toJson())
          .toList(),
    if (instructions.hasValue) 'instructions': instructions.value,
    'instructionSections': ?instructionSections,
    if (totalTime.hasValue) 'timeMinutes': totalTime.value!.inMinutes,
    if (prepTime.hasValue) 'prepTimeMinutes': prepTime.value!.inMinutes,
    if (cookTime.hasValue) 'cookTimeMinutes': cookTime.value!.inMinutes,
    if (cuisine.hasValue) 'cuisine': cuisine.value,
    if (category.hasValue) 'mealType': category.value,
    if (difficulty.hasValue) 'difficulty': difficulty.value,
    if (nutrition.hasValue) 'nutritionInfo': nutrition.value!.toJson(),
    if (imageUrl != null) 'imageUrl': imageUrl,
    if (description != null) 'description': description,
    'parseMetadata': metadata.toJson(),
  };

  /// Converts to JSON including confidence data.
  Map<String, dynamic> toJson() => {
    'title': title.toJson(),
    'portions': portions.toJson(),
    if (yieldText != null) 'yieldText': yieldText,
    'ingredients': ingredients.toJson(
      (list) => list.map((i) => i.toJson()).toList(),
    ),
    'instructions': instructions.toJson(),
    'instructionSections': ?instructionSections,
    'totalTime': totalTime.toJson(
      (duration) => duration.inMinutes,
    ),
    'prepTime': prepTime.toJson((d) => d.inMinutes),
    'cookTime': cookTime.toJson((d) => d.inMinutes),
    'cuisine': cuisine.toJson(),
    'category': category.toJson(),
    'difficulty': difficulty.toJson(),
    'nutrition': nutrition.toJson((n) => n.toJson()),
    'metadata': metadata.toJson(),
    if (imageUrl != null) 'imageUrl': imageUrl,
    if (description != null) 'description': description,
  };

  /// Creates from JSON.
  factory ParsedRecipe.fromJson(Map<String, dynamic> json) => ParsedRecipe(
    title: FieldResult.fromJson(
      json['title'] as Map<String, dynamic>? ?? {},
      (v) => v.toString(),
    ),
    portions: FieldResult.fromJson(
      json['portions'] as Map<String, dynamic>? ?? {},
      (v) => v is int ? v : int.tryParse(v.toString()) ?? 0,
    ),
    ingredients: FieldResult.fromJson(
      json['ingredients'] as Map<String, dynamic>? ?? {},
      (v) => (v is List ? v : [])
          .map(
            (i) => ParsedIngredient.fromJson(
              i is Map<String, dynamic>
                  ? i
                  : Map<String, dynamic>.from(i as Map),
            ),
          )
          .toList(),
    ),
    instructionSections: switch (json['instructionSections']) {
      final List values => [
        for (final value in values) value is String ? value : '',
      ],
      _ => null,
    },
    instructions: FieldResult.fromJson(
      json['instructions'] as Map<String, dynamic>? ?? {},
      (v) => (v is List ? v : []).map((e) => e.toString()).toList(),
    ),
    totalTime: FieldResult.fromJson(
      json['totalTime'] as Map<String, dynamic>? ?? {},
      (v) => Duration(minutes: v is int ? v : int.tryParse(v.toString()) ?? 0),
    ),
    prepTime: FieldResult.fromJson(
      json['prepTime'] as Map<String, dynamic>? ?? {},
      (v) => Duration(minutes: v is int ? v : int.tryParse(v.toString()) ?? 0),
    ),
    cookTime: FieldResult.fromJson(
      json['cookTime'] as Map<String, dynamic>? ?? {},
      (v) => Duration(minutes: v is int ? v : int.tryParse(v.toString()) ?? 0),
    ),
    cuisine: FieldResult.fromJson(
      json['cuisine'] as Map<String, dynamic>? ?? {},
      (v) => v.toString(),
    ),
    category: FieldResult.fromJson(
      json['category'] as Map<String, dynamic>? ?? {},
      (v) => v.toString(),
    ),
    difficulty: FieldResult.fromJson(
      json['difficulty'] as Map<String, dynamic>? ?? {},
      (v) => v.toString(),
    ),
    nutrition: FieldResult.fromJson(
      json['nutrition'] as Map<String, dynamic>? ?? {},
      (v) => NutritionInfo.fromJson(
        v is Map<String, dynamic> ? v : Map<String, dynamic>.from(v as Map),
      ),
    ),
    metadata: ParseMetadata.fromJson(
      json['metadata'] as Map<String, dynamic>? ?? {},
    ),
    yieldText: json['yieldText']?.toString(),
    imageUrl: json['imageUrl']?.toString(),
    description: json['description']?.toString(),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParsedRecipe &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          ingredients == other.ingredients;

  @override
  int get hashCode => Object.hash(title, ingredients);

  @override
  String toString() =>
      'ParsedRecipe(title: ${title.value ?? "none"}, '
      'quality: ${(overallQuality * 100).toStringAsFixed(0)}%, '
      'complete: $isComplete)';
}
