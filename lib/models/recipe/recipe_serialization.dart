import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe/recipe_owner_fields.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/serialization_utils.dart';

/// Recipe serialization (JSON, Firestore, export/import formats).
class RecipeSerialization {
  /// Serialize recipe to JSON format
  static Map<String, dynamic> toJson(Recipe recipe) {
    return {
      'core': recipe.core.toJson(),
      'type': recipe.type.index,
      'socialData': recipe.socialData?.toJson(),
      'realtimeData': recipe.realtimeData?.toJson(),
      'offlineData': recipe.offlineData?.toJson(),
      'rev': ?recipe.rev,
    };
  }

  /// Deserialize recipe from JSON format
  static Recipe fromJson(Map<String, dynamic> json) {
    return Recipe(
      core: RecipeCore.fromJson(json['core'] as Map<String, dynamic>? ?? json)
        ..origin = RecipeOrigin.fromStored(json),
      type: SerializationUtils.safeEnumByIndex(
        json['type'],
        RecipeType.values,
        RecipeType.personal,
      ),
      socialData: json['socialData'] != null
          ? RecipeSocialData.fromJson(
              json['socialData'] as Map<String, dynamic>,
            )
          : null,
      realtimeData: json['realtimeData'] != null
          ? RecipeRealtimeData.fromJson(
              json['realtimeData'] as Map<String, dynamic>,
            )
          : null,
      offlineData: json['offlineData'] != null
          ? RecipeOfflineData.fromJson(
              json['offlineData'] as Map<String, dynamic>,
            )
          : null,
      // A device copy without one is a write whose base is not known.
      rev: SerializationUtils.safeNullableInt(json, 'rev'),
    );
  }

  /// Serialize recipe to Firestore format
  static Map<String, dynamic> toFirestore(Recipe recipe) {
    return {
      'core': recipe.core.toFirestore(),
      'type': recipe.type.index,
      'socialData': recipe.socialData?.toJson(),
      'realtimeData': recipe.realtimeData?.toJson(),
      // Don't include offline data in Firestore
    };
  }

  /// A dish as a menu stores it (BUT-2214): the recipe's core, flat, without
  /// what is the owner's alone ([RecipeOwnerFields.dishOf]). A menu is read by
  /// other people, so the social and realtime blocks, which carry display
  /// names, stay out.
  static Map<String, dynamic> toMenuDish(Recipe recipe) =>
      RecipeOwnerFields.dishOf(recipe.core);

  /// A stored dish, marked as one ([Recipe.isMenuDish]). A menu written before
  /// BUT-2214 holds whole recipes.
  static Recipe fromMenuDish(String id, Map<String, dynamic> data) {
    final read = fromMap(id, data);
    return Recipe(
      core: read.core..origin = null,
      type: read.type,
      socialData: read.socialData,
      realtimeData: read.realtimeData,
      rev: Recipe.menuDishRev,
    );
  }

  /// The key the device's own copy of a recipe keeps the page text under
  /// ([RecipeCore.sourceText]), beside [toJson]'s keys.
  static const String deviceSourceTextKey = 'sourceText';

  /// Where the photos the user removed ([RecipeCore.removedPhotoUrls]) are
  /// kept, in the device's own copy and beside `core` in Firestore. The server
  /// function reads the same name.
  static const String removedPhotosKey = 'removedPhotoUrls';

  /// [recipe] as the device keeps it between sessions: [toJson] plus where it
  /// came from, read back with [fromJson]. A backup is built from [toJson] and
  /// so does not say.
  static Map<String, dynamic> toCacheJson(Recipe recipe) => {
    ...toJson(recipe),
    ...?recipe.core.origin?.toMap(),
  };

  /// The device's own copy of [recipe], the offline queue's row: [toCacheJson]
  /// plus the page text and the removed photos, which nothing else
  /// serializes. Read back with [fromDeviceJson] by the queue's sender, so a
  /// recipe saved offline still hands both over when it reaches the server.
  static Map<String, dynamic> toDeviceJson(Recipe recipe) {
    final json = toCacheJson(recipe);
    final text = recipe.core.sourceText;
    if (text != null) json[deviceSourceTextKey] = text;
    final removed = recipe.core.removedPhotoUrls;
    if (removed != null && removed.isNotEmpty) json[removedPhotosKey] = removed;
    return json;
  }

