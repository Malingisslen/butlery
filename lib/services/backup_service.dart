/// Backup and restore service for recipe export/import with cross-platform file operations and duplicate detection.

import 'package:clock/clock.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/repositories/firebase/modules/removed_recipe_tags.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/core/l10n/app_locale.dart';

class BackupService extends BaseService {
  BackupService({
    required UnifiedRecipeService Function() recipeService,
    required Future<Map<String, String>?> Function() tagNames,
  }) : _recipeService = recipeService,
       _tagNames = tagNames;

  // A closure: the recipe service is user-scoped and may not exist yet when
  // this service is registered.
  final UnifiedRecipeService Function() _recipeService;

  /// The user's personal tags by id, as the server has them; null when it did
  /// not answer.
  final Future<Map<String, String>?> Function() _tagNames;

  /// A tag list that cannot be read must not cost the recipes of the file.
  Future<Map<String, String>?> _tagNamesOrNull() async {
    try {
      return await _tagNames();
    } catch (e) {
      AppLogger.warning('Tags not read for the import: ${e.runtimeType}');
      return null;
    }
  }

  @override
  String get serviceName => 'BackupService';

  Future<BackupResult> exportToFile() async {
    try {
      final recipeService = _recipeService();
      final recipes = recipeService.recipes;

      if (recipes.isEmpty) {
        return BackupResult.error(AppLocale.current.backupNoRecipesToExport);
      }

      final jsonData = {
        'butlery_backup': {
          'version': '1.0',
          'exported_at': clock.now().toIso8601String(),
          'user_id': FirebaseAuthRepository().currentUser?.uid,
          'user_email': FirebaseAuthRepository().currentUser?.email,
          'recipe_count': recipes.length,
          'recipes': recipes.map((r) => r.toJson()).toList(),
        },
      };

      final jsonString = const JsonEncoder.withIndent('  ').convert(jsonData);

      final timestamp = clock.now();
      final filename =
          'butlery_backup_${timestamp.year}${timestamp.month.toString().padLeft(2, '0')}${timestamp.day.toString().padLeft(2, '0')}_${timestamp.hour.toString().padLeft(2, '0')}${timestamp.minute.toString().padLeft(2, '0')}.json';

      if (kIsWeb) {
        return BackupResult.error(AppLocale.current.backupPlatformNotSupported);
      } else if (Platform.isAndroid) {
        return await _saveToAndroidDownloads(
          jsonString,
          filename,
          recipes.length,
        );
      } else if (Platform.isIOS) {
        return await _saveToIOSDocuments(jsonString, filename, recipes.length);
      } else {
        return BackupResult.error(AppLocale.current.backupPlatformNotSupported);
      }
    } catch (e, stackTrace) {
      // The cause goes to the log, never to the user
      // (content-style-guide.md:94).
      AppLogger.error('Export misslyckades', e, 'BackupService', stackTrace);
      return BackupResult.unexpected();
    }
  }

  Future<BackupResult> _saveToAndroidDownloads(
    String content,
    String filename,
    int recipeCount,
  ) async {
    try {
      Directory? directory;

      try {
        final List<Directory>? dirs = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        if (dirs != null && dirs.isNotEmpty) {
          String path = dirs.first.path;
          final androidIndex = path.indexOf('/Android');
          if (androidIndex != -1) {
            path = '${path.substring(0, androidIndex)}/Download';
          }
          directory = Directory(path);
        }
      } catch (e) {
        directory = await getExternalStorageDirectory();
      }
      if (directory == null) {
        return BackupResult.error(
          AppLocale.current.backupCouldNotFindStorageDir,
        );
      }

      final butleryDir = Directory('${directory.path}/Butlery');
      if (!await butleryDir.exists()) {
        await butleryDir.create(recursive: true);
      }

      final file = File('${butleryDir.path}/$filename');
      await file.writeAsString(content);

      AppLogger.success('Backup sparad: ${file.path}');

      return BackupResult.success(
        message: AppLocale.current.backupSavedAndroid,
        filePath: file.path,
        recipeCount: recipeCount,
      );
    } catch (e, stackTrace) {
      AppLogger.error(
        'Kunde inte spara till Android',
        e,
        'BackupService',
        stackTrace,
      );
      return BackupResult.unexpected();
    }
  }

