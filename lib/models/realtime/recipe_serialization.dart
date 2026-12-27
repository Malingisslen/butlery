import 'package:clock/clock.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/serialization_utils.dart';

/// Recipe serialization and deserialization.
class RecipeSerialization {
  /// Serialize recipe to Firestore format.
  static Map<String, dynamic> serializeRecipe(Recipe recipe) {
    return recipe.toFirestore();
  }

  /// Serialize complete realtime recipe content. Other people read it, so the
  /// reading made with the household's own answers stays out (BUT-2483), and
  /// so does the owner's "Ta med nästa vecka" (BUT-2541).
  static Map<String, dynamic> serializeRealtimeContent(Recipe recipe) {
    final tags = recipe.tagResult;
    return {
      'recipe': serializeRecipe(
        tags?.household == null && recipe.nextWeekAt == null
            ? recipe
            : recipe.copyWith(
                tagResult: tags?.withoutHousehold(),
                nextWeekAt: null,
                updatedAt: recipe.updatedAt,
              ),
      ),
      'activeEditors':
          [], // Initialize as empty array for realtime collaboration tracking
    };
  }

  /// Serialize recipe with metadata for storage (repository-agnostic)
  /// Returns clean data map without Firebase-specific types.
  /// Repositories handle conversion to their specific format (Firestore, etc.)
  static Map<String, dynamic> serializeWithMetadata({
    required Recipe recipe,
    required String id,
    required String ownerId,
    required String ownerDisplayName,
    required Map<String, ResourcePermission> participants,
    DateTime? createdAt,
    DateTime? lastEditedAt,
    required String lastEditedBy,
    required String lastEditedByDisplayName,
    int editCount = 0,
    bool isActive = true,
    Map<String, dynamic>? metadata,
  }) {
    // Create clean serialization without Firebase dependencies
    final result = <String, dynamic>{};

    // Add metadata with DateTime objects (repositories handle conversion)
    result.addAll({
      'type': RealtimeResourceType.recipe.value,
      'ownerId': ownerId,
      'ownerDisplayName': ownerDisplayName,
      'participants': participants.map(
        (userId, permission) => MapEntry(
          userId,
          ResourcePermissionHelper.permissionToString(permission),
        ),
      ),
      'createdAt': createdAt ?? clock.now(),
      'lastEditedAt': lastEditedAt ?? clock.now(),
      'lastEditedBy': lastEditedBy,
      'lastEditedByDisplayName': lastEditedByDisplayName,
      'editCount': editCount,
      'isActive': isActive,
      'metadata': metadata ?? {},
    });

    // Add recipe content
    result.addAll(serializeRealtimeContent(recipe));

    return result;
  }

  static Recipe deserializeRecipe(
    Map<String, dynamic> recipeData,
    String fallbackId,
  ) {
    final coreData = recipeData['core'] as Map<String, dynamic>? ?? recipeData;

    return Recipe(
      core: RecipeCore(
        id: SerializationUtils.safeString(
          coreData,
          'id',
          defaultValue: fallbackId,
        ),
        title: SerializationUtils.safeString(coreData, 'title'),
        description: SerializationUtils.safeString(coreData, 'description'),
        portions: SerializationUtils.safeNullableInt(coreData, 'portions'),
        yieldText: SerializationUtils.safeNullableString(coreData, 'yieldText'),
        timeMinutes: SerializationUtils.safeNullableInt(
          coreData,
          'timeMinutes',
        ),
        ingredients: List<String>.from(coreData['ingredients'] ?? []),
        // Round-trip the ingredient section headers for shared/collaborative
        // recipes. serializeRecipe writes structuredIngredients (via
        // toFirestore); this hand-rolled deserializer must read it back or
        // collaborators lose all "Deg"/"Fyllning" grouping (and portion-scaling
        // structure) on load. Mirrors the canonical Recipe.fromFirestore path.
        structuredIngredients: RecipeIngredient.listFromJson(
          coreData['structuredIngredients'],
        ),
        instructions: List<String>.from(coreData['instructions'] ?? []),
        instructionSections: RecipeCore.instructionSectionsFromRaw(
          coreData['instructionSections'],
        ),
        embeddedParts: EmbeddedPart.listFromRaw(coreData['embeddedParts']),
        personalTagIds: coreData['personalTagIds'] != null
            ? List<String>.from(coreData['personalTagIds'])
            : null,
        rating: (coreData['rating'] as num?)?.toDouble(),
        imageUrls: List<String>.from(coreData['imageUrls'] ?? []),
        mealType: SerializationUtils.safeString(
          coreData,
          'mealType',
          defaultValue: 'Middag',
        ),
        sourceUrl: SerializationUtils.safeNullableString(coreData, 'sourceUrl'),
        sourceAuthor: SerializationUtils.safeNullableString(
          coreData,
          'sourceAuthor',
        ),
        createdAt:
            SerializationUtils.parseDateTimeValue(coreData['createdAt']) ??
            clock.now(),
        updatedAt:
            SerializationUtils.parseDateTimeValue(coreData['updatedAt']) ??
            clock.now(),
        createdBy: SerializationUtils.safeNullableString(coreData, 'createdBy'),
        isPublic: SerializationUtils.safeBool(coreData, 'isPublic'),
        lastCookedAt: SerializationUtils.parseDateTimeValue(
          coreData['lastCookedAt'],
        ),
      ),
      type: RecipeType.realtime,
      socialData: _deserializeSocialData(recipeData),
    );
  }