  /// Carries over to [json], a new save's device row, what [unsent], the row
  /// it replaces, holds for the server and the save itself was read back
  /// without: the page text, the removed photos and where the recipe came from.
  static void keepUnsent(
    Map<String, dynamic> json,
    Map<String, dynamic> unsent,
  ) {
    final text = unsent[deviceSourceTextKey];
    if (text is String) json.putIfAbsent(deviceSourceTextKey, () => text);
    final removed = {
      ..._removedPhotos(unsent),
      ..._removedPhotos(json),
    };
    if (removed.isNotEmpty) json[removedPhotosKey] = removed.toList();
    for (final key in RecipeOrigin.keys) {
      final value = unsent[key];
      if (value is String) json.putIfAbsent(key, () => value);
    }
  }

  static List<String> _removedPhotos(Map<String, dynamic> json) {
    final links = json[removedPhotosKey];
    return links is List ? links.whereType<String>().toList() : const [];
  }

  /// [fromJson] plus the page text and removed photos [toDeviceJson] kept.
  static Recipe fromDeviceJson(Map<String, dynamic> json) {
    final recipe = fromJson(json);
    final text = json[deviceSourceTextKey];
    final removed = _removedPhotos(json);
    if (text is! String && removed.isEmpty) return recipe;
    return Recipe(
      core: recipe.core.copyWith(
        sourceText: text is String ? text : null,
        removedPhotoUrls: removed.isEmpty ? null : removed,
        updatedAt: recipe.core.updatedAt,
      ),
      type: recipe.type,
      socialData: recipe.socialData,
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );
  }

  /// Deserialize recipe from repository data map (removes Firebase dependency)
  static Recipe fromMap(String id, Map<String, dynamic> data) {
    // Handle both nested and flat structures for backward compatibility
    final coreData = data['core'] as Map<String, dynamic>? ?? data;

    return Recipe(
      core: RecipeCore.fromMap(id, coreData)
        ..origin = RecipeOrigin.fromStored(data),
      type: SerializationUtils.safeEnumByIndex(
        data['type'],
        RecipeType.values,
        RecipeType.personal,
      ),
      socialData: data['socialData'] != null
          ? RecipeSocialData.fromJson(
              data['socialData'] as Map<String, dynamic>,
            )
          : null,
      realtimeData: data['realtimeData'] != null
          ? RecipeRealtimeData.fromJson(
              data['realtimeData'] as Map<String, dynamic>,
            )
          : null,
      // The server's own document: a recipe saved before revisions existed
      // is revision 0.
      rev: SerializationUtils.safeNullableInt(data, 'rev') ?? 0,
    );
  }

  /// Deserialize recipe from Firestore document
  static Recipe fromFirestore(DocumentSnapshot doc) {
    return fromMap(doc.id, doc.data() as Map<String, dynamic>);
  }

  /// Serialize multiple recipes to JSON
  static List<Map<String, dynamic>> toJsonBatch(List<Recipe> recipes) {
    return recipes.map(toJson).toList();
  }

  /// Deserialize multiple recipes from JSON
  static List<Recipe> fromJsonBatch(List<Map<String, dynamic>> jsonList) {
    return jsonList.map(fromJson).toList();
  }

  /// Serialize multiple recipes to Firestore format
  static List<Map<String, dynamic>> toFirestoreBatch(List<Recipe> recipes) {
    return recipes.map(toFirestore).toList();
  }

  /// Deserialize multiple recipes from Firestore documents
  static List<Recipe> fromFirestoreBatch(List<DocumentSnapshot> docs) {
    return docs.map(fromFirestore).toList();
  }

  /// Serialize only core recipe data
  static Map<String, dynamic> toCoreJson(Recipe recipe) {
    return recipe.core.toJson();
  }

  /// Serialize only social data
  static Map<String, dynamic>? toSocialJson(Recipe recipe) {
    return recipe.socialData?.toJson();
  }

  /// Serialize only realtime data
  static Map<String, dynamic>? toRealtimeJson(Recipe recipe) {
    return recipe.realtimeData?.toJson();
  }

  /// Serialize only offline data
  static Map<String, dynamic>? toOfflineJson(Recipe recipe) {
    return recipe.offlineData?.toJson();
  }

