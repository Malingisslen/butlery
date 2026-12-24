// lib/viewmodels/recipe_form/recipe_persistence_manager.dart

import 'package:clock/clock.dart';
import 'dart:async';
import 'package:uuid/uuid.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/heirloom_draft.dart';
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/services/import/heirloom_uploader.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/new_recipe_profile_default.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_image_manager.dart';
import 'package:butlery/viewmodels/recipe_form/image_management/offline_image_handoff.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/core/constants/upload_constants.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_permission_manager.dart';
import 'package:butlery/services/parsing/feedback/recipe_diff_calculator.dart';
import 'package:butlery/services/parsing/feedback/parse_correction_uploader.dart';
import 'package:butlery/repositories/parsing_correction_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics/first_recipe_source_milestone.dart';
import 'package:butlery/services/analytics/recipe_edit_analytics_emitter.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Manages recipe persistence with atomic save, fork, and delete operations.
class RecipePersistenceManager with ErrorHandlingMixin {
  final UnifiedRecipeService _recipeService;
  final RecipeFormState _state;
  final RecipeImageManager _imageManager;
  final RecipePermissionManager _permissionManager;
  final AnalyticsService? _analyticsService;
  final RecipeEditAnalyticsEmitter _editEmitter;
  final HeirloomUploader? _heirloomUploader;
  final _uuid = const Uuid();

  /// BUT-2280: the heirloom scan handed to this form by the photo import.
  /// Kept until a save lands, so a failed save can be retried with it.
  HeirloomDraft? pendingHeirloom;

  /// The images this form last saved, which the device copy then holds.
  List<String>? _imagesLastSaved;

  bool _isSaveInProgress = false;
  String? _currentSaveOperationId;

  /// Saves that arrived while another was in flight. Each waits on its own
  /// completer, which the in-flight save (or [dispose]) settles — BUT-1669.
  final Map<String, Completer<Recipe?>> _pendingSaveOperations = {};

  bool _isFirstRecipe = false;
  bool get isFirstRecipe => _isFirstRecipe;

  bool _disposed = false;
  bool get disposed => _disposed;

  RecipePersistenceManager({
    required UnifiedRecipeService recipeService,
    required RecipeFormState state,
    required RecipeImageManager imageManager,
    required RecipePermissionManager permissionManager,
    AnalyticsService? analyticsService,
    RecipeEditAnalyticsEmitter? editEmitter,
    HeirloomUploader? heirloomUploader,
  }) : _recipeService = recipeService,
       _heirloomUploader = heirloomUploader,
       _state = state,
       _imageManager = imageManager,
       _permissionManager = permissionManager,
       _analyticsService =
           analyticsService ?? ServiceLocator.tryGet<AnalyticsService>(),
       _editEmitter =
           editEmitter ??
           RecipeEditAnalyticsEmitter(
             analytics:
                 analyticsService ?? ServiceLocator.tryGet<AnalyticsService>(),
           );

