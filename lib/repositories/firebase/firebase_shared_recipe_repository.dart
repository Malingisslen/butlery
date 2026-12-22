/// Firebase repository for shared recipe management with consistent invitation patterns.
/// This repository implements unified recipe sharing functionality following Single Responsibility Principle,
/// matching the patterns established by SharedShoppingList repository for consistent API design.
/// It provides complete shared recipe operations while maintaining clean separation from
/// business logic and ensuring consistent behavior across all shared content types.
/// **Single Responsibility Focus:**
/// This repository exclusively handles shared recipe data operations:
/// - **Shared Recipe Storage**: Complete CRUD operations for shared recipes in Firestore
/// - **Status Management**: Read/unread, imported/dismissed status tracking with atomic updates
/// - **Permission Validation**: Comprehensive access control for shared recipe operations
/// - **Query Operations**: Efficient retrieval of shared recipes with user-specific filtering
/// **What This Repository Does NOT Handle:**
/// - UI concerns and presentation logic (handled by ViewModels and UI components)
/// - Business logic and validation (handled by services and business layer)
/// - Recipe creation and editing (handled by recipe services)
/// - User authentication (handled by auth services)
/// **Shared Recipe Repository Features:**
/// - **Consistent API**: Unified operations matching SharedShoppingList patterns
/// - **Status Tracking**: Read/unread, imported/dismissed status with efficient batch updates
/// - **Permission Security**: Comprehensive access validation with audit logging
/// - **Query Optimization**: Efficient Firestore queries with user-specific filtering
/// - **Error Handling**: Robust exception handling with meaningful error messages
/// **Usage Examples:**
/// ```dart
/// // Initialize repository
/// final sharedRecipeRepo = FirebaseSharedRecipeRepository();
/// // Create shared recipe
/// final sharedRecipe = SharedRecipe.create(
///   originalRecipeId: recipeId,
///   sharedByUserId: currentUserId,
///   sharedByDisplayName: 'Anna Andersson',
///   sharedToUserIds: [friend1Id, friend2Id],
///   shareMessage: 'Hoppas ni gillar detta familjerecept!',
///   recipeSnapshot: originalRecipe,
/// );
/// await sharedRecipeRepo.createSharedRecipe(sharedRecipe);
/// // Get shared recipes for user
/// final sharedRecipes = await sharedRecipeRepo.getSharedRecipesForUser(userId);
/// // Update status
/// await sharedRecipeRepo.markAsViewed(recipeId, userId);
/// await sharedRecipeRepo.markAsImported(recipeId, userId);
/// await sharedRecipeRepo.markAsDismissed(recipeId, userId);
/// ```

import 'package:butlery/repositories/interfaces/group_shared_content_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/repositories/firebase/base_shared_content_repository.dart';
import 'package:butlery/repositories/firebase/base_view_repository.dart';
import 'package:butlery/repositories/firebase/base_engagement_repository.dart';
import 'package:butlery/repositories/firebase/base_dismissal_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_recipe_view_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_recipe_engagement_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_recipe_dismissal_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_recipe_owner_lookup.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/extensions/iterable_extensions.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/parsing/sanitizers/recipe_sanitizer.dart';