  /// Validate JSON structure before deserialization
  static bool isValidJsonStructure(Map<String, dynamic> json) {
    // Check required fields
    if (!json.containsKey('core')) return false;
    if (!json.containsKey('type')) return false;

    // Validate core structure
    final core = json['core'];
    if (core is! Map<String, dynamic>) return false;

    final coreRequiredFields = [
      'id',
      'title',
      'description',
      'ingredients',
      'instructions',
      'mealType',
    ];
    for (final field in coreRequiredFields) {
      if (!core.containsKey(field)) return false;
    }

    // Validate type
    final type = json['type'];
    if (type is! int || type < 0 || type >= RecipeType.values.length) {
      return false;
    }

    return true;
  }

  /// Validate Firestore document structure
  static bool isValidFirestoreStructure(Map<String, dynamic> data) {
    // Firestore validation is similar to JSON but with timestamp handling
    return isValidJsonStructure(data);
  }

  /// Sanitize JSON data before deserialization
  static Map<String, dynamic> sanitizeJsonData(Map<String, dynamic> json) {
    final sanitized = Map<String, dynamic>.from(json);

    // Ensure type is valid
    final type = (sanitized['type'] as int?).orZero();
    sanitized['type'] = type.clamp(0, RecipeType.values.length - 1);

    // Sanitize core data if needed
    if (sanitized['core'] is Map<String, dynamic>) {
      sanitized['core'] = _sanitizeCoreData(
        sanitized['core'] as Map<String, dynamic>,
      );
    }

    return sanitized;
  }

  /// Sanitize core recipe data
  static Map<String, dynamic> _sanitizeCoreData(Map<String, dynamic> core) {
    final sanitized = Map<String, dynamic>.from(core);

    // Ensure required string fields are strings
    sanitized['title'] = (sanitized['title']?.toString()).orEmpty();
    sanitized['description'] = (sanitized['description']?.toString()).orEmpty();
    sanitized['mealType'] = (sanitized['mealType']?.toString()).orDefault(
      'Middag',
    );

    // Ensure list fields are lists
    if (sanitized['ingredients'] is! List) {
      sanitized['ingredients'] = <String>[];
    } else {
      sanitized['ingredients'] = (sanitized['ingredients'] as List)
          .map((item) => (item?.toString()).orEmpty())
          .where((item) => item.isNotEmpty)
          .toList();
    }

    if (sanitized['instructions'] is! List) {
      sanitized['instructions'] = <String>[];
    } else {
      sanitized['instructions'] = (sanitized['instructions'] as List)
          .map((item) => (item?.toString()).orEmpty())
          .where((item) => item.isNotEmpty)
          .toList();
    }

    if (sanitized['imageUrls'] is! List) {
      sanitized['imageUrls'] = <String>[];
    } else {
      sanitized['imageUrls'] = (sanitized['imageUrls'] as List)
          .map((item) => (item?.toString()).orEmpty())
          .where((item) => item.isNotEmpty)
          .toList();
    }

    // Handle personalTagIds (can be null)
    if (sanitized['personalTagIds'] != null &&
        sanitized['personalTagIds'] is! List) {
      sanitized['personalTagIds'] = <String>[];
    } else if (sanitized['personalTagIds'] is List) {
      sanitized['personalTagIds'] = (sanitized['personalTagIds'] as List)
          .map((item) => (item?.toString()).orEmpty())
          .where((item) => item.isNotEmpty)
          .toList();
    }

    return sanitized;
  }

  /// Export recipe to simplified format for sharing
  static Map<String, dynamic> toSimpleExport(Recipe recipe) {
    return {
      'title': recipe.core.title,
      'description': recipe.core.description,
      'ingredients': recipe.core.ingredients,
      'instructions': recipe.core.instructions,
      'mealType': recipe.core.mealType,
      'portions': recipe.core.portions,
      'timeMinutes': recipe.core.timeMinutes,
      'rating': recipe.core.rating,
      'personalTagIds': recipe.core.personalTagIds,
      'imageUrls': recipe.core.imageUrls,
      'thumbnailUrl': recipe.core.thumbnailUrl,
      'sourceUrl': recipe.core.sourceUrl,
      'sourceAuthor': recipe.core.sourceAuthor,
      'exportedAt': clock.now().toIso8601String(),
      'exportFormat': 'butlery-simple-v1',
    };
  }