  /// Saves recipe with atomic coordination, preventing concurrent saves and ensuring image upload completion.
  Future<Recipe?> saveRecipe({
    required void Function() onNotify,
  }) async {
    _isFirstRecipe = false;

    if (_disposed) {
      AppLogger.warning('⚠️ Save operation prevented - Manager disposed');
      return null;
    }

    if (_isSaveInProgress) {
      AppLogger.warning(
        '⚠️ Save operation already in progress - queuing request',
      );
      final operationId = _uuid.v4();
      final completer = Completer<Recipe?>();
      _pendingSaveOperations[operationId] = completer;

      // BUT-1669: the completer IS the synchronization primitive — the
      // in-flight save settles every queued one through
      // _completePendingSaveOperations. The old code ignored it and polled
      // `_isSaveInProgress` every 100 ms instead, then completed the completer
      // a second time, which threw StateError out of saveRecipe. Awaiting it
      // directly removes the double-complete, the poll, and the stale read:
      // the poll's disposed-exit fell through to a bare `_lastSaveResult`
      // field, so a queued save that never ran returned a PREVIOUS save's
      // recipe and its caller reported success. That field is gone; the
      // completer carries the result. dispose() settles pending waiters with
      // null so nothing hangs.
      try {
        return await completer.future;
      } finally {
        _pendingSaveOperations.remove(operationId);
      }
    }

    if (_state.isAutoSaving) {
      AppLogger.info(
        '⏳ Waiting for auto-save to complete before manual save...',
      );
      await Future.doWhile(() async {
        if (_disposed) return false;
        if (!_state.isAutoSaving) return false;
        await Future.delayed(const Duration(milliseconds: 50));
        return true;
      });
      // The loop above also ends when the form closes during the wait. Since
      // the first keystroke now writes a draft at once (P6-U08a, D-02), an
      // auto-save is usually in flight when Spara is tapped, so closing the
      // form here is an ordinary path: stop quietly instead of validating and
      // setting an error on a disposed RecipeFormState (BUT-1667).
      if (_disposed) {
        AppLogger.warning(
          '⚠️ Save operation prevented - Manager disposed while waiting for auto-save',
        );
        return null;
      }
    }

    if (!_state.isValid) {
      _state.setError(AppLocale.current.errorFillRequiredFields);
      return null;
    }

    if (!_permissionManager.canEdit) {
      _state.setError(AppLocale.current.errorNoPermissionToSave);
      return null;
    }

    _isSaveInProgress = true;
    _currentSaveOperationId = _uuid.v4();
    AppLogger.info(
      '🔒 Starting atomic save operation: $_currentSaveOperationId',
    );

    _state.setSaving(true);
    _state.clearError();

    var imageTooLarge = false;
    try {
      final result = await safeExecute<Recipe>(
        () async {
          if (_disposed) {
            throw Exception('Save operation cancelled - Manager disposed');
          }

          final recipeId = _state.isEditing
              ? _state.originalRecipe!.id
              : _uuid.v4();
          _imageManager.setActualRecipeId(recipeId);

          AppLogger.info(
            '🚀 Starting atomic recipe save process for: $recipeId',
          );

          if (_imageManager.pendingImages.isNotEmpty) {
            AppLogger.info(
              '📤 Waiting for ${_imageManager.pendingImages.length} images to upload before save...',
            );

            try {
              await _imageManager.uploadPendingImagesInBackground(
                recipeId,
                onProgress: (completed, total) {
                  AppLogger.info('📈 Upload progress: $completed/$total');
                  if (!_disposed) onNotify();
                },
              );

              if (_imageManager.pendingImages.isNotEmpty) {
                throw Exception('Image upload incomplete - cannot save recipe');
              }
              if (_imageManager.hasTooLargeImage) {
                imageTooLarge = true;
                throw Exception('Image too large - cannot save recipe');
              }

              AppLogger.info(
                '✅ All images uploaded successfully, proceeding with recipe save',
              );
            } catch (e) {
              AppLogger.error('❌ Image upload failed during recipe save: $e');
              throw Exception('Failed to upload images: $e');
            }
          }

          if (_disposed) {
            throw Exception(
              'Save operation cancelled - Manager disposed during image upload',
            );
          }

          final heirloomDraft = pendingHeirloom;
          final heirloom = heirloomDraft == null
              ? null
              : await _uploadHeirloom(heirloomDraft, recipeId);

          final handoff = OfflineImageHandoff(
            _imageManager,
            ServiceLocator.tryGet<OfflineService>(),
          );
          final images = _state.isEditing
              ? await handoff.keepQueuedImages(
                  recipeId,
                  _recipeService.currentUserId,
                  formHad: _imagesLastSaved ?? _state.originalRecipe!.imageUrls,
                  imageUrls: _imageManager.validImageUrls,
                  thumbnailUrl: _imageManager.firstThumbnailUrl,
                )
              : (
                  imageUrls: _imageManager.validImageUrls,
                  thumbnailUrl: _imageManager.firstThumbnailUrl,
                );
          final validImageUrls = images.imageUrls;
          AppLogger.info(
            '📝 Creating recipe with ${validImageUrls.length} validated image URLs',
          );

          final recipe = _withRemovedPhotos(
            _state.createRecipe(
              saving: _state.isEditing,
              recipeId: recipeId,
              imageUrls: validImageUrls,
              thumbnailUrl: images.thumbnailUrl,
              heirloom: heirloom,
            ),
            _imageManager.beginSave(validImageUrls),
          );

          Recipe savedRecipe;
          if (_state.isEditing) {
            AppLogger.info('📝 Updating existing recipe: $recipeId');
            final result = await _recipeService.personal.updateUnifiedRecipe(
              recipe,
            );
            if (result.isSuccess) {
              savedRecipe = recipe;
              _logRecipeEdited(recipeId, savedRecipe);
            } else {
              throw Exception(result.message ?? 'Failed to update recipe');
            }
          } else {
            AppLogger.info('📝 Creating new recipe: $recipeId');
            final result = await _recipeService.personal.addUnifiedRecipe(
              recipe,
            );
            if (result.isSuccess) {
              _stampOwner(recipe);
              savedRecipe = await _applyNewRecipeProfileDefault(
                _recipeService.getRecipeById(recipeId) ?? recipe,
              );
              _logRecipeCreated(validImageUrls, recipe);
            } else {
              throw Exception(result.message ?? 'Failed to create recipe');
            }
          }

          pendingHeirloom = null;
          _imagesLastSaved = validImageUrls;

          if (validImageUrls.isNotEmpty) {
            _analyticsService?.recipe.logRecipeImageUploaded(
              recipeId: recipeId,
              imageCount: validImageUrls.length,
              uploadSource: 'form',
            );
          }

          await handoff.queueFor(
            recipeId,
            _recipeService.currentUserId,
            formAlive: !_disposed,
          );

          if (_disposed) {
            AppLogger.warning(
              '⚠️ Save completed but Manager disposed - skipping state updates',
            );
            return savedRecipe;
          }

          AppLogger.info(
            '✅ Recipe saved atomically with ${savedRecipe.imageUrls.length} images: ${savedRecipe.id}',
          );

          // BUT-932: after the write has landed. A failed delete leaves the
          // bytes in Storage; the save stands.
          await _imageManager.commitPendingStorageDeletes();

          return savedRecipe;
        },
        operationName: 'Save Recipe',
        customErrorMessage: null,
      );

      if (result == null) {
        if (!_disposed) {
          _state.setError(
            imageTooLarge
                ? AppLocale.current.imageUploadTooLarge(
                    '${UploadConstants.maxStorageFileBytes ~/ (1024 * 1024)}',
                  )
                : AppLocale.current.errorCouldNotSaveRecipe,
          );
        }
      } else {
        if (!_disposed) {
          // BUT-1138: await the draft cleanup so the delete completes
          // before any follow-up scheduled save can race against it.
          // BUT-2161: the recipe is saved; a failed cleanup never turns
          // that into a failure.
          await _clearDraftAfterSave();
          AppLogger.info(
            '✅ Save operation completed successfully: ${result.id}',
          );
          _trackParsingCorrectionsInBackground(result);
        }
      }

      _completePendingSaveOperations(result);

      return result;
    } catch (e) {
      AppLogger.error('❌ Atomic save operation failed: $e');

      if (!_disposed) {
        _state.setError(AppLocale.current.errorCouldNotSaveRecipe);
      }

      _completePendingSaveOperations(null);

      return null;
    } finally {
      _isSaveInProgress = false;
      _currentSaveOperationId = null;

      if (!_disposed) {
        _state.setSaving(false);
      }

      AppLogger.info('🔓 Atomic save operation completed and lock released');
    }
  }