/// Firebase repository for shared recipe operations with consistent API patterns
class FirebaseSharedRecipeRepository
    extends BaseSharedContentRepository<SharedRecipe> {
  final SharedRecipeViewRepository _viewRepository;
  final SharedRecipeEngagementRepository _engagementRepository;
  final SharedRecipeDismissalRepository _dismissalRepository;

  FirebaseSharedRecipeRepository({
    super.firestore,
    AuthRepository? authRepository,
    SharedRecipeViewRepository? viewRepository,
    SharedRecipeEngagementRepository? engagementRepository,
    SharedRecipeDismissalRepository? dismissalRepository,
  }) : _viewRepository =
           viewRepository ??
           SharedRecipeViewRepository(
             firestore: firestore,
             authRepository: authRepository ?? FirebaseAuthRepository(),
           ),
       _engagementRepository =
           engagementRepository ??
           SharedRecipeEngagementRepository(
             firestore: firestore,
             authRepository: authRepository ?? FirebaseAuthRepository(),
           ),
       _dismissalRepository =
           dismissalRepository ??
           SharedRecipeDismissalRepository(
             firestore: firestore,
             authRepository: authRepository ?? FirebaseAuthRepository(),
           ),
       super(
         authRepository: authRepository ?? FirebaseAuthRepository(),
       );

  @override
  String get collectionName => FirestoreCollections.sharedContent;

  @override
  String get contentType => 'recipe';
  @override
  BaseViewRepository get viewRepository => _viewRepository;

  @override
  BaseEngagementRepository get engagementRepository => _engagementRepository;

  @override
  BaseDismissalRepository get dismissalRepository => _dismissalRepository;
  @override
  String get contentTypeName => 'recipe';

  @override
  String get resourceType => 'shared_recipe';

  @override
  List<String> get createRequiredFields => ['recipeTitle'];

  @override
  String getContentTitle(SharedRecipe entity) => entity.recipeTitle;

  @override
  String get importAction => 'imported';

  @override
  String get importField => 'importedByUserIds';

  @override
  bool get supportsCollaboration => true;

  @override
  bool get tracksCounts => true;
  @override
  CollectionReference<Map<String, dynamic>> getCollectionRef() {
    return firestore.collection(FirestoreCollections.sharedContent);
  }

  @override
  SharedRecipe fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    return SharedRecipe.fromMap(doc.id, doc.data()!);
  }

  /// BUT-1819: clean the DENORMALIZED recipe text on the way out.
  ///
  /// This path writes no recipe copy and no `sourceUrl` — `SharedRecipe.create`
  /// lifts five scalars off the source recipe, and `toFirestore` emits
  /// `recipeTitle`, `recipeImageUrl`, `recipePortions`, `recipeTimeMinutes` and
  /// `recipeDescription`. The one URL among them, `recipeImageUrl`, is never
  /// passed to a launcher by any reader of this collection — see the note on
  /// `sanitizeSharedRecipeText`, which owns that claim for both writers. So
  /// there is no link vector here; this is hygiene, not a hole.
  ///
  /// That is a claim about the WRITE. On the read side a legacy V1
  /// `recipeSnapshot` would deserialize a `sourceUrl` that `contentSnapshot`
  /// hands to the detail view — inert today, because nothing writes a snapshot
  /// any more AND `isSafeExternalUrl` guards both the draw and the launch.
  ///
  /// It matters PRINCIPALLY for source recipes created before the repository
  /// chokepoint landed — not only: the text is lifted from an in-memory
  /// `Recipe`, and a recipe created offline lives in Drift as raw JSON that has
  /// never round-tripped through the repository, so sharing one denormalizes
  /// raw text today.
  ///
  /// Scope: this cleans the RECIPE-DERIVED fields. `shareMessage`, the sharer's
  /// own free-typed message, comes from `getCommonFirestoreFields()` and is not
  /// touched here — its own judgement, not this ticket's.
  ///
  /// Applied on the MAP rather than the entity because `SharedRecipe.copyWith`
  /// exposes neither field.
  @override
  Map<String, dynamic> toFirestore(SharedRecipe entity) {
    final data = entity.toFirestore();
    final clean = sanitizeSharedRecipeText(
      (data['recipeTitle'] as String?).orEmpty(),
      (data['recipeDescription'] as String?).orEmpty(),
    );
    // Only write back what was there: `recipeDescription` is nullable on the
    // model, and coercing a missing key to `''` would change the document.
    if (data['recipeTitle'] is String) data['recipeTitle'] = clean.title;
    if (data['recipeDescription'] is String) {
      data['recipeDescription'] = clean.description;
    }
    return data;
  }

  @override
  String getId(SharedRecipe entity) => entity.id;

  @override
  bool shouldShowToUser(SharedRecipe content, String userId) {
    // Issue #014 Migration: If content was found via subcollection query,
    // the user is already verified as a member. Always show.
    // The query itself (members subcollection) handles access control.
    return true;
  }

  @override
  bool isViewedByUser(SharedRecipe content, String userId) {
    // Note (Issue #014): Array-based status removed.
    // Use hasViewed() repository method for actual viewed status.
    // This sync method defaults to false; call hasViewed() for accurate status.
    return false;
  }

  @override
  bool isCreatedBy(SharedRecipe content, String userId) {
    return content.sharedByUserId == userId;
  }

  @override
  DateTime getContentDate(SharedRecipe entity) => entity.sharedAt;

  /// Create new shared recipe with comprehensive validation
  /// Note (Issue #014): recipientIds must be passed separately as sharedToUserIds
  /// is no longer stored in the model (tracked in Firestore subcollections instead).
  Future<String> createSharedRecipe(
    SharedRecipe sharedRecipe, {
    required List<String> recipientIds,
    List<String>? groupIds,
  }) async {
    final uid = requireCurrentUserId();

    // Recipe-specific validations
    if (sharedRecipe.sharedByUserId != uid) {
      throw PermissionDeniedException(
        'Cannot create shared recipe for another user',
      );
    }

    if (recipientIds.isEmpty) {
      throw ArgumentError('Must specify at least one recipient');
    }

    // BUT-1132: idempotent share — check for existing shared_recipes doc with
    // same (sharedByUserId, originalRecipeId). If found, reuse + addMember new
    // recipients (addMember is idempotent at member-doc level via .set()).
    final existingQuery = await getCollectionRef()
        .where('sharedByUserId', isEqualTo: sharedRecipe.sharedByUserId)
        .where('originalRecipeId', isEqualTo: sharedRecipe.originalRecipeId)
        .limit(1)
        .get();

    if (existingQuery.docs.isNotEmpty) {
      final existingId = existingQuery.docs.first.id;
      await Future.wait(
        recipientIds.map((id) => addMember(existingId, id, addedBy: uid)),
      );
      if (groupIds != null && groupIds.isNotEmpty) {
        await getCollectionRef().doc(existingId).update({
          sharedContentGroupIdsField: FieldValue.arrayUnion(groupIds),
        });
      }
      AppLogger.info(
        '♻️ Reusing existing shared recipe $existingId (idempotent)',
      );
      return existingId;
    }

    // Create the shared recipe document (seed creator in sharedToUserIds to avoid extra write)
    final recipeId = await createSharedContent(
      sharedRecipe,
      initialSharedToUserIds: [sharedRecipe.sharedByUserId],
      groupIds: groupIds,
    );

    // Add all recipients concurrently — each addMember also appends to sharedToUserIds
    await Future.wait(
      recipientIds.map((id) => addMember(recipeId, id, addedBy: uid)),
    );

    AppLogger.success(
      '✅ Created shared recipe with ${recipientIds.length} members in subcollection',
    );

    return recipeId;
  }

  /// Get all shared recipes for a specific user
  Future<List<SharedRecipe>> getSharedRecipesForUser(String userId) async {
    // Use subcollection-based query (Issue #014: Unlimited sharing support)
    return await getSharedContentForUserViaSubcollection(userId);
  }

  /// Rows the current user shared of one of their own recipes (BUT-1504).
  SharedRecipeOwnerLookup get ownShares =>
      SharedRecipeOwnerLookup(getCollectionRef(), requireCurrentUserId);

  /// Get specific shared recipe by ID
  Future<SharedRecipe?> getSharedRecipe(String recipeId) async {
    final uid = requireCurrentUserId();

    // Fetch document directly without base class permission check (Issue #014)
    // We need to check members subcollection, which requires async call
    final doc = await getCollectionRef().doc(recipeId).get();

    if (!doc.exists) {
      return null;
    }

    final sharedRecipe = fromFirestore(doc);

    // Recipe-specific permission validation (Issue #014)
    // Check if user is owner or member via subcollection
    final isOwner = sharedRecipe.sharedByUserId == uid;
    final isMember = await this.isMember(recipeId, uid);
    final canAccess = isOwner || isMember;

    if (!canAccess) {
      throw PermissionDeniedException('Cannot access this shared recipe');
    }

    // Recipe-specific logging
    logPermissionCheck(
      userId: uid,
      resource: 'shared_recipe',
      operation: 'read',
      granted: true,
      details: 'Recipe: "${sharedRecipe.recipeTitle}" ($recipeId)',
    );

    return sharedRecipe;
  }

  /// Mark shared recipe as viewed by user
  @override
  Future<void> markAsViewed(String recipeId, String userId) async {
    await addView(recipeId, userId);
  }

  /// The recipe [shared] points at, read from its owner's collection, or null
  /// when it is gone or the reader holds no grant on it.
  ///
  /// The share row carries only a summary; the read rides on the recipe's
  /// `memberPermissions` grant, which the share itself writes.
  Future<Recipe?> getSourceRecipe(SharedRecipe shared) async {
    try {
      final doc = await firestore
          .collection(FirestoreCollections.users)
          .doc(shared.sharedByUserId)
          .collection(FirestoreCollections.recipes)
          .doc(shared.originalRecipeId)
          .get();
      if (!doc.exists) return null;
      // Whose collection it lies in decides whose recipe it is, never the
      // document: a `createdBy` that names the reader would make the sharer's
      // "free from" count as the reader's own (BUT-2607).
      return Recipe.fromFirestore(doc)..core.createdBy = shared.sharedByUserId;
    } on FirebaseException catch (e) {
      // A share made before BUT-2268 granted no read, and an unshare revokes it.
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  /// Mark shared recipe as imported by user (copy-on-write)
  ///
  /// [copyId] is the recipe the import made; [savedCopyId] reads it back.
  Future<void> markAsImported(
    String recipeId,
    String userId, {
    String? copyId,
  }) async {
    // Use subcollection method (Issue #014: Unlimited imports support)
    return await addEngagement(
      recipeId,
      userId,
      action: 'import',
      targetId: copyId,
    );
  }

  /// The id of the copy the current user's import of [sharedRecipeId] made, or
  /// null when no mark names one. Throws when the mark cannot be read.
  Future<String?> savedCopyId(String sharedRecipeId) async =>
      (await engagementRepository.getUserEngagement(sharedRecipeId))?.targetId;

  /// Mark shared recipe as dismissed by user
  @override
  Future<void> markAsDismissed(String recipeId, String userId) async {
    // Use subcollection method (Issue #014: Unlimited dismissals support)
    return await addDismissal(recipeId, userId);
  }

  /// Remove dismissal status for user (restore visibility)
  @override
  Future<void> undismiss(String recipeId, String userId) async {
    // Use subcollection method (Issue #014)
    return await removeDismissal(recipeId, userId);
  }

  /// Delete shared recipe (only by creator)
  Future<void> deleteSharedRecipe(String recipeId) async {
    // Delegate to base class method
    return await deleteSharedContent(recipeId);
  }

  /// Takes [userIds] off every `shared_content` row the current user made of
  /// [recipeId], so a person whose access was revoked loses the card in
  /// "Delat med mig" as well as the recipe (BUT-1815).
  ///
  /// Two queries because the two writers spell the recipe key differently:
  /// this repository writes `originalRecipeId`, `RecipeSharingManager` writes
  /// `recipeId`. Only the sharer's own rows are touched, which is all
  /// `firestore.rules` lets a client update. Rows another sender made when
  /// re-sharing stay as they are.
  Future<void> removeRecipientsFromOwnShares({
    required String recipeId,
    required List<String> userIds,
  }) async {
    if (userIds.isEmpty) return;
    final uid = requireCurrentUserId();

    final byKey = await Future.wait(
      ['originalRecipeId', 'recipeId'].map(
        (key) => getCollectionRef()
            .where('sharedByUserId', isEqualTo: uid)
            .where(key, isEqualTo: recipeId)
            .get(),
      ),
    );

    final rows = {
      for (final snapshot in byKey)
        for (final doc in snapshot.docs) doc.id: doc.reference,
    };
    if (rows.isEmpty) return;

    // One batch per row, not one across all rows.
    for (final row in rows.values) {
      final batch = firestore.batch();
      batch.update(row, {'sharedToUserIds': FieldValue.arrayRemove(userIds)});
      for (final userId in userIds) {
        batch.delete(row.collection(FirestoreCollections.members).doc(userId));
      }
      await batch.commit();
    }
  }

  /// Get imported shared recipes for user
  Future<List<SharedRecipe>> getImportedRecipesForUser(String userId) async {
    final uid = requireCurrentUserId();

    if (userId != uid) {
      throw PermissionDeniedException(
        'Cannot get imported recipes for another user',
      );
    }

    try {
      // Query engagements subcollection (Issue #014: Unlimited imports support)
      final engagementsSnapshot = await firestore
          .collectionGroup('engagements')
          .where('userId', isEqualTo: userId)
          .where('action', isEqualTo: 'import')
          .limit(200)
          .get();

      if (engagementsSnapshot.docs.isEmpty) {
        AppLogger.info(
          '📋 User ${userId.maskedUserId} has no imported recipes',
        );
        return [];
      }

      // Extract recipe IDs from engagement documents
      final recipeIds = <String>{};
      for (final engagementDoc in engagementsSnapshot.docs) {
        final recipeId = engagementDoc.reference.parent.parent?.id;
        if (recipeId != null) {
          recipeIds.add(recipeId);
        }
      }

      // Batch fetch recipe documents (max 10 per query)
      final importedRecipes = <SharedRecipe>[];
      for (final batch in recipeIds.chunked(kFirestoreWhereInLimit)) {
        final batchSnapshot = await getCollectionRef()
            .where(FieldPath.documentId, whereIn: batch)
            .get();

        importedRecipes.addAll(
          batchSnapshot.docs.map((doc) => fromFirestore(doc)),
        );
      }

      AppLogger.info(
        '📋 User ${userId.maskedUserId} has imported ${importedRecipes.length} shared recipes',
      );
      return importedRecipes;
    } catch (e) {
      AppLogger.error(
        'Failed to get imported recipes for user ${userId.maskedUserId}: $e',
      );
      throw RepositoryException('Failed to get imported recipes: $e');
    }
  }
}