  /// Import recipe from simplified format
  static Recipe fromSimpleImport(
    Map<String, dynamic> data, {
    String? importedBy,
    RecipeType type = RecipeType.personal,
  }) {
    return Recipe(
      core: RecipeCore(
        title: (data['title']?.toString()).orDefault('Importerat recept'),
        description: (data['description']?.toString()).orEmpty(),
        ingredients: data['ingredients'] is List
            ? List<String>.from(data['ingredients'])
            : [],
        instructions: data['instructions'] is List
            ? List<String>.from(data['instructions'])
            : [],
        instructionSections: RecipeCore.instructionSectionsFromRaw(
          data['instructionSections'],
        ),
        embeddedParts: EmbeddedPart.listFromRaw(data['embeddedParts']),
        mealType: MealTypes.normalize(
          (data['mealType']?.toString()).orDefault('Middag'),
        ),
        portions: data['portions'] as int?,
        timeMinutes: data['timeMinutes'] as int?,
        rating: (data['rating'] as num?)?.toDouble(),
        personalTagIds: data['personalTagIds'] is List
            ? List<String>.from(data['personalTagIds'])
            : null,
        imageUrls: data['imageUrls'] is List
            ? List<String>.from(data['imageUrls'])
            : [],
        thumbnailUrl: data['thumbnailUrl']?.toString(),
        sourceUrl: data['sourceUrl']?.toString(),
        sourceAuthor: data['sourceAuthor']?.toString(),
        createdBy: importedBy,
      ),
      type: type,
    );
  }

  /// Get compressed representation for storage optimization
  static Map<String, dynamic> toCompressed(Recipe recipe) {
    final compressed = <String, dynamic>{};

    // Use shorter field names
    compressed['t'] = recipe.core.title;
    compressed['d'] = recipe.core.description;
    compressed['i'] = recipe.core.ingredients;
    compressed['s'] = recipe.core.instructions;
    compressed['m'] = recipe.core.mealType;
    compressed['ty'] = recipe.type.index;

    // Optional fields only if not null/empty
    if (recipe.core.portions != null) compressed['p'] = recipe.core.portions;
    if (recipe.core.timeMinutes != null) {
      compressed['tm'] = recipe.core.timeMinutes;
    }
    if (recipe.core.rating != null) compressed['r'] = recipe.core.rating;
    if (recipe.core.personalTagIds != null &&
        recipe.core.personalTagIds!.isNotEmpty) {
      compressed['pt'] = recipe.core.personalTagIds;
    }
    if (recipe.core.imageUrls.isNotEmpty) {
      compressed['img'] = recipe.core.imageUrls;
    }
    if (recipe.core.thumbnailUrl != null) {
      compressed['thu'] = recipe.core.thumbnailUrl;
    }
    if (recipe.core.sourceUrl != null) {
      compressed['src'] = recipe.core.sourceUrl;
    }
    if (recipe.core.sourceAuthor != null) {
      compressed['sa'] = recipe.core.sourceAuthor;
    }
    if (recipe.core.instructionSections != null) {
      compressed['is'] = recipe.core.instructionSections;
    }
    if (recipe.core.embeddedParts != null) {
      compressed['ep'] = [
        for (final p in recipe.core.embeddedParts!) p.toMap(),
      ];
    }

    return compressed;
  }

  /// Expand compressed representation
  static Recipe fromCompressed(Map<String, dynamic> compressed) {
    return Recipe(
      core: RecipeCore(
        title: (compressed['t']?.toString()).orEmpty(),
        description: (compressed['d']?.toString()).orEmpty(),
        ingredients: compressed['i'] is List
            ? List<String>.from(compressed['i'])
            : [],
        instructions: compressed['s'] is List
            ? List<String>.from(compressed['s'])
            : [],
        instructionSections: RecipeCore.instructionSectionsFromRaw(
          compressed['is'],
        ),
        embeddedParts: EmbeddedPart.listFromRaw(compressed['ep']),
        mealType: MealTypes.normalize(
          (compressed['m']?.toString()).orDefault('Middag'),
        ),
        portions: compressed['p'] as int?,
        timeMinutes: compressed['tm'] as int?,
        rating: (compressed['r'] as num?)?.toDouble(),
        personalTagIds: compressed['pt'] is List
            ? List<String>.from(compressed['pt'])
            : null,
        imageUrls: compressed['img'] is List
            ? List<String>.from(compressed['img'])
            : [],
        thumbnailUrl: compressed['thu']?.toString(),
        sourceUrl: compressed['src']?.toString(),
        sourceAuthor: compressed['sa']?.toString(),
      ),
      type: SerializationUtils.safeEnumByIndex(
        compressed['ty'],
        RecipeType.values,
        RecipeType.personal,
      ),
    );
  }
}