  /// Throws when the scan cannot be stored, so the save fails and the user
  /// can retry instead of getting the recipe without the scan they added.
  Future<HeirloomMetadata> _uploadHeirloom(
    HeirloomDraft draft,
    String recipeId,
  ) async {
    final uploader =
        _heirloomUploader ?? ServiceLocator.get<HeirloomUploader>();
    final heirloom = await uploader.upload(draft, recipeId);
    if (heirloom == null) {
      throw Exception('Heirloom upload failed for $recipeId');
    }
    return heirloom;
  }

  /// BUT-2161: clears the draft once the recipe is written. The write has
  /// landed, so a cleanup that throws (a SharedPreferences failure on a real
  /// device) is logged and left: reporting "Kunde inte spara recept" for a
  /// recipe that exists invites "Försök igen" and a duplicate. The draft left
  /// behind is removed at the next clean save or expires after its 30 days
  /// (D-01).
  Future<void> _clearDraftAfterSave() async {
    try {
      await _state.clearCurrentDraft();
    } catch (e, st) {
      AppLogger.error(
        'Recipe saved, but its draft could not be cleared; it expires '
        'after 30 days',
        e,
        null,
        st,
      );
    }
  }

  /// Forks recipe creating an independent copy.
  Future<Recipe?> forkRecipe() async {
    if (_state.originalRecipe == null) {
      _state.setError(AppLocale.current.errorNoRecipeToFork);
      return null;
    }

    _state.setForking(true);
    _state.clearError();

    try {
      final result = await safeExecute<Recipe>(
        () async {
          final newRecipe = _state.createRecipe(recipeId: _uuid.v4());

          final saveResult = await _recipeService.personal.addUnifiedRecipe(
            newRecipe,
          );
          if (!saveResult.isSuccess) {
            throw Exception(saveResult.message ?? 'Failed to fork recipe');
          }
          final savedRecipe = newRecipe;
          AppLogger.info('Recept forkat: ${savedRecipe.id}');

          return savedRecipe;
        },
        operationName: 'Fork Recipe',
        customErrorMessage: null,
      );

      if (result == null) {
        // BUT-1667: `setError`/`setForking` call notifyListeners() unguarded on
        // a plain ChangeNotifier, and createRecipe now THROWS once the form is
        // disposed — so a fork still in flight at form close would land here and
        // notify a dead notifier. saveRecipe guards every state write this way;
        // this path was the untouched twin.
        if (!_disposed) {
          _state.setError(AppLocale.current.errorCouldNotForkRecipe);
        }
      } else {
        if (!_disposed) {
          // BUT-1138: await draft cleanup — same race as the save path.
          await _clearDraftAfterSave();
        }
      }

      return result;
    } catch (e) {
      AppLogger.error('Fel vid forkning av recept: $e');
      if (!_disposed) {
        _state.setError(AppLocale.current.errorCouldNotForkRecipe);
      }
      return null;
    } finally {
      if (!_disposed) {
        _state.setForking(false);
      }
    }
  }