  Future<BackupResult> _saveToIOSDocuments(
    String content,
    String filename,
    int recipeCount,
  ) async {
    try {
      final directory = await getApplicationDocumentsDirectory();

      final butleryDir = Directory('${directory.path}/Butlery');
      if (!await butleryDir.exists()) {
        await butleryDir.create(recursive: true);
      }

      final file = File('${butleryDir.path}/$filename');
      await file.writeAsString(content);

      AppLogger.success('Backup sparad: ${file.path}');

      return BackupResult.success(
        message: AppLocale.current.backupSavedIos,
        filePath: file.path,
        recipeCount: recipeCount,
      );
    } catch (e, stackTrace) {
      AppLogger.error(
        'Kunde inte spara till iOS',
        e,
        'BackupService',
        stackTrace,
      );
      return BackupResult.unexpected();
    }
  }

  Future<ImportResult> importFromFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (file == null) {
        return ImportResult.cancelled();
      }

      final Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (e) {
        AppLogger.error(
          'Kunde inte läsa backupfilen: ${importFailureLabel(e)}',
          null,
          'BackupService',
        );
        return ImportResult.error(AppLocale.current.backupCouldNotReadFile);
      }

      final jsonString = utf8.decode(bytes);
      final jsonData = json.decode(jsonString);

      if (!jsonData.containsKey('butlery_backup') &&
          !jsonData.containsKey('butlery_export')) {
        return ImportResult.error(AppLocale.current.backupInvalidFile);
      }

      // Backward compatibility: support both legacy and current format
      final backupData =
          jsonData['butlery_backup'] ?? jsonData['butlery_export'];
      final recipesJson = backupData['recipes'] as List;
      final exporterId = backupData['user_id'];

      final recipeService = _recipeService();
      int successCount = 0;
      int skipCount = 0;
      final errors = <String>[];
      final skippedTitles = <String>[];
      Map<String, String>? tagNames;
      var askedForTags = false;

      for (final recipeJson in recipesJson) {
        try {
          final recipe = Recipe.fromJson(recipeJson);

          final existingRecipes = recipeService.recipes;
          final alreadyExists = existingRecipes.any(
            (r) =>
                r.title.toLowerCase() == recipe.title.toLowerCase() &&
                r.isOwnerCopy == recipe.isOwnerCopy,
          );

          if (alreadyExists) {
            skipCount++;
            skippedTitles.add(recipe.title);
            continue;
          }

          var draft = _restoredDraft(recipe, exporterId: exporterId);
          if (draft.core.personalTagIds?.isNotEmpty ?? false) {
            if (!askedForTags) {
              askedForTags = true;
              tagNames = await _tagNamesOrNull();
            }
            // A tag deleted or renamed since the backup was made (BUT-2715).
            // With no answer the tags stay as the file has them.
            if (tagNames != null) {
              draft = RemovedRecipeTags.onlyExisting(draft, tagNames);
            }
          }
          final added = await recipeService.personal.addUnifiedRecipe(draft);
          // addUnifiedRecipe reports a refusal instead of throwing.
          if (!added.isSuccess) {
            throw StateError('addUnifiedRecipe refused the recipe');
          }
          successCount++;
        } catch (e, stackTrace) {
          skipCount++;
          // BUT-1139: read nested `core.title` first (current Recipe.toJson()
          // shape), fall back to top-level `title` for any future flatter
          // shape, then to the generic label as a last resort.
          final coreMap = recipeJson['core'];
          final coreTitle = (coreMap is Map) ? coreMap['title'] : null;
          final label =
              coreTitle ??
              recipeJson['title'] ??
              AppLocale.current.backupUnknownRecipe;
          // Neither the title nor the exception text goes to the log: both
          // can carry the user's own recipe content.
          AppLogger.error(
            'Import av recept misslyckades: ${importFailureLabel(e)}',
            null,
            'BackupService',
            stackTrace,
          );
          errors.add('$label');
        }
      }

