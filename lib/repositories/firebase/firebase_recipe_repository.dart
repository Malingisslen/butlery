import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';
import 'package:butlery/models/recipe_change.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/next_week_mark_write.dart';
import 'package:butlery/repositories/firebase/public_recipe_mapper.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/firebase/modules/member_recipe_reader.dart';
import 'package:butlery/repositories/firebase/modules/recipe_gdpr_export_operations.dart';
import 'package:butlery/repositories/firebase/modules/recipe_legacy_validator.dart';
import 'package:butlery/repositories/firebase/modules/recipe_live_window.dart';
import 'package:butlery/repositories/firebase/modules/recipe_member_operations.dart';
import 'package:butlery/repositories/firebase/modules/recipe_query_operations.dart';
import 'package:butlery/repositories/firebase/modules/recipe_revision_operations.dart';
import 'package:butlery/repositories/firebase/modules/recipe_sharing_state_operations.dart';
import 'package:butlery/repositories/firebase/modules/recipe_source_text_operations.dart';
import 'package:butlery/repositories/firebase/modules/recipe_tag_operations.dart';
import 'package:butlery/repositories/firebase/modules/removed_recipe_tags.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/performance/firebase_performance_service.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/services/parsing/sanitizers/recipe_sanitizer.dart';

/// Firebase Firestore implementation for recipe data operations and real-time synchronization.
/// This repository implements the [RecipeRepository] interface using Firebase Firestore
/// as the backend, storing user recipes in user-scoped collections at `/users/{userId}/recipes`.
/// It provides comprehensive recipe management with security validation, real-time streaming,
/// and performance optimizations.
/// **Architecture Design:**
/// Extends [BaseFirebaseRepository] with [UserScopedFirebaseRepository] mixin to eliminate
/// code duplication while providing specialized recipe operations. This design reduces
/// boilerplate by 40+ lines and ensures consistent authentication and permission patterns.
/// **Security Implementation:**
/// - **Permission Validation**: All operations validate user ownership and access rights
/// - **Authentication Checks**: Ensures authenticated users for all recipe operations
/// - **Resource Validation**: Validates recipe existence and user permissions
/// - **Audit Logging**: Logs permission checks for security monitoring
/// - **Field Validation**: Validates required fields and data integrity
/// **Performance Optimizations:**
/// - **Streaming Limits**: Live watcher caps at [_defaultWatchPageSize] (100)
///   most recent recipes; older pages are fetched via [loadMoreRecipes]
///   cursor-paginated against `core.updatedAt`
/// - **Archive Limits**: Restricts archive queries to 100 recipes maximum
/// - **Efficient Queries**: Uses server-side ordering and filtering where possible
/// - **Batch Operations**: Supports efficient bulk recipe operations
/// **Real-time Features:**
/// - **Recipe Streaming**: Live updates for recipe collections with automatic ordering
/// - **Change Tracking**: Detailed change notifications for collaborative features
/// - **Collaborative Editing**: Real-time synchronization for shared recipe editing
/// - **Archive Integration**: Access to community recipe archive with performance limits
/// **Usage Examples:**
/// ```dart
/// final recipeRepo = FirebaseRecipeRepository(
///   authRepository: ServiceLocator.get<AuthRepository>(),
/// );
/// // Create with validation
/// final newRecipe = Recipe(title: 'Pasta', createdBy: userId);
/// await recipeRepo.create(newRecipe);
/// // Stream with bounded initial page (100 most recent); call
/// // loadMoreRecipes(...) to fetch older recipes as the user scrolls.
/// recipeRepo.watchRecipes(userId).listen((recipes) {
///   // Receives the 100 most recent recipes
/// });
/// ```
class FirebaseRecipeRepository extends BaseFirebaseRepository<Recipe>
    with StreamManagementMixin, UserScopedFirebaseRepository<Recipe>
    implements RecipeRepository {
  /// Default page size for the live watcher and cursor-paginated tail.
  /// Older pages are reachable via [loadMoreRecipes].
  static const int _defaultWatchPageSize = 100;

  late final RecipeLegacyValidator _legacyValidator;
  late final RecipeTagOperations _tagOperations;
  late final RecipeGdprExportOperations _gdprExportOperations;
  late final RecipeQueryOperations _queryOperations;
  late final RecipeRevisionOperations _revisions;
  late final RecipeSourceTextOperations _sourceTexts;
  late final RecipeSharingStateOperations _sharingState;
  late final RecipeMemberOperations _members;

  FirebaseRecipeRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
  }) {
    _legacyValidator = RecipeLegacyValidator(
      firestore: firestore,
      getUserRecipeDoc: (userId, recipeId) async =>
          getCollectionForUser(userId).doc(recipeId).get(),
      validateOwnership: validateOwnership,
    );
    _tagOperations = RecipeTagOperations(
      firestore: firestore,
      getCollectionForUser: getCollectionForUser,
    );
    _gdprExportOperations = RecipeGdprExportOperations(
      getCollectionForUser: getCollectionForUser,
      requireCurrentUserId: requireCurrentUserId,
      validateOwnership: validateOwnership,
    );
    _queryOperations = RecipeQueryOperations(
      getCollectionForUser: getCollectionForUser,
      fromFirestore: fromFirestore,
    );
    Future<void> checkOwner(Recipe existing) => validateOwnership(
      currentUserId: currentUserId,
      resourceOwnerId: existing.ownerUid.orEmpty(),
      resourceType: 'recipe',
      resourceId: existing.id,
    );
    _revisions = RecipeRevisionOperations(
      firestore: firestore,
      toFirestore: toFirestore,
      checkOwner: checkOwner,
    );
    _sharingState = RecipeSharingStateOperations(
      firestore: firestore,
      toFirestore: toFirestore,
      checkOwner: checkOwner,
    );
    _members = RecipeMemberOperations(
      firestore: firestore,
      checkOwner: checkOwner,
      checkCap: _enforceSocialShareCap,
    );
    _sourceTexts = RecipeSourceTextOperations(
      firestore: firestore,
      requireCurrentUserId: requireCurrentUserId,
    );
  }
  @override
  String get collectionName => FirestoreCollections.recipes;

  @override
  Recipe fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Recipe.fromFirestore(doc);

  /// BUT-1819: the sanitization CHOKEPOINT for this collection.
  ///
  /// `BaseFirebaseRepository` serializes through this override in `create`
  /// (:118), `update` (:228) and `createBatch` (:292) — THREE paths, not four.
  /// `updateBatch` lives on `BatchOperationsFirebaseRepository`, a mixin this
  /// repository does not use, so it cannot be called here at all; an earlier
  /// version of this comment listed it and would have sent a reader looking for
  /// a chokepoint that does not exist. `createBatch`'s only entry point,
  /// `addRecipes`, has no production caller today, so that arm is defence in
  /// depth rather than an open hole.
  ///
  /// Everything else writes PARTIAL field
  /// updates that never carry `title`, `description` or `sourceUrl`, so they
  /// need no sanitizing: on the client `rating_statistics.dart`,
  /// `family_rating_service.dart`, `recipe_tag_operations.dart` (which does
  /// write user-authored tag NAMES — its own judgement, not this ticket's) and
  /// `addIncrementCookCountToBatch` further down this file; in `functions/src`,
  /// `admin/bulk-retag.ts`, `family/purge-dormant-family-data.ts` and the two
  /// ingredient triggers.
  ///
  /// The property that matters is the one to re-check if you add a writer, and
  /// it is deliberately stated WITHOUT naming which field each one touches:
  /// two attempts to enumerate the fields put a wrong one against a named file
  /// both times. Verify the property, not the list — grep the collection
  /// CONSTANT, not the literal, and check whether the new writer's payload can
  /// carry free text.
  ///
  /// BUT-2640: the photos the user removed go beside the core, added to any
  /// the server has not handled yet.
  @override
  Map<String, dynamic> toFirestore(Recipe entity) {
    final removed = entity.core.removedPhotoUrls;
    return {
      ...sanitizeRecipeText(entity).toFirestore(),
      if (removed != null && removed.isNotEmpty)
        RecipeSerialization.removedPhotosKey: FieldValue.arrayUnion(removed),
    };
  }

  /// BUT-2660: where a copy came from is written once, when it is made; see
  /// [RecipeOrigin].
  @override
  Map<String, dynamic> toFirestoreForCreate(Recipe entity) => {
    ...toFirestore(entity),
    ...?entity.core.origin?.toMap(),
  };

  @override
  String getId(Recipe entity) => entity.id;
  @override
  Future<bool> validateCreatePermission(String userId, Recipe entity) async {
    if (entity.invitation != null) return false;
    // Users can only create recipes in their own collection
    // Validate ownerId matches the authenticated user
    final ownerId = entity.ownerUid.orDefault(userId);
    return ownerId == userId;
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Recipe? entity,
  ) async {
    if (entity == null) return false;

    // Owner can always read their own recipes
    if (entity.ownerUid == userId) return true;

    // Check if user is a collaborator/member with permissions (for collaborative recipes)
    if (entity.isCollaborative &&
        entity.socialData?.memberPermissions != null) {
      if (entity.socialData!.memberPermissions!.containsKey(userId)) {
        return true;
      }
    }

    // For now, allow guest viewing on collaborative recipes if enabled
    if (entity.isCollaborative &&
        (entity.socialData?.allowGuestViewing).orFalse()) {
      return true;
    }

    return false;
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Recipe entity,
  ) async {
    // An invited recipe is written on its own copy, never here (BUT-2660).
    if (entity.invitation != null) return false;

    // Owner can always update
    if (entity.ownerUid == userId) return true;

    // For collaborative recipes, check if user has write permission
    if (entity.isCollaborative &&
        entity.socialData?.memberPermissions != null) {
      if (entity.socialData!.memberPermissions!.containsKey(userId)) {
        // For now, allow all members with permissions to edit collaborative recipes
        return true;
      }
    }

    return false;
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    // Only the owner can delete recipes
    // Note: We need to fetch the recipe to check ownership
    try {
      final recipe = await read(resourceId);
      if (recipe == null) return false;

      return recipe.ownerUid == userId;
    } catch (e) {
      AppLogger.error('Failed to validate delete permission: $e');
      return false;
    }
  }

  /// BUT-955: defense-in-depth cap on the share-set size of a Recipe document.
  /// All service-layer share entry points should fail-fast with a localized
  /// error before reaching this guard — but multiple writer paths
  /// (addMemberToRecipe, addMember,
  /// shareRecipe, shareRecipeWithUsers) feed update/create, and capping at
  /// every callsite is bypass-prone. This is the chokepoint for every write
  /// THROUGH THIS REPOSITORY.
  void _enforceShareCap(Recipe entity) =>
      _enforceSocialShareCap(entity.id, entity.socialData);

  void _enforceSocialShareCap(String recipeId, RecipeSocialData? socialData) {
    final members = socialData?.memberPermissions;
    if (members == null) return;
    final ownerCount = socialData?.ownerId != null ? 1 : 0;
    final total = members.length + ownerCount;
    if (total > Recipe.maxSharesPerRecipe) {
      // BUT-2295: a ValidationException, so the offline queue reads the cap
      // as the permanent refusal it is instead of retrying it for 24 h.
      throw ValidationException(
        'Recipe $recipeId would exceed share cap: '
        '$total > ${Recipe.maxSharesPerRecipe}',
        field: 'memberPermissions',
      );
    }
  }

  @override
  Future<Recipe> create(Recipe entity) async {
    return await FirebasePerformanceService.traceOperation(
      'recipe_create',
      (trace) async {
        final recipeToSave = await _prepareCreate(entity);

        final result = await super.create(recipeToSave);
        unawaited(_sourceTexts.writeAfterRecipe(recipeToSave));

        // Add performance metrics
        trace.setMetric('ingredient_count', entity.core.ingredients.length);
        trace.putAttribute(
          'has_image',
          entity.imageUrls.isNotEmpty ? 'true' : 'false',
        );
        trace.putAttribute(
          'is_collaborative',
          entity.isCollaborative ? 'true' : 'false',
        );

        return result;
      },
    );
  }

  /// What [create] checks and builds before it writes (BUT-955, BUT-1819).
  Future<Recipe> _prepareCreate(Recipe entity) async {
    // Validate user owns the recipe they're creating
    final currentUser = requireCurrentUserId();

    // BUT-955: cap-guard before validation work.
    _enforceShareCap(entity);

    // For personal recipes, createdBy should match current user
    final ownerId = entity.ownerUid.orDefault(currentUser);
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: ownerId,
      operation: 'create recipe',
    );

    // BUT-1819: sanitize FIRST, so the map that is validated is the map
    // that gets written. This does NOT reject anything it used to accept:
    // `validateRequiredFields` tests key PRESENCE only, and
    // `RecipeCore.toFirestore` always emits `title`, so a title of pure
    // control characters passed before and still passes — it just stores as
    // `''`. Rejecting that would be a behaviour change on every untitled
    // draft and is Malin's call, not a quiet addition here. An earlier
    // version of this comment claimed the rejection happened; a reviewer
    // opened the mixin and disproved it.
    // Steg 10E: a recipe is born private. A fork or a static copy of a
    // shared recipe builds on a recipe that may be on the profile; showing the
    // new one is a separate update. "Ta med nästa vecka" was said of the recipe
    // it builds on, not of the new one (BUT-2541).
    Recipe recipeToSave = sanitizeRecipeText(
      entity.copyWith(
        showOnProfile: false,
        showOnProfileChangedAt: null,
        nextWeekAt: null,
        updatedAt: entity.updatedAt,
      ),
    );

    final firestoreData = recipeToSave.toFirestore();
    final coreData = (firestoreData['core'] as Map<String, dynamic>?).orEmpty();

    validateRequiredFields(
      data: coreData,
      requiredFields: ['title', 'createdBy', 'createdAt', 'updatedAt'],
      resourceType: 'recipe',
    );

    // MODUL1 Phase 3: Auto-populate normalized ingredients for advanced features
    // BUT-1819: build on the SANITIZED copy, not on `entity`.
    //
    // This branch used to rebuild from `entity`, which threw the
    // sanitization away — and it is not an edge case: `needsNormalization`
    // is true whenever `ingredientsNormalized` is null, which is its
    // default, and the sanitize line above it (added 2026-03-15, over a branch from
    // 2025-11-14) never had an effect here.
    //
    // The write itself is now safe regardless, because `toFirestore`
    // sanitizes. This keeps the object returned to the CALLER in step with
    // what Firestore holds, and restores the symmetry with `update` below —
    // the identical twin that always did it correctly.
    if (IngredientProcessor.needsNormalization(recipeToSave)) {
      final normalizedIngredients =
          IngredientProcessor.normalizeIngredientsForRecipe(
            recipeToSave.core.ingredients,
          );

      recipeToSave = recipeToSave.copyWith(
        ingredientsNormalized: normalizedIngredients,
        // A new time makes a create sent again look like a conflict.
        updatedAt: recipeToSave.updatedAt,
      );
    }
    return recipeToSave;
  }

  /// BUT-2213: the offline queue's create. A create sent again after its
  /// answer was lost does not replace what the server holds by then
  /// ([RecipeRevisionOperations.createOnce]).
  @override
  Future<int> createOnce(Recipe entity) =>
      FirebasePerformanceService.traceOperation('recipe_create_once', (
        trace,
      ) async {
        final recipeToSave = await _prepareCreate(entity);
        await _checkAllowed(requireCurrentUserId(), recipeToSave, 'create');
        final rev = await _revisions.createOnce(
          getCollectionRef().doc(entity.id),
          recipeToSave,
        );
        unawaited(_sourceTexts.writeAfterRecipe(recipeToSave));
        return rev;
      });

  @override
  Future<void> update(Recipe entity) async {
    return await FirebasePerformanceService.traceOperation(
      'recipe_update',
      (trace) async {
        // Validate user owns the recipe they're updating
        final currentUser = requireCurrentUserId();

        // BUT-955: cap-guard before read+validation. Catches every writer
        // path that builds an over-cap Recipe and calls update, including
        // addMemberToRecipe, etc.
        _enforceShareCap(entity);

        // First check if recipe exists and user owns it
        final ref = getCollectionRef().doc(entity.id);
        final stored = await ref.get();
        final data = stored.data();
        if (data == null) {
          throw ResourceNotFoundException(
            'Recipe not found',
            resourceType: 'recipe',
            resourceId: entity.id,
          );
        }

        final existing = fromFirestore(stored);
        await validateOwnership(
          currentUserId: currentUser,
          resourceOwnerId: existing.ownerUid.orEmpty(),
          resourceType: 'recipe',
          resourceId: entity.id,
        );

        final recipeToSave = RecipeRevisionOperations.prepare(entity);
        await _checkAllowed(currentUser, recipeToSave, 'update');
        final withoutRemoved = await RemovedRecipeTags.takenOff(
          recipeToSave,
          data,
          ref,
          _tagExists,
        );
        await ref.update(_revisions.contentPatch(withoutRemoved, existing));
        unawaited(_sourceTexts.writeAfterRecipe(recipeToSave));

        // Add performance metrics
        trace.setMetric('ingredient_count', entity.core.ingredients.length);
        trace.putAttribute(
          'has_image',
          entity.imageUrls.isNotEmpty ? 'true' : 'false',
        );
        trace.putAttribute(
          'is_collaborative',
          entity.isCollaborative ? 'true' : 'false',
        );
        trace.putAttribute(
          'ingredients_normalized',
          IngredientProcessor.needsNormalization(entity) ? 'true' : 'false',
        );
      },
    );
  }

  /// Null when the server did not answer.
  static Future<bool?> _tagExists(
    DocumentReference<Map<String, dynamic>> tag,
  ) async {
    try {
      final snap = await tag.get();
      if (snap.exists) return true;
      return snap.metadata.isFromCache ? null : false;
    } on FirebaseException {
      return null;
    }
  }

  @override
  Future<int> updateAtRevision(Recipe entity, {int? expectedRev}) =>
      FirebasePerformanceService.traceOperation('recipe_update_at_rev', (
        trace,
      ) async {
        final currentUser = requireCurrentUserId();
        _enforceShareCap(entity);
        final recipeToSave = RecipeRevisionOperations.prepare(entity);
        await _checkAllowed(currentUser, recipeToSave, 'update');
        final rev = await _revisions.writeAtRevision(
          getCollectionRef().doc(entity.id),
          recipeToSave,
          expectedRev: expectedRev,
        );
        unawaited(_sourceTexts.writeAfterRecipe(recipeToSave));
        return rev;
      });

  @override
  Future<Recipe> startSharing(String recipeId, RecipeSocialData socialData) =>
      FirebasePerformanceService.traceOperation('recipe_start_sharing', (
        trace,
      ) async {
        final uid = requireCurrentUserId();
        _enforceSocialShareCap(recipeId, socialData);
        return _auditedSharing(
          uid,
          recipeId,
          'startSharing',
          () => _sharingState.share(
            getCollectionRef().doc(recipeId),
            uid,
            socialData,
          ),
        );
      });

  @override
  Future<Recipe> stopSharing(String recipeId) =>
      FirebasePerformanceService.traceOperation('recipe_stop_sharing', (
        trace,
      ) async {
        final uid = requireCurrentUserId();
        return _auditedSharing(
          uid,
          recipeId,
          'stopSharing',
          () => _sharingState.unshare(getCollectionRef().doc(recipeId), uid),
        );
      });

  @override
  Future<Recipe> changeMembers(
    String recipeId, {
    required RecipeSocialData? from,
    required RecipeSocialData to,
  }) => FirebasePerformanceService.traceOperation('recipe_change_members', (
    trace,
  ) async {
    final uid = requireCurrentUserId();
    return _auditedSharing(
      uid,
      recipeId,
      'changeMembers',
      () => _members.change(
        getCollectionRef().doc(recipeId),
        from: from,
        to: to,
      ),
    );
  });

  /// Audited around the transaction, whose body Firestore may run again.
  Future<Recipe> _auditedSharing(
    String uid,
    String recipeId,
    String operation,
    Future<Recipe> Function() change,
  ) async {
    void audit({required bool granted}) => logPermissionCheck(
      userId: uid,
      resource: 'Recipe/$recipeId',
      operation: operation,
      granted: granted,
      auditRepository: auditRepository,
    );
    try {
      final written = await change();
      audit(granted: true);
      return written;
    } on PermissionDeniedException {
      audit(granted: false);
      rethrow;
    }
  }

  /// The signed-in user's stored page text for [recipeId]
  /// ([RecipeSourceTextOperations.read]).
  @override
  Future<String?> readSourceText(String recipeId) =>
      _sourceTexts.read(recipeId);

  /// ([RecipeSourceTextOperations.delete]).
  @override
  Future<bool> deleteSourceText(String recipeId) =>
      _sourceTexts.delete(recipeId);

  /// What `BaseFirebaseRepository.create` and `update` check and audit
  /// before they write.
  Future<void> _checkAllowed(
    String userId,
    Recipe entity,
    String operation,
  ) async {
    final allowed = operation == 'create'
        ? await validateCreatePermission(userId, entity)
        : await validateUpdatePermission(userId, entity.id, entity);
    logPermissionCheck(
      userId: userId,
      resource: 'Recipe/${entity.id}',
      operation: operation,
      granted: allowed,
      auditRepository: auditRepository,
    );
    if (!allowed) {
      throw PermissionDeniedException(
        'User $userId does not have permission to $operation Recipe '
        '${entity.id}',
      );
    }
  }

  @override
  Future<void> delete(String id) async {
    return await FirebasePerformanceService.traceOperation(
      'recipe_delete',
      (trace) async {
        // Validate user owns the recipe they're deleting
        final currentUser = requireCurrentUserId();

        // First check if recipe exists and user owns it
        final existing = await read(id);
        if (existing == null) {
          throw ResourceNotFoundException(
            'Recipe not found',
            resourceType: 'recipe',
            resourceId: id,
          );
        }

        // Ownership validation with legacy recipe support
        final isLegacy = _legacyValidator.isLegacyRecipe(existing);
        final canDelete = await _legacyValidator
            .validateDeletionWithLegacySupport(
              existing,
              currentUser,
              id,
              isLegacy,
              (recipe) => recipe.ownerUid.orEmpty(),
            );

        if (!canDelete) {
          throw PermissionDeniedException(
            'User does not have permission to delete this recipe',
            resource: 'recipe',
            operation: 'delete',
            userId: currentUser,
          );
        }

        // If it's a legacy recipe, repair its data before/after deletion for audit purposes
        if (isLegacy) {
          await _legacyValidator.logLegacyDeletion(existing, currentUser);
        }

        await super.delete(id);

        // Add performance metrics
        trace.putAttribute('is_legacy', isLegacy ? 'true' : 'false');
        trace.putAttribute(
          'is_collaborative',
          existing.isCollaborative ? 'true' : 'false',
        );
        trace.putAttribute(
          'had_image',
          existing.imageUrls.isNotEmpty ? 'true' : 'false',
        );
      },
    );
  }

  @override
  Future<List<Recipe>> readAll() async {
    // Override to add ordering that was in original implementation
    try {
      final ref = getCollectionRef();
      // Order by the nested field path since data is stored in 'core' structure
      // PERFORMANCE FIX: Added limit to prevent loading all recipes at once
      final snapshot = await ref
          .orderBy('core.updatedAt', descending: true)
          .limit(
            100,
          ) // Limit to 100 most recent recipes to prevent app freezing
          .get();
      return snapshot.docs.map(fromFirestore).toList();
    } catch (e) {
      // Fall back to safe version if no user
      return await readAllSafe();
    }
  }

  @override
  Stream<List<Recipe>> watchRecipes(
    String userId, {
    int pageSize = _defaultWatchPageSize,
  }) {
    return getCollectionForUser(userId)
        .orderBy('core.updatedAt', descending: true)
        .limit(pageSize)
        .snapshots()
        .map((snap) => snap.docs.map(fromFirestore).toList());
  }

  @override
  Future<List<Recipe>> loadMoreRecipes(
    String userId, {
    required DateTime afterUpdatedAt,
    required String afterRecipeId,
    int pageSize = _defaultWatchPageSize,
  }) async {
    // Two recipes can share the same `core.updatedAt` (bulk imports), and
    // `startAfterDocument` is the only race-safe disambiguator Firestore
    // offers without a stored secondary sort key. If the boundary recipe was
    // deleted between pages we fall back to a value-cursor on `updatedAt`
    // alone — worst case re-emits one row already in the live page; the
    // consumer dedupes by id.
    try {
      final boundary = await getCollectionForUser(
        userId,
      ).doc(afterRecipeId).get();
      if (!boundary.exists) {
        final snap = await getCollectionForUser(userId)
            .orderBy('core.updatedAt', descending: true)
            .startAfter([Timestamp.fromDate(afterUpdatedAt)])
            .limit(pageSize)
            .get();
        return snap.docs.map(fromFirestore).toList();
      }
      final snap = await getCollectionForUser(userId)
          .orderBy('core.updatedAt', descending: true)
          .startAfterDocument(boundary)
          .limit(pageSize)
          .get();
      return snap.docs.map(fromFirestore).toList();
    } catch (e) {
      AppLogger.warning('Failed to load more recipes after $afterRecipeId: $e');
      return const <Recipe>[];
    }
  }

  @override
  Future<int> countRecipesByTagId(String tagId) async {
    final userId = currentUserId;
    if (userId == null) return 0;

    try {
      final snap = await getCollectionForUser(
        userId,
      ).where('core.personalTagIds', arrayContains: tagId).count().get();
      return snap.count ?? 0;
    } catch (e) {
      AppLogger.warning('Failed to count recipes with tag "$tagId": $e');
      return 0;
    }
  }

  @override
  Future<List<Recipe>> fetchRecipesByTagId(String tagId, {int limit = 100}) =>
      _queryOperations.fetchRecipesByTagId(currentUserId, tagId, limit: limit);

  @override
  Future<int> renamePersonalTagInRecipes(String tagId, String newName) =>
      _tagOperations.renamePersonalTagInRecipes(currentUserId, tagId, newName);

  @override
  Future<int> removePersonalTagFromRecipes(String tagId) =>
      _tagOperations.removePersonalTagFromRecipes(currentUserId, tagId);

  Future<int> addRemovePersonalTagFromRecipesToBatch(
    WriteBatch batch,
    String tagId,
  ) => _tagOperations.addRemovePersonalTagFromRecipesToBatch(
    currentUserId,
    batch,
    tagId,
  );

  Future<int> replaceTagInRecipes(
    String fromTagId,
    String toTagId,
    Map<String, dynamic> toTagRichEntry,
  ) => _tagOperations.replaceTagInRecipes(
    currentUserId,
    fromTagId,
    toTagId,
    toTagRichEntry,
  );

  @override
  Future<List<Recipe>> findBySourceUrl(String url) =>
      _queryOperations.findBySourceUrl(currentUserId, url);

  @override
  Future<List<Recipe>> findByTitle(String title) =>
      _queryOperations.findByTitle(currentUserId, title);

  /// Adds the atomic cook-count bump (`core.cookCount` increment +
  /// `core.lastCookedAt`) to an external [batch] without committing, so
  /// callers (FirebaseCookEventRepository) can commit it together with the
  /// cook-event document in one atomic write (BUT-838). Caller owns the
  /// batch lifecycle. FieldValue.increment handles concurrent writers and
  /// the null-legacy case (null + 1 = 1) matches the firestore rule branch
  /// that accepts `null -> 1` on first increment.
  void addIncrementCookCountToBatch(
    WriteBatch batch,
    String userId,
    String recipeId,
    DateTime cookedAt,
  ) {
    batch.update(getCollectionForUser(userId).doc(recipeId), {
      'core.cookCount': FieldValue.increment(1),
      'core.lastCookedAt': Timestamp.fromDate(cookedAt),
      'core.updatedAt': Timestamp.fromDate(cookedAt),
    });
  }

  @override
  Future<void> setNextWeekAt(String recipeId, DateTime? at) =>
      awaitOrLeaveQueued(
        getCollectionForUser(
          requireCurrentUserId(),
        ).doc(recipeId).update(NextWeekMarkWrite.fields(at)),
        what: 'next week mark on a recipe',
      );

  /// Adds the owner's latest stars after a cooking to [batch], for
  /// FirebaseCookEventRepository.updateCookEventDetails. `core.updatedAt` is
  /// left alone, as a family rating leaves it.
  void addOwnLatestStarsToBatch(
    WriteBatch batch,
    String userId,
    String recipeId,
    int stars,
  ) {
    batch.update(getCollectionForUser(userId).doc(recipeId), {
      'core.ownLatestStars': stars,
    });
  }

  /// The undo of [addIncrementCookCountToBatch], for the batch that deletes
  /// the cook event [undoneEventId] (FirebaseCookEventRepository.undoCookEvent).
  /// The rules accept the decrement only when this write names that event
  /// and the same batch deletes it. [restoreLastCookedAt] false leaves
  /// `core.lastCookedAt` alone; true writes [previousLastCookedAt], or removes
  /// the field when it is null. Caller owns the batch lifecycle.
  void addDecrementCookCountToBatch(
    WriteBatch batch,
    String userId,
    String recipeId, {
    required String undoneEventId,
    required DateTime updatedAt,
    required bool restoreLastCookedAt,
    DateTime? previousLastCookedAt,
  }) {
    batch.update(getCollectionForUser(userId).doc(recipeId), {
      'core.cookCount': FieldValue.increment(-1),
      if (restoreLastCookedAt)
        'core.lastCookedAt': previousLastCookedAt == null
            ? FieldValue.delete()
            : Timestamp.fromDate(previousLastCookedAt),
      'core.updatedAt': Timestamp.fromDate(updatedAt),
      'core.undoneCookEventId': undoneEventId,
    });
  }

  @override
  Future<void> addRecipes(List<Recipe> recipes) async {
    // Use the base class batch method
    await createBatch([
      for (final r in recipes)
        r.copyWith(
          showOnProfile: false,
          showOnProfileChangedAt: null,
          nextWeekAt: null,
          updatedAt: r.updatedAt,
        ),
    ]);
  }

  @override
  StreamSubscription subscribeToUserRecipes(
    String userId,
    void Function(List<RecipeChange>) onData, {
    Function? onError,
    void Function(bool hasPendingWrites, bool isFromCache)? onSyncStatusChanged,
    void Function(RecipeWindow window)? onWindow,
    int pageSize = _defaultWatchPageSize,
  }) {
    return RecipeLiveWindow(
      newestFirst: getCollectionForUser(
        userId,
      ).orderBy('core.updatedAt', descending: true),
      trash: firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userTrash)
          .orderBy('deletedAt', descending: true)
          .limit(TrashRepository.listLimit),
      size: pageSize,
      parse: fromFirestore,
      readOnServer: (ids) => getCollectionForUser(userId)
          .where(FieldPath.documentId, whereIn: ids)
          .get(const GetOptions(source: Source.server)),
      onSyncStatusChanged: onSyncStatusChanged,
      onWindow: onWindow,
    ).changes.listen(onData, onError: onError);
  }

  @override
  Future<List<Recipe>> fetchArchiveRecipes() async {
    // Archive recipes are stored in a global collection, not user-scoped
    // ✅ PERFORMANCE FIX: Added limit to prevent unbounded query
    return await FirebasePerformanceService.traceFirebaseQuery(
      (trace) async {
        final snap = await firestore
            .collection(FirestoreCollections.butleryArchive)
            .orderBy('core.createdAt', descending: true)
            .limit(100) // Load max 100 archive recipes
            .get();

        final recipes = snap.docs.map(fromFirestore).toList();
        trace.putAttribute('source', 'archive');
        return recipes;
      },
      collection: 'butlery_archive',
    );
  }

  @override
  Future<Recipe> fetchArchiveRecipe(String id) async {
    // Archive recipes are read-only and rarely change -- use cache-first
    final docRef = firestore
        .collection(FirestoreCollections.butleryArchive)
        .doc(id);
    final doc = await getDocCacheFirst(docRef);
    if (!doc.exists) {
      throw Exception('Archive recipe not found');
    }
    return fromFirestore(doc);
  }

  @override
  Future<List<Recipe>> fetchUserRecipes(String userId, {int limit = 50}) async {
    // Use the mixin method for user-specific collection
    return await FirebasePerformanceService.traceFirebaseQuery(
      (trace) async {
        final snap = await getCollectionForUser(
          userId,
        ).orderBy('core.updatedAt', descending: true).limit(limit).get();

        final recipes = snap.docs.map(fromFirestore).toList();
        trace.putAttribute('user_id', userId);
        trace.setMetric('limit', limit);
        return recipes;
      },
      collection: 'recipes',
      resultCount: null, // Will be set after query
    );
  }

  @override
  Future<List<Recipe>> fetchPublicUserRecipes(
    String userId, {
    int limit = 20,
    Recipe? after,
  }) async {
    return await FirebasePerformanceService.traceFirebaseQuery(
      (trace) async {
        // The id breaks ties between copies with the same updatedAt, so a
        // page boundary never skips or repeats one.
        var query = firestore
            .collection(FirestoreCollections.users)
            .doc(userId)
            .collection(FirestoreCollections.userPublicRecipes)
            .orderBy('updatedAt', descending: true)
            .orderBy(FieldPath.documentId, descending: true);
        if (after != null) {
          query = query.startAfter([
            Timestamp.fromDate(after.updatedAt),
            after.id,
          ]);
        }
        final QuerySnapshot<Map<String, dynamic>> snap;
        try {
          snap = await query.limit(limit).get();
        } on FirebaseException catch (e) {
          // The rules refuse a guest and someone the owner blocked. To them
          // the profile shows no recipes, as readSharedRecipe answers a
          // refusal with "absent", rather than an error that tells them why.
          if (e.code == 'permission-denied') return const <Recipe>[];
          rethrow;
        }

        final recipes = snap.docs
            .map((d) => recipeFromPublicCopy(userId, d.id, d.data()))
            .toList();
        trace.setMetric('limit', limit);
        return recipes;
      },
      collection: 'public_recipes',
      resultCount: null,
    );
  }

  @override
  Future<Recipe?> readSharedRecipe({
    required String ownerId,
    required String recipeId,
  }) async {
    // Traced like the other cross-user reads (fetchUserRecipes /
    // fetchPublicUserRecipes) so the feed-tap path is visible in Performance.
    return FirebasePerformanceService.traceFirebaseQuery(
      (_) async {
        final doc = await _memberReader.read(
          ownerId: ownerId,
          recipeId: recipeId,
          readerId: authRepository.currentUser?.uid,
        );
        return doc == null ? null : _ownedBy(ownerId, doc);
      },
      collection: 'recipes',
      resultCount: null,
    );
  }

  @override
  Stream<Recipe?> watchSharedRecipe({
    required String ownerId,
    required String recipeId,
  }) => _memberReader
      .watch(
        ownerId: ownerId,
        recipeId: recipeId,
        readerId: authRepository.currentUser?.uid,
      )
      .map((doc) => doc == null ? null : _ownedBy(ownerId, doc));

  late final MemberRecipeReader _memberReader = MemberRecipeReader(firestore);

  /// A recipe read from [ownerId]'s collection is theirs, whatever the
  /// document says: a `createdBy` that names the reader would make the owner's
  /// "free from" count as the reader's own (BUT-2607).
  Recipe _ownedBy(
    String ownerId,
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) => fromFirestore(doc)..core.createdBy = ownerId;

  @override
  Future<List<Recipe>> fetchAllUserRecipes(
    String userId, {
    int batchSize = 500,
  }) async {
    final allRecipes = <Recipe>[];
    DocumentSnapshot? lastDoc;

    while (true) {
      var query = getCollectionForUser(
        userId,
      ).orderBy('core.updatedAt', descending: true).limit(batchSize);

      if (lastDoc != null) {
        query = query.startAfterDocument(lastDoc);
      }

      final snap = await query.get();
      if (snap.docs.isEmpty) break;

      allRecipes.addAll(snap.docs.map(fromFirestore));
      lastDoc = snap.docs.last;

      // If fewer docs than batch size, we've reached the end
      if (snap.docs.length < batchSize) break;
    }

    return allRecipes;
  }

  /// Check if user can read a specific recipe
  Future<bool> canRead(String recipeId, String userId) async {
    try {
      final recipe = await read(recipeId);
      if (recipe == null) return false;

      // User can read if:
      // 1. They own the recipe
      if (recipe.ownerUid == userId) return true;

      // 2. Recipe is shared with them (check member permissions)
      final memberPermissions = (recipe.socialData?.memberPermissions)
          .orEmpty();
      if (memberPermissions.containsKey(userId)) return true;

      // 3. Recipe is public (future feature)
      // if (recipe.socialData?.isPublic ?? false) return true;

      return false;
    } catch (e) {
      return false;
    }
  }

  /// Check if user can write/edit a specific recipe
  Future<bool> canWrite(String recipeId, String userId) async {
    try {
      final recipe = await read(recipeId);
      if (recipe == null) return false;

      // User can write if:
      // 1. They own the recipe
      if (recipe.ownerUid == userId) return true;

      // 2. They are a member with write permissions
      final memberPermissions = (recipe.socialData?.memberPermissions)
          .orEmpty();
      final userPermission = memberPermissions[userId];
      if (userPermission != null) {
        // Check if user has write or admin permission
        return userPermission == ResourcePermission.admin ||
            userPermission == ResourcePermission.editor;
      }

      return false;
    } catch (e) {
      return false;
    }
  }

  /// Check if user can delete a specific recipe
  Future<bool> canDelete(String recipeId, String userId) async {
    try {
      final recipe = await read(recipeId);
      if (recipe == null) return false;

      // User can delete if they own the recipe
      return recipe.ownerUid == userId;
    } catch (e) {
      return false;
    }
  }

  /// BUT-501: Export every personal recipe under `users/{userId}/recipes`
  /// for GDPR Article 20. Ownership is structural — caller must verify
  /// the authenticated uid matches [userId] before calling.
  Future<List<Map<String, dynamic>>> exportPersonalRecipesByUser(
    String userId, {
    int maxDocuments = 1000,
  }) => _gdprExportOperations.exportPersonalRecipesByUser(
    userId,
    maxDocuments: maxDocuments,
  );
}