  /// Deletes recipe with permission validation.
  Future<bool> deleteRecipe() async {
    if (_state.originalRecipe == null) {
      _state.setError(AppLocale.current.errorNoRecipeToDelete);
      return false;
    }

    if (!_permissionManager.canDelete) {
      _state.setError(AppLocale.current.errorNoPermissionToDelete);
      return false;
    }

    _state.clearError();

    final result = await safeExecute<bool>(
      () async {
        // The photos stay: a deleted recipe sits in the trash and a restore
        // needs them. The server removes them when the trash copy goes.
        await _recipeService.deleteRecipe(_state.originalRecipe!.id);

        AppLogger.info('Recept borttaget: ${_state.originalRecipe!.id}');

        return true;
      },
      operationName: 'Delete Recipe',
      customErrorMessage: null,
    );

    if (result == null) {
      _state.setError(AppLocale.current.errorCouldNotDeleteRecipe);
      return false;
    }

    return result;
  }

  /// BUT-2640: [recipe] naming the photos the user [removed], for the server.
  /// The thumbnail of a removed photo goes too: the form carries the stored
  /// one over, and the recipe would otherwise go on showing the photo.
  static Recipe _withRemovedPhotos(Recipe recipe, List<String> removed) {
    if (removed.isEmpty) return recipe;
    final core = recipe.core;
    final thumbnail = core.thumbnailUrl;
    final stale =
        thumbnail != null &&
        removed.any(
          (photo) =>
              photo == thumbnail ||
              RecipePhotoCopier.isThumbnailOf(thumbnail, photo),
        );
    return Recipe(
      core: core.copyWith(
        removedPhotoUrls: removed,
        thumbnailUrl: stale ? null : thumbnail,
        updatedAt: core.updatedAt,
      ),
      type: recipe.type,
      socialData: recipe.socialData,
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );
  }

  void _logRecipeCreated(List<String> imageUrls, Recipe recipe) {
    final source = _state.originalParsedRecipe != null ? 'import' : 'manual';
    final hasSections =
        recipe.core.structuredIngredients?.any(
          (e) => e.section != null,
        ) ??
        false;
    _analyticsService?.recipe.logRecipeCreated(
      source: source,
      hasImage: imageUrls.isNotEmpty,
      hasSections: hasSections,
    );

    // P8-15: Keep user properties in sync after recipe creation
    final recipeCount = _recipeService.recipes.length;
    _analyticsService?.setUserProperties(recipeCount: recipeCount);

    if (source == 'import') {
      _analyticsService?.setUserProperties(hasUsedImport: true);
    }

    // P8-10 + P8-20: Activation metric & time-to-first-value (first recipe only)
    if (recipeCount == 1) {
      _isFirstRecipe = true;
      _trackFirstRecipeMetrics();
      // BUT-618: stamp `first_recipe_source` user property exactly once per
      // user. Dedupe via SharedPreferences flag so reload/re-import can't
      // overwrite the original source attribution.
      FirstRecipeSourceMilestone.setIfFirstRecipe(
        analytics: _analyticsService,
        userId: _recipeService.currentUserId,
        source: source,
      );
    }
  }

  /// The draft is read when the stored copy is not at hand, and the recipe
  /// page opened after the save must still know its owner.
  void _stampOwner(Recipe created) =>
      created.core.createdBy = _recipeService.currentUserId;