  /// Deserialize complete realtime recipe from repository data
  /// @deprecated Repositories should use fromData() constructors instead.
  /// This maintains backward compatibility during repository updates.
  static (Recipe recipe, Map<String, dynamic> metadata)
  deserializeRealtimeRecipe(String id, Map<String, dynamic> data) {
    // Parse recipe data
    final recipeData = data['recipe'] as Map<String, dynamic>? ?? {};
    final recipe = deserializeRecipe(recipeData, id);

    // Extract metadata without Firebase-specific parsing
    final metadataMap = {
      'id': id,
      'ownerId': SerializationUtils.safeString(data, 'ownerId'),
      'ownerDisplayName': SerializationUtils.safeString(
        data,
        'ownerDisplayName',
      ),
      'participants': data['participants'] as Map<String, dynamic>? ?? {},
      'createdAt': data['createdAt'],
      'lastEditedAt': data['lastEditedAt'],
      'lastEditedBy': SerializationUtils.safeString(data, 'lastEditedBy'),
      'lastEditedByDisplayName': SerializationUtils.safeString(
        data,
        'lastEditedByDisplayName',
      ),
      'editCount': SerializationUtils.safeInt(data, 'editCount'),
      'isActive': SerializationUtils.safeBool(
        data,
        'isActive',
        defaultValue: true,
      ),
      'metadata': SerializationUtils.safeMap(data, 'metadata'),
    };

    return (recipe, metadataMap);
  }

  static bool isValidRecipeData(Map<String, dynamic> data) {
    if (data['title'] == null || data['title'].toString().isEmpty) {
      return false;
    }

    // Validate lists
    final ingredients = data['ingredients'];
    if (ingredients != null && ingredients is! List) {
      return false;
    }

    final instructions = data['instructions'];
    if (instructions != null && instructions is! List) {
      return false;
    }

    final imageUrls = data['imageUrls'];
    if (imageUrls != null && imageUrls is! List) {
      return false;
    }

    // Validate numeric fields
    final portions = data['portions'];
    if (portions != null && portions is! int) {
      return false;
    }

    final timeMinutes = data['timeMinutes'];
    if (timeMinutes != null && timeMinutes is! int) {
      return false;
    }

    final rating = data['rating'];
    if (rating != null && rating is! num) {
      return false;
    }

    return true;
  }

  /// Sanitize recipe data
  static Map<String, dynamic> sanitizeRecipeData(Map<String, dynamic> data) {
    final sanitized = <String, dynamic>{};

    // Required fields with defaults
    sanitized['title'] = (data['title']?.toString()).orEmpty();
    sanitized['description'] = (data['description']?.toString()).orEmpty();
    sanitized['mealType'] = data['mealType']?.toString() ?? 'Middag';

    // List fields
    sanitized['ingredients'] = _sanitizeStringList(data['ingredients']);
    sanitized['instructions'] = _sanitizeStringList(data['instructions']);
    sanitized['imageUrls'] = _sanitizeStringList(data['imageUrls']);
    sanitized['personalTagIds'] = data['personalTagIds'] != null
        ? _sanitizeStringList(data['personalTagIds'])
        : null;

    // Numeric fields
    sanitized['portions'] = _sanitizeInt(data['portions']);
    sanitized['timeMinutes'] = _sanitizeInt(data['timeMinutes']);
    sanitized['rating'] = _sanitizeDouble(data['rating']);

    // Timestamp fields
    sanitized['createdAt'] =
        SerializationUtils.parseDateTimeValue(data['createdAt']) ?? clock.now();
    sanitized['updatedAt'] =
        SerializationUtils.parseDateTimeValue(data['updatedAt']) ?? clock.now();
    sanitized['lastCookedAt'] = SerializationUtils.parseDateTimeValue(
      data['lastCookedAt'],
    );

    // String fields
    sanitized['sourceUrl'] = data['sourceUrl']?.toString();
    sanitized['createdBy'] = data['createdBy']?.toString();
    sanitized['lastEditedByUserId'] = data['lastEditedByUserId']?.toString();
    sanitized['lastEditedByDisplayName'] = data['lastEditedByDisplayName']
        ?.toString();

    // Boolean fields
    sanitized['isPublic'] = SerializationUtils.safeBool(data, 'isPublic');

    // Preserve additional fields
    for (final entry in data.entries) {
      if (!sanitized.containsKey(entry.key)) {
        sanitized[entry.key] = entry.value;
      }
    }

    return sanitized;
  }

  /// Sanitize list of strings
  static List<String> _sanitizeStringList(dynamic list) {
    if (list == null) return [];
    if (list is! List) return [];

    return list
        .map((item) => (item?.toString()).orEmpty())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// Sanitize integer value
  static int? _sanitizeInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.round();
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// Sanitize double value
  static double? _sanitizeDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static RecipeSocialData? _deserializeSocialData(Map<String, dynamic> data) {
    final socialData = data['socialData'];
    if (socialData is! Map) return null;
    return RecipeSocialData.fromJson(Map<String, dynamic>.from(socialData));
  }

  static List<Map<String, dynamic>> serializeRecipeBatch(List<Recipe> recipes) {
    return recipes.map(serializeRecipe).toList();
  }

  /// Deserialize multiple recipes from batch data
  static List<Recipe> deserializeRecipeBatch(
    List<Map<String, dynamic>> recipesData,
  ) {
    return recipesData.asMap().entries.map((entry) {
      final index = entry.key;
      final data = entry.value;
      return deserializeRecipe(data, 'recipe_$index');
    }).toList();
  }

  /// Validate batch recipe data
  static List<String> validateRecipeBatch(
    List<Map<String, dynamic>> recipesData,
  ) {
    final errors = <String>[];

    for (int i = 0; i < recipesData.length; i++) {
      if (!isValidRecipeData(recipesData[i])) {
        errors.add('Recipe at index $i has invalid data structure');
      }
    }

    return errors;
  }
}