      return ImportResult(
        totalRecipes: recipesJson.length,
        successCount: successCount,
        skipCount: skipCount,
        exportDate: SerializationUtils.safeRequiredDateTime(
          backupData,
          'exported_at',
        ),
        exportEmail: backupData['user_email'],
        errors: errors,
        skippedTitles: skippedTitles,
      );
    } catch (e, stackTrace) {
      AppLogger.error(
        'Import misslyckades: ${importFailureLabel(e)}',
        null,
        'BackupService',
        stackTrace,
      );
      return ImportResult.unexpected();
    }
  }

  /// The dish and its source credit as a new recipe (BUT-2599). Left out on
  /// purpose: the allergen verdict and tag corrections (the save tags it
  /// again), profile and public flags, counters, related-recipe links (a
  /// restored recipe gets a new id) and the heirloom scan, whose file belongs
  /// to the old recipe.
  Recipe _restoredDraft(Recipe recipe, {required Object? exporterId}) {
    final core = recipe.core;
    final creator = core.createdBy;
    final own = creator.isNullOrEmpty || creator == exporterId;
    return Recipe(
      core: RecipeCore(
        id: '',
        title: core.title,
        description: core.description,
        ingredients: core.ingredients,
        structuredIngredients: core.structuredIngredients,
        instructions: core.instructions,
        instructionSections: core.instructionSections,
        // A missing part must survive a restore, or the dish reads
        // allergen-free (BUT-2519).
        embeddedParts: core.embeddedParts,
        imageUrls: core.imageUrls,
        thumbnailUrl: core.thumbnailUrl,
        mealType: core.mealType,
        portions: core.portions,
        yieldText: core.yieldText,
        timeMinutes: core.timeMinutes,
        prepTimeMinutes: core.prepTimeMinutes,
        cookTimeMinutes: core.cookTimeMinutes,
        cuisine: core.cuisine,
        difficulty: core.difficulty,
        nutritionInfo: core.nutritionInfo,
        rating: core.rating,
        personalTagIds: core.personalTagIds,
        personalTags: own ? core.personalTags : null,
        sourceUrl: core.sourceUrl.isNullOrWhitespace
            ? AppLocale.current.backupImportedFromBackup(
                _formatDate(clock.now()),
              )
            : core.sourceUrl,
        sourceAuthor: core.sourceAuthor,
        sourceArtefact: core.sourceArtefact,
        // The save makes the signed-in user the owner. Another person's id
        // here makes it leave behind what is theirs
        // (RecipeFactory.newPersonalFrom).
        createdBy: own ? '' : creator,
        isOwnerCopy: core.isOwnerCopy,
      ),
      type: RecipeType.personal,
    );
  }

  /// BUT-2230: a `FormatException` from `json.decode` prints an excerpt of
  /// the backup file, so an import failure is logged by its type alone.
  @visibleForTesting
  static String importFailureLabel(Object error) => '${error.runtimeType}';

  String _formatDate(DateTime date) {
    final months = [
      'januari',
      'februari',
      'mars',
      'april',
      'maj',
      'juni',
      'juli',
      'augusti',
      'september',
      'oktober',
      'november',
      'december',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}

class BackupResult {
  final bool success;
  final String message;
  final String? filePath;
  final int? recipeCount;

  /// True when an exception stopped the export. [message] then carries no
  /// exception text; the cause is only in the log.
  final bool unexpected;

  const BackupResult({
    required this.success,
    required this.message,
    this.filePath,
    this.recipeCount,
    this.unexpected = false,
  });

  factory BackupResult.success({
    required String message,
    required String filePath,
    required int recipeCount,
  }) {
    return BackupResult(
      success: true,
      message: message,
      filePath: filePath,
      recipeCount: recipeCount,
    );
  }

  factory BackupResult.error(String message) {
    return BackupResult(success: false, message: message);
  }

  /// An exception stopped the export; the cause is logged, not shown.
  factory BackupResult.unexpected() {
    return BackupResult(
      success: false,
      message: AppLocale.current.profileBackupNotSaved,
      unexpected: true,
    );
  }
}

class ImportResult {
  final bool success;
  final bool cancelled;
  final int totalRecipes;
  final int successCount;
  final int skipCount;
  final DateTime? exportDate;
  final String? exportEmail;
  final List<String> errors;
  final List<String> skippedTitles;
  final String? errorMessage;

  /// Recipes that were not saved; each one has an entry in [errors].
  int get failedCount => errors.length;

  /// True when an exception stopped the import. [errorMessage] then carries
  /// no exception text; the cause is only in the log.
  final bool unexpected;

  const ImportResult({
    this.success = true,
    this.cancelled = false,
    this.totalRecipes = 0,
    this.successCount = 0,
    this.skipCount = 0,
    this.exportDate,
    this.exportEmail,
    this.errors = const [],
    this.skippedTitles = const [],
    this.errorMessage,
    this.unexpected = false,
  });

  factory ImportResult.cancelled() {
    return const ImportResult(cancelled: true, success: false);
  }

  factory ImportResult.error(String message) {
    return ImportResult(success: false, errorMessage: message);
  }

  /// An exception stopped the import; the cause is logged, not shown.
  factory ImportResult.unexpected() {
    return ImportResult(
      success: false,
      errorMessage: AppLocale.current.profileRestoreNotRead,
      unexpected: true,
    );
  }
}