  /// A second write after the create, so a refusal by the rules (an account
  /// not yet verified) costs the profile entry and never the recipe.
  Future<Recipe> _applyNewRecipeProfileDefault(Recipe created) async {
    final profile =
        ServiceLocator.tryGet<OwnProfileReader>()?.currentUserProfile;
    if (!showsNewRecipeOnProfile(
      profile: profile,
      recipe: created,
      fromTemplate: _state.startedFromTemplate,
    )) {
      return created;
    }
    final shown = created.copyWith(
      showOnProfile: true,
      showOnProfileChangedAt: clock.now(),
    );
    try {
      final result = await _recipeService.personal.updateUnifiedRecipe(shown);
      if (result.isSuccess) return shown;
      AppLogger.warning('[RecipeForm] new recipe not put on the profile');
    } catch (e) {
      AppLogger.warning(
        '[RecipeForm] new recipe not put on the profile: ${e.runtimeType}',
      );
    }
    return created;
  }

  void _trackFirstRecipeMetrics() {
    try {
      final userService = ServiceLocator.tryGet<OwnProfileReader>();
      final joinedAt = userService?.currentUserProfile?.joinedAt;
      if (joinedAt == null) return;

      final now = clock.now();
      final minutesSinceSignup = now.difference(joinedAt).inMinutes;

      // P8-20: Time-to-first-value
      _analyticsService?.logEvent(
        name: AnalyticsEvents.timeToFirstRecipe,
        parameters: {'minutes_since_signup': minutesSinceSignup},
      );

      // P8-10: Activation metric (recipe within 7 days of signup)
      if (now.difference(joinedAt).inDays <= 7) {
        _analyticsService?.logEvent(name: AnalyticsEvents.userActivated);
      }
    } catch (e) {
      AppLogger.warning('Failed to track first recipe metrics: $e');
    }
  }

  void _logRecipeEdited(String recipeId, Recipe savedRecipe) {
    final original = _state.originalRecipe;
    if (original == null) return;
    // tier_used is only available on the first edit after import (cleared
    // post-save). Pass null when unknown — emitter omits the field rather
    // than guessing.
    _editEmitter.emit(
      recipeId: recipeId,
      original: original,
      savedRecipe: savedRecipe,
      tierUsed: _state.originalParsedRecipe?.metadata.successfulTier,
      windowDays: kPostImportEditWindowDays,
    );
  }

  void _completePendingSaveOperations(Recipe? result) {
    for (final completer in _pendingSaveOperations.values) {
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }
    _pendingSaveOperations.clear();
  }

  /// Track parsing corrections for imported recipes (fire-and-forget).
  /// Aggregate doc → `parsing_corrections` (alias learning); per-field docs →
  /// `parse_corrections_v2` via logParseCorrection callable (BUT-595).
  void _trackParsingCorrectionsInBackground(Recipe savedRecipe) {
    // BUT-1469: diff off the import-correction snapshot, which is populated for
    // EVERY import path (text/photo/voice/archive/url), not just URL. The old
    // `sourceUrl != null` gate was a URL-era assumption; the snapshot's
    // presence is the real signal that this save started from an import.
    final originalParsed = _state.importCorrectionSnapshot;
    if (originalParsed == null) return;

    Future(() async {
      try {
        final diffCalculator = ServiceLocator.tryGet<RecipeDiffCalculator>();
        final correctionRepo =
            ServiceLocator.tryGet<ParsingCorrectionRepository>();
        final userId = _recipeService.currentUserId;
        if (diffCalculator == null ||
            correctionRepo == null ||
            userId == null) {
          return;
        }

        final correction = diffCalculator.calculateDiff(
          original: originalParsed,
          corrected: savedRecipe,
          userId: userId,
        );
        if (correction == null) return;

        await correctionRepo.save(correction);
        AppLogger.info(
          '📊 Tracked ${correction.totalCorrections} parsing corrections '
          'for ${correction.domain ?? correction.source.name}',
        );
        // BUT-595: per-field fan-out via logParseCorrection callable.
        await ServiceLocator.tryGet<ParseCorrectionUploader>()
            ?.uploadWithSharedSalt(correction: correction);
      } catch (e) {
        AppLogger.warning('Failed to track parsing corrections: $e');
      }
    });

    // Clear the slots so a second save on the same form can't re-diff.
    _state.setImportCorrectionSnapshot(null);
    _state.setOriginalParsedRecipe(null);
  }

  void dispose() {
    _disposed = true;
    // BUT-1669: settle before clearing. A queued save awaits its completer, so
    // dropping the map without completing it would hang that caller forever.
    // null is the honest answer — the queued save never ran.
    _completePendingSaveOperations(null);
  }
}
