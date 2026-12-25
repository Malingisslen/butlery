import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:clock/clock.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/models/shared_content/base_shared_content_model.dart';
import 'package:butlery/models/shared_content/shared_content_status_mixin.dart';
import 'package:butlery/models/shared_content/copy_on_write_mixin.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/serialization_utils.dart' as utils;
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/week_template_entry.dart';

/// Shared menu model with copy-on-write collaboration support.
class SharedMenu extends BaseSharedContentModel<Map<String, List<Recipe>>>
    with SharedContentStatusMixin, CopyOnWriteSupport {
  final String menuTitle;
  final Map<String, List<Recipe>> menuSnapshot;
  final int totalRecipeCount;
  final List<String> categories;
  final bool allowCollaboration;
  final String? realtimeMenuId;
  final bool _isOriginalReference;
  final bool _copyOnWriteTriggered;
  final String? _originalOwnerStaticCopyId;
  final int _activeCollaboratorCount;

  /// BUT-2522: set on a saved week template, which keeps its dishes in
  /// [templateEntries] and leaves [menuSnapshot] empty. Null on a menu.
  final String? templateKind;
  final List<WeekTemplateEntry> templateEntries;

  static const String weekTemplateKind = 'week';

  bool get isWeekTemplate => templateKind == weekTemplateKind;

  /// BUT-648: Schema version for lazy migration on read.
  /// Default 1 — old docs without this field are treated as v1.
  final int schemaVersion;

  SharedMenu({
    required super.id,
    required super.sharedByUserId,
    required super.sharedByDisplayName,
    DateTime? sharedAt,
    super.shareMessage,
    super.viewCount = 0,
    super.engagementCount = 0,
    super.dismissalCount = 0,
    required this.menuTitle,
    required this.menuSnapshot,
    this.allowCollaboration = false,
    this.realtimeMenuId,
    // Copy-on-write fields
    bool isOriginalReference = true,
    bool copyOnWriteTriggered = false,
    String? originalOwnerStaticCopyId,
    int activeCollaboratorCount = 0,
    this.schemaVersion = 1,
    this.templateKind,
    this.templateEntries = const [],
  }) : _isOriginalReference = isOriginalReference,
       _copyOnWriteTriggered = copyOnWriteTriggered,
       _originalOwnerStaticCopyId = originalOwnerStaticCopyId,
       _activeCollaboratorCount = activeCollaboratorCount,
       totalRecipeCount = menuSnapshot.values.fold(
         0,
         (totalCount, recipes) => totalCount + recipes.length,
       ),
       categories = menuSnapshot.keys.toList(),
       super(sharedAt: sharedAt ?? clock.now());

  factory SharedMenu.create({
    required String sharedByUserId,
    required String sharedByDisplayName,
    required List<String> sharedToUserIds,
    String? shareMessage,
    String? menuTitle,
    required Map<String, List<Recipe>> menuSnapshot,
    bool allowCollaboration = false,
    String? realtimeMenuId,
  }) {
    // The title is stored, so an unknown sharer gets a name-free title rather
    // than a label in the sender's language.
    final knownName = knownStoredName(sharedByDisplayName);
    final title =
        menuTitle ??
        (knownName == null
            ? AppLocale.current.menuCardSharedMenu
            : AppLocale.current.sharedMenuTitlePattern(knownName));

    return SharedMenu(
      id: const Uuid().v4(),
      sharedByUserId: sharedByUserId,
      sharedByDisplayName: sharedByDisplayName,
      shareMessage: shareMessage,
      menuTitle: title,
      menuSnapshot: menuSnapshot,
      allowCollaboration: allowCollaboration,
      realtimeMenuId: realtimeMenuId,
    );
  }

  @override
  String get contentTypeName => 'menu';

  @override
  Map<String, List<Recipe>> get contentSnapshot => menuSnapshot;

  @override
  String getContentTitle() => menuTitle;

  @override
  String getContentDescription() => menuSummary;

  @override
  BaseSharedContentModel<Map<String, List<Recipe>>> copyWithStatus({
    int? viewCount,
    int? engagementCount,
    int? dismissalCount,
  }) {
    return copyWith(
      viewCount: viewCount,
      importCount: engagementCount,
      dismissalCount: dismissalCount,
    );
  }

  SharedMenu copyWith({
    int? viewCount,
    int? importCount,
    int? dismissalCount,
    bool? allowCollaboration,
    String? realtimeMenuId,
    bool? isOriginalReference,
    bool? copyOnWriteTriggered,
    String? originalOwnerStaticCopyId,
    int? activeCollaboratorCount,
    int? schemaVersion,
  }) {
    return SharedMenu(
      id: id,
      sharedByUserId: sharedByUserId,
      sharedByDisplayName: sharedByDisplayName,
      shareMessage: shareMessage,
      sharedAt: sharedAt,
      viewCount: viewCount ?? this.viewCount,
      engagementCount: importCount ?? engagementCount,
      dismissalCount: dismissalCount ?? this.dismissalCount,
      menuTitle: menuTitle,
      menuSnapshot: menuSnapshot,
      allowCollaboration: allowCollaboration ?? this.allowCollaboration,
      realtimeMenuId: realtimeMenuId ?? this.realtimeMenuId,
      isOriginalReference: isOriginalReference ?? this.isOriginalReference,
      copyOnWriteTriggered: copyOnWriteTriggered ?? this.copyOnWriteTriggered,
      originalOwnerStaticCopyId:
          originalOwnerStaticCopyId ?? this.originalOwnerStaticCopyId,
      activeCollaboratorCount:
          activeCollaboratorCount ?? this.activeCollaboratorCount,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      templateKind: templateKind,
      templateEntries: templateEntries,
    );
  }

  @override
  bool get isOriginalReference => _isOriginalReference;

  @override
  bool get copyOnWriteTriggered => _copyOnWriteTriggered;

  @override
  String? get originalOwnerStaticCopyId => _originalOwnerStaticCopyId;

  @override
  int get activeCollaboratorCount => _activeCollaboratorCount;

  @override
  SharedMenu triggerCopyOnWrite({
    required String editingUserId,
    required String staticCopyId,
  }) {
    if (copyOnWriteTriggered || editingUserId == sharedByUserId) {
      return this;
    }

    return copyWith(
      isOriginalReference: false,
      copyOnWriteTriggered: true,
      originalOwnerStaticCopyId: staticCopyId,
      activeCollaboratorCount: 1,
    );
  }

  @override
  SharedMenu addActiveCollaborator(String userId) {
    if (!copyOnWriteTriggered) {
      return this;
    }
    return copyWith(activeCollaboratorCount: activeCollaboratorCount + 1);
  }

  int get importCount => engagementCount;

  Map<String, List<Recipe>> createImportMenu({required String newOwnerId}) {
    final importedMenu = <String, List<Recipe>>{};

    menuSnapshot.forEach((category, recipes) {
      importedMenu[category] = recipes.map((recipe) {
        final attribution =
            '\n\n${AppLocale.current.importedFromMenu(
              storedNameOr(
                sharedByDisplayName,
                AppLocale.current.displayUnknownUser,
              ),
              menuTitle,
            )}';
        final newDescription = recipe.description.isNotEmpty
            ? '${recipe.description}$attribution'
            : '${AppLocale.current.importedRecipeLabel}$attribution';

        return recipe.copyWith(
          description: newDescription,
          lastCookedAt: null,
        );
      }).toList();
    });

    return importedMenu;
  }

  bool get allowImport => totalRecipeCount > 0;

  String get menuSummary {
    final parts = <String>[];
    for (final entry in menuSnapshot.entries) {
      final categoryName = entry.key.toLowerCase();
      final count = entry.value.length;
      if (count > 0) {
        parts.add('$count $categoryName');
      }
    }
    return parts.join(', ');
  }

  @override
  String get timeAgoText {
    return ContextualTimeFormatter.standard(sharedAt);
  }

  @override
  double get conversionRate {
    if (viewCount == 0) return 0.0;
    return (importCount / viewCount) * 100.0;
  }

  bool get hasContent => totalRecipeCount > 0;

  String? get mostPopularCategory {
    if (menuSnapshot.isEmpty) return null;

    String? topCategory;
    int maxCount = 0;

    for (final entry in menuSnapshot.entries) {
      if (entry.value.length > maxCount) {
        maxCount = entry.value.length;
        topCategory = entry.key;
      }
    }

    return topCategory;
  }

  Map<String, dynamic> toFirestore() {
    final menuData = <String, dynamic>{};
    for (final entry in menuSnapshot.entries) {
      // A dish the sender is only invited to is not theirs to pass on.
      final dishes = entry.value.where((r) => r.invitation == null);
      menuData[entry.key] = dishes.map((recipe) {
        final recipeData = recipe.toMenuDish();

        if (recipeData['createdAt'] is DateTime) {
          recipeData['createdAt'] = AppTimestamp.fromDateTime(
            recipe.createdAt,
          ).toFirestore();
        }
        if (recipeData['updatedAt'] is DateTime) {
          recipeData['updatedAt'] = AppTimestamp.fromDateTime(
            recipe.updatedAt,
          ).toFirestore();
        }

        return recipeData;
      }).toList();
    }

    return {
      ...getCommonFirestoreFields(),
      ...getCopyOnWriteFirestoreFields(),
      'menuTitle': menuTitle,
      'menuSnapshot': menuData,
      'totalRecipeCount': totalRecipeCount,
      'categories': categories,
      'allowCollaboration': allowCollaboration,
      if (realtimeMenuId != null) 'realtimeMenuId': realtimeMenuId,
      'schemaVersion': schemaVersion,
      if (templateKind != null) 'templateKind': templateKind,
      if (templateKind != null || templateEntries.isNotEmpty)
        'templateEntries': templateEntries.map((e) => e.toMap()).toList(),
    };
  }

  factory SharedMenu.fromFirestore(Map<String, dynamic> data, String id) {
    return SharedMenu.fromMap(id, data);
  }

  factory SharedMenu.fromMap(String id, Map<String, dynamic> data) {
    try {
      final menuData = (data['menuSnapshot'] as Map<String, dynamic>?)
          .orEmpty();
      final reconstructedMenu = <String, List<Recipe>>{};

      for (final entry in menuData.entries) {
        final recipeList = <Recipe>[];
        final recipes = (entry.value as List<dynamic>?).orEmpty();

        for (final recipeData in recipes) {
          try {
            final recipeMap = recipeData as Map<String, dynamic>;
            final storedTitle = utils.SerializationUtils.safeString(
              recipeMap,
              'title',
              defaultValue: 'Untitled Recipe',
            );
            final title = RecipeCore.withoutOwnerCopySuffix(storedTitle);
            final recipe = Recipe(
              core: RecipeCore(
                id: utils.SerializationUtils.safeString(recipeMap, 'id'),
                title: title,
                isOwnerCopy:
                    utils.SerializationUtils.safeBool(
                      recipeMap,
                      'isOwnerCopy',
                    ) ||
                    title != storedTitle,
                description: utils.SerializationUtils.safeString(
                  recipeMap,
                  'description',
                ),
                ingredients: utils.SerializationUtils.safeStringList(
                  recipeMap,
                  'ingredients',
                ),
                // Amounts and units for the shopping list; without them a
                // shared or saved menu loaded into the editor shops raw lines.
                structuredIngredients: RecipeIngredient.listFromJson(
                  recipeMap['structuredIngredients'],
                ),
                instructions: utils.SerializationUtils.safeStringList(
                  recipeMap,
                  'instructions',
                ),
                instructionSections: RecipeCore.instructionSectionsFromRaw(
                  recipeMap['instructionSections'],
                ),
                // A missing part must stay missing on a shared menu (BUT-2519).
                embeddedParts: EmbeddedPart.listFromRaw(
                  recipeMap['embeddedParts'],
                ),
                imageUrls: utils.SerializationUtils.safeStringList(
                  recipeMap,
                  'imageUrls',
                ),
                mealType: utils.SerializationUtils.safeString(
                  recipeMap,
                  'mealType',
                  defaultValue: 'Middag',
                ),
                portions: utils.SerializationUtils.safeNullableInt(
                  recipeMap,
                  'portions',
                ),
                yieldText: utils.SerializationUtils.safeNullableString(
                  recipeMap,
                  'yieldText',
                ),
                timeMinutes: utils.SerializationUtils.safeNullableInt(
                  recipeMap,
                  'timeMinutes',
                ),
                rating: utils.SerializationUtils.safeNullableDouble(
                  recipeMap,
                  'rating',
                ),
                personalTagIds: utils.SerializationUtils.safeStringList(
                  recipeMap,
                  'personalTagIds',
                ),
                sourceUrl: utils.SerializationUtils.safeNullableString(
                  recipeMap,
                  'sourceUrl',
                ),
                sourceAuthor: utils.SerializationUtils.safeNullableString(
                  recipeMap,
                  'sourceAuthor',
                ),
                createdAt: utils.SerializationUtils.safeDateTime(
                  recipeMap,
                  'createdAt',
                ).orNow(),
                updatedAt: utils.SerializationUtils.safeDateTime(
                  recipeMap,
                  'updatedAt',
                ).orNow(),
                lastCookedAt: utils.SerializationUtils.safeDateTime(
                  recipeMap,
                  'lastCookedAt',
                ),
                // The dish credit line (BUT-2221, BUT-2339) reads this.
                createdBy: utils.SerializationUtils.safeNullableString(
                  recipeMap,
                  'createdBy',
                ),
              ),
              type: RecipeType.shared,
              rev: Recipe.menuDishRev,
            );
            recipeList.add(recipe);
          } catch (e) {
            continue;
          }
        }
        reconstructedMenu[entry.key] = recipeList;
      }

      final commonFields =
          BaseSharedContentModel.parseCommonFieldsFromFirestore(data);
      final cowFields = CopyOnWriteSupport.parseCopyOnWriteFieldsFromFirestore(
        data,
      );

      return SharedMenu(
        id: id,
        sharedByUserId: commonFields['sharedByUserId'] as String,
        sharedByDisplayName: commonFields['sharedByDisplayName'] as String,
        sharedAt: commonFields['sharedAt'] as DateTime,
        shareMessage: commonFields['shareMessage'] as String?,
        viewCount: commonFields['viewCount'] as int,
        engagementCount: commonFields['engagementCount'] as int,
        dismissalCount: commonFields['dismissalCount'] as int,
        menuTitle: utils.SerializationUtils.safeString(
          data,
          'menuTitle',
          defaultValue: '?',
        ),
        menuSnapshot: reconstructedMenu,
        allowCollaboration: utils.SerializationUtils.safeBool(
          data,
          'allowCollaboration',
          defaultValue: false,
        ),
        realtimeMenuId: utils.SerializationUtils.safeNullableString(
          data,
          'realtimeMenuId',
        ),
        isOriginalReference: cowFields['isOriginalReference'] as bool,
        copyOnWriteTriggered: cowFields['copyOnWriteTriggered'] as bool,
        originalOwnerStaticCopyId:
            cowFields['originalOwnerStaticCopyId'] as String?,
        activeCollaboratorCount: cowFields['activeCollaboratorCount'] as int,
        schemaVersion: data['schemaVersion'] as int? ?? 1,
        templateKind: utils.SerializationUtils.safeNullableString(
          data,
          'templateKind',
        ),
        templateEntries: WeekTemplateEntry.listFrom(data['templateEntries']),
      );
    } catch (e) {
      rethrow;
    }
  }

  Map<String, dynamic> toJson() {
    final menuData = <String, dynamic>{};
    for (final entry in menuSnapshot.entries) {
      menuData[entry.key] = entry.value
          .map((recipe) => recipe.toJson())
          .toList();
    }

    return {
      ...getCommonJsonFields(),
      ...getCopyOnWriteJsonFields(),
      'menuTitle': menuTitle,
      'menuSnapshot': menuData,
      'totalRecipeCount': totalRecipeCount,
      'categories': categories,
      'allowCollaboration': allowCollaboration,
      if (realtimeMenuId != null) 'realtimeMenuId': realtimeMenuId,
      'schemaVersion': schemaVersion,
      if (templateKind != null) 'templateKind': templateKind,
      if (templateKind != null || templateEntries.isNotEmpty)
        'templateEntries': templateEntries.map((e) => e.toMap()).toList(),
    };
  }

  factory SharedMenu.fromJson(Map<String, dynamic> json) {
    final menuData = (json['menuSnapshot'] as Map<String, dynamic>?).orEmpty();
    final reconstructedMenu = <String, List<Recipe>>{};

    for (final entry in menuData.entries) {
      final recipeList = <Recipe>[];
      final recipes = (entry.value as List<dynamic>?).orEmpty();

      for (final recipeData in recipes) {
        try {
          recipeList.add(Recipe.fromJson(recipeData as Map<String, dynamic>));
        } catch (e) {
          continue;
        }
      }
      reconstructedMenu[entry.key] = recipeList;
    }

    final commonFields = BaseSharedContentModel.parseCommonFieldsFromJson(json);
    final cowFields = CopyOnWriteSupport.parseCopyOnWriteFieldsFromJson(json);

    return SharedMenu(
      id: commonFields['id'] as String,
      sharedByUserId: commonFields['sharedByUserId'] as String,
      sharedByDisplayName: commonFields['sharedByDisplayName'] as String,
      sharedAt: commonFields['sharedAt'] as DateTime,
      shareMessage: commonFields['shareMessage'] as String?,
      viewCount: commonFields['viewCount'] as int,
      engagementCount: commonFields['engagementCount'] as int,
      dismissalCount: commonFields['dismissalCount'] as int,
      menuTitle: (json['menuTitle'] as String?).orDefault('?'),
      menuSnapshot: reconstructedMenu,
      allowCollaboration: (json['allowCollaboration'] as bool?).orFalse(),
      realtimeMenuId: json['realtimeMenuId']?.toString(),
      isOriginalReference: cowFields['isOriginalReference'] as bool,
      copyOnWriteTriggered: cowFields['copyOnWriteTriggered'] as bool,
      originalOwnerStaticCopyId:
          cowFields['originalOwnerStaticCopyId'] as String?,
      activeCollaboratorCount: cowFields['activeCollaboratorCount'] as int,
      schemaVersion: json['schemaVersion'] as int? ?? 1,
      templateKind: json['templateKind'] is String
          ? json['templateKind'] as String
          : null,
      templateEntries: WeekTemplateEntry.listFrom(json['templateEntries']),
    );
  }

  @override
  String toString() {
    return 'SharedMenu(id: $id, title: $menuTitle, sharedBy: $sharedByDisplayName, recipes: $totalRecipeCount, CoW: ${copyOnWriteTriggered ? 'collaborative' : 'original'})';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SharedMenu && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
