import 'package:clock/clock.dart';
import 'dart:async';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/cookbook_details.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/models/tagging/personal_tag_bulk_delete_result.dart';
import 'package:butlery/models/tagging/personal_tag_group.dart';
import 'package:butlery/models/tagging/personal_tag_rule.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_repository.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_group_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/tagging/cookbook_cover_cleanup.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// Handles CRUD operations for personal tags, groups, and embedded rules.
///
/// Extracted from PersonalTagService to keep each service under 500 lines.
/// Includes tag/group lifecycle, rule management within tags, and
/// cascade operations (rename/delete propagation to recipes).
class PersonalTagCrudService extends BaseService {
  final FirebasePersonalTagRepository _tagRepository;
  final FirebasePersonalTagGroupRepository _groupRepository;
  final RecipeRepository Function() _getRecipeRepositoryFn;
  final InvitedRecipeRepository? Function()? _getInvitedRecipes;
  final CookbookCoverCleanup _coverCleanup;

  static const String tagsCacheKey = 'personal_tags';
  static const String groupsCacheKey = 'personal_groups';

  /// Serializes createTag calls to prevent TOCTOU race on name uniqueness.
  Completer<void>? _createTagLock;

  /// BUT-1055: lightweight invalidation signal. Emits once per tag-set
  /// mutation (every write that clears [tagsCacheKey]). Consumers subscribe
  /// to this instead of holding an always-on Firestore `.snapshots()`
  /// listener — on each event they re-`getAllTags()` (cache was just cleared,
  /// so the read is fresh). Broadcast so any number of widgets can listen.
  final StreamController<void> _tagsMutatedController =
      StreamController<void>.broadcast();

  /// Fires after every tag CRUD mutation. See [_invalidateTagsCache].
  Stream<void> get tagsMutated => _tagsMutatedController.stream;

  PersonalTagCrudService({
    required FirebasePersonalTagRepository tagRepository,
    required FirebasePersonalTagGroupRepository groupRepository,
    required RecipeRepository Function() getRecipeRepository,
    required StorageService? Function() storageService,
    InvitedRecipeRepository? Function()? getInvitedRecipes,
  }) : _tagRepository = tagRepository,
       _getInvitedRecipes = getInvitedRecipes,
       _groupRepository = groupRepository,
       _getRecipeRepositoryFn = getRecipeRepository,
       _coverCleanup = CookbookCoverCleanup(storageService: storageService);

  @override
  String get serviceName => 'PersonalTagCrudService';

  /// Clears the tag-set cache and notifies [tagsMutated] subscribers. Order
  /// matters: the cache is cleared BEFORE the event fires, so a consumer that
  /// re-reads via `getAllTags()` in response gets fresh data, not the stale
  /// pre-mutation snapshot.
  void _invalidateTagsCache() {
    clearCache(tagsCacheKey);
    if (!_tagsMutatedController.isClosed) {
      _tagsMutatedController.add(null);
    }
  }

  /// Read before a delete so the cover photo can follow it; a failed read
  /// only means the photo stays in Storage, never that the delete is refused.
  Future<CookbookDetails?> _cookbookOf(String tagId) async {
    try {
      return (await _tagRepository.read(tagId))?.cookbook;
    } catch (e) {
      AppLogger.warning('Cookbook of tag $tagId not read before delete: $e');
      return null;
    }
  }

  /// Skips the 5-minute tag cache: another device may have merged a cookbook
  /// into a tag since, and a stale cover URL would delete a photo that tag now
  /// uses.
  Future<List<PersonalTag>> _freshTags() async {
    try {
      return await _tagRepository.getAllSorted();
    } catch (e) {
      AppLogger.warning('Cookbooks not read before bulk delete: $e');
      return const [];
    }
  }

  @override
  Future<void> onDispose() async {
    await _tagsMutatedController.close();
    await super.onDispose();
  }

  // -- Tag CRUD --

  Future<PersonalTag?> createTag(PersonalTag tag) async {
    // Serialize concurrent creates to prevent duplicate names (TOCTOU)
    while (_createTagLock != null) {
      await _createTagLock!.future;
    }
    _createTagLock = Completer<void>();

    try {
      return await executeServiceOperation(
        () async {
          final nameValidation = PersonalTag.validateName(tag.name);
          if (nameValidation != null) {
            throw ArgumentError(nameValidation);
          }

          if (await _tagRepository.nameExists(tag.name)) {
            throw ArgumentError(AppLocale.current.errorTagNameExists(tag.name));
          }

          if (tag.groupId != null) {
            final group = await _groupRepository.read(tag.groupId!);
            if (group == null) {
              throw ArgumentError(AppLocale.current.errorGroupDoesNotExist);
            }
          }

          await _tagRepository.create(tag);
          _invalidateTagsCache();
          AppLogger.info('Created personal tag: ${tag.name}');
          return tag;
        },
        operationName: 'Create personal tag',
        requiresAuth: true,
      );
    } finally {
      _createTagLock!.complete();
      _createTagLock = null;
    }
  }

  Future<PersonalTag?> getTag(String tagId) async {
    return await executeServiceOperation<PersonalTag?>(
      () async => await _tagRepository.read(tagId),
      operationName: 'Get personal tag',
      requiresAuth: true,
    );
  }

  Future<List<PersonalTag>> getAllTags() async {
    return await getCachedOrExecute(
          tagsCacheKey,
          () => _tagRepository.getAllSorted(),
          cacheDuration: const Duration(minutes: 5),
        ) ??
        [];
  }

  Future<void> updateTag(PersonalTag tag) async {
    await executeServiceOperation(
      () async {
        final nameValidation = PersonalTag.validateName(tag.name);
        if (nameValidation != null) {
          throw ArgumentError(nameValidation);
        }

        if (await _tagRepository.nameExists(tag.name, excludeId: tag.id)) {
          throw ArgumentError(AppLocale.current.errorTagNameExists(tag.name));
        }

        if (tag.groupId != null) {
          final group = await _groupRepository.read(tag.groupId!);
          if (group == null) {
            throw ArgumentError(AppLocale.current.errorGroupDoesNotExist);
          }
        }

        // Detect name change and cascade to recipes BEFORE updating tag
        final existingTag = await _tagRepository.read(tag.id);
        final oldName = existingTag?.name;
        final nameChanged = oldName != null && oldName != tag.name;

        // Update authoritative tag document first — if this fails, nothing changes
        final updated = tag.copyWith(updatedAt: clock.now());
        await _tagRepository.update(updated);

        // Then cascade name to recipes — stale recipe names are recoverable via retag
        if (nameChanged) {
          await _onInvited((r) => r.renamePersonalTag(tag.id, tag.name));
          final recipeRepo = _getRecipeRepository();
          if (recipeRepo != null) {
            final count = await recipeRepo.renamePersonalTagInRecipes(
              tag.id,
              tag.name,
            );
            if (count > 0) {
              AppLogger.info(
                'Cascaded tag rename "$oldName" -> "${tag.name}" to $count recipes',
              );
            }
          }
        }

        _invalidateTagsCache();
        AppLogger.info('Updated personal tag: ${tag.name}');
      },
      operationName: 'Update personal tag',
      requiresAuth: true,
    );
  }

  /// BUT-1186: removes [tagId] from every recipe carrying it, THEN deletes the
  /// tag document.
  ///
  /// **Ordering invariant — cascade-all-first, THEN delete** (same as
  /// [mergeTags]). BUT-1042 combined the per-recipe pull and the tag delete in
  /// one uncapped batch, which overflows Firestore's 500-op limit once a user
  /// has >450 recipes on the tag. We now delegate the cascade to the already
  /// self-chunking [FirebaseRecipeRepository.removePersonalTagFromRecipes]
  /// (batches of [kFirestoreBatchSafeChunkSize]), and only delete the tag doc
  /// after every cascade chunk has committed. A delete-failure then leaves the
  /// tag intact with its references already pulled — a re-run safely no-ops the
  /// cascade and retries the delete.
  Future<void> deleteTag(String tagId) async {
    await executeServiceOperation(
      () async {
        final cookbook = await _cookbookOf(tagId);
        final recipeRepo = _getRecipeRepository();
        int cascadeCount = 0;
        if (recipeRepo != null) {
          // Step 1: pull the tag from ALL recipes first (self-chunked).
          cascadeCount = await recipeRepo.removePersonalTagFromRecipes(tagId);
        }
        cascadeCount += await _onInvited((r) => r.removePersonalTag(tagId));

        // Step 2: only after the cascade lands, delete the tag document.
        final deleteBatch = _tagRepository.newWriteBatch();
        _tagRepository.addDeleteToBatch(deleteBatch, tagId);
        await deleteBatch.commit();
        await _coverCleanup.deleteOwnPhotos([cookbook]);

        if (cascadeCount > 0) {
          AppLogger.info(
            'Deleted tag "$tagId" and cascaded removal to $cascadeCount recipes',
          );
        }

        _invalidateTagsCache();
        AppLogger.info('Deleted personal tag: $tagId');
      },
      operationName: 'Delete personal tag',
      requiresAuth: true,
    );
  }

  /// BUT-994: bulk-delete multiple tags in chunked atomic batches — each
  /// tag's recipe-cascade pulls + the tag-doc deletes share the same
  /// WriteBatch, so within a chunk either every cascade lands or none do.
  ///
  /// Chunks at 100 tags per batch as a safety margin under the Firestore
  /// 500-op limit (each tag may cascade to many recipes; 100 tags × ~4
  /// cascaded recipes each = ~400 ops, comfortably under 500).
  ///
  /// P5-U33: a chunk that fails does not stop the next one, and the result
  /// says per tag id what went and what did not.
  /// Before this, a failure anywhere was swallowed by the base service and
  /// reported as "0 deleted", even after an earlier chunk had landed.
  Future<PersonalTagBulkDeleteResult> bulkDeleteTags(
    List<String> tagIds,
  ) async {
    if (tagIds.isEmpty) {
      return const PersonalTagBulkDeleteResult(deletedIds: [], failedIds: []);
    }
    final result = await executeServiceOperation<PersonalTagBulkDeleteResult>(
      () async {
        const chunkSize = 100;
        final recipeRepo = _getFirebaseRecipeRepository();
        final allTags = await _freshTags();
        final deleted = <String>[];
        final failed = <String>[];
        var totalCascaded = 0;

        for (var i = 0; i < tagIds.length; i += chunkSize) {
          final chunk = tagIds.sublist(
            i,
            i + chunkSize > tagIds.length ? tagIds.length : i + chunkSize,
          );
          try {
            final batch = _tagRepository.newWriteBatch();
            var cascaded = 0;
            for (final tagId in chunk) {
              // Not in the batch, but before it, as in [deleteTag].
              cascaded += await _onInvited((r) => r.removePersonalTag(tagId));
              if (recipeRepo != null) {
                cascaded += await recipeRepo
                    .addRemovePersonalTagFromRecipesToBatch(batch, tagId);
              }
              _tagRepository.addDeleteToBatch(batch, tagId);
            }
            await batch.commit();
            deleted.addAll(chunk);
            totalCascaded += cascaded;
            await _coverCleanup.deleteOwnPhotos(
              CookbookCoverCleanup.cookbooksOf(allTags, chunk),
            );
          } catch (e, stackTrace) {
            AppLogger.error(
              'Bulk-delete chunk of ${chunk.length} tags failed: $e',
              stackTrace,
            );
            failed.addAll(chunk);
          }
        }

        if (deleted.isNotEmpty) _invalidateTagsCache();
        AppLogger.info(
          'Bulk-deleted ${deleted.length} tags (${failed.length} failed); '
          'cascaded to $totalCascaded recipe rows',
        );
        return PersonalTagBulkDeleteResult(
          deletedIds: List.unmodifiable(deleted),
          failedIds: List.unmodifiable(failed),
        );
      },
      operationName: 'Bulk-delete personal tags',
      requiresAuth: true,
    );
    return result ?? PersonalTagBulkDeleteResult.noneDeleted(tagIds);
  }

  /// BUT-1042 / BUT-1186: merges [fromId] into [toId]. Every recipe carrying
  /// [fromId] is retagged to [toId] (rich `personalTags` entry rewritten to
  /// point at the destination tag), then the [fromId] tag document is deleted.
  ///
  /// **Ordering invariant — retag-all-first, THEN delete.** BUT-1042 shipped
  /// this as one uncapped atomic batch, which overflows Firestore's
  /// 500-op-per-batch limit once a user has >450 recipes on the source tag.
  /// BUT-1186 splits it: [replaceTagInRecipes] self-chunks the retags into
  /// batches of [kFirestoreBatchSafeChunkSize] and commits them all FIRST,
  /// then the source tag is deleted in a separate op. The merge is therefore
  /// no longer a single atomic batch — but the ordering makes a partial
  /// failure safe: a delete-failure leaves the source tag intact (recipes
  /// already moved), so a re-run is an idempotent no-op retag + retry-delete.
  /// NEVER delete before the retags complete — that would orphan recipe
  /// references to a tag document that no longer exists. Same partial-retry
  /// posture as `renamePersonalTagInRecipes`.
  ///
  /// Returns the number of recipes retagged. A no-op (`0`) when ids are equal
  /// or empty — nothing to merge.
  Future<int> mergeTags(String fromId, String toId) async {
    if (fromId.isEmpty || toId.isEmpty || fromId == toId) return 0;

    final result = await executeServiceOperation<int>(
      () async {
        final toTag = await _tagRepository.read(toId);
        if (toTag == null) {
          // Guard fires BEFORE any write — nothing retagged, nothing deleted.
          throw ArgumentError(AppLocale.current.errorTagDoesNotExist);
        }

        // Destination rich-entry written onto recipes that lacked toId.
        // 'manual' source: a merge is a user-driven retag, not a rule match.
        final toRichEntry = RecipePersonalTag.manual(
          tagId: toTag.id,
          name: toTag.name,
        ).toMap();

        var retagged = 0;
        final recipeRepo = _getFirebaseRecipeRepository();
        if (recipeRepo != null) {
          // Step 1: retag ALL recipes first (self-chunked; all chunks commit).
          retagged = await recipeRepo.replaceTagInRecipes(
            fromId,
            toId,
            toRichEntry,
          );
        }
        retagged += await _onInvited(
          (r) => r.replacePersonalTag(fromId, toId, toRichEntry),
        );

        // BUT-1325: the recipes now carry toId, so the source's cookbook
        // (cover, text, order) still describes them; keep it unless the
        // target is a cookbook of its own.
        final fromTag = await _tagRepository.read(fromId);
        final fromCookbook = fromTag?.cookbook;
        if (fromCookbook != null && toTag.cookbook == null) {
          await _tagRepository.updateCookbook(toId, fromCookbook.toMap());
        }

        // Step 2: only after every retag has landed, delete the source tag in
        // a separate batch. If this throws, the retags above already
        // committed, so a re-run safely no-ops the retag and retries the
        // delete.
        final deleteBatch = _tagRepository.newWriteBatch();
        _tagRepository.addDeleteToBatch(deleteBatch, fromId);
        await deleteBatch.commit();

        // A cookbook that moved to the target keeps its photo.
        if (toTag.cookbook != null) {
          await _coverCleanup.deleteOwnPhotos([fromCookbook]);
        }

        _invalidateTagsCache();
        AppLogger.info(
          'Merged tag "$fromId" into "$toId"; retagged $retagged recipes',
        );
        return retagged;
      },
      operationName: 'Merge personal tags',
      requiresAuth: true,
    );
    return result ?? 0;
  }

  /// BUT-1325: writes only the tag's `cookbook` map; null stops the tag
  /// being a cookbook without touching the tag or its recipes. False when
  /// the write failed, so the screen can say so instead of looking saved.
  Future<bool> updateCookbook(String tagId, CookbookDetails? cookbook) async {
    final saved = await executeServiceOperation<bool>(
      () async {
        await _tagRepository.updateCookbook(tagId, cookbook?.toMap());
        _invalidateTagsCache();
        return true;
      },
      operationName: 'Update cookbook',
      defaultValue: false,
      requiresAuth: true,
    );
    return saved ?? false;
  }

  Stream<List<PersonalTag>> watchTags() {
    return _tagRepository.watchAllSorted();
  }

  Future<bool> tagNameExists(String name, {String? excludeId}) async {
    return await executeServiceOperation(
          () => _tagRepository.nameExists(name, excludeId: excludeId),
          operationName: 'Check tag name exists',
          requiresAuth: true,
        ) ??
        false;
  }

  Future<int> getNextTagSortOrder() async {
    return await executeServiceOperation(
          () => _tagRepository.getNextSortOrder(),
          operationName: 'Get next tag sort order',
          requiresAuth: true,
        ) ??
        0;
  }

  Future<void> reorderTags(List<String> tagIds) async {
    await executeServiceOperation(
      () async {
        await _tagRepository.reorder(tagIds);
        _invalidateTagsCache();
        AppLogger.info('Reordered ${tagIds.length} personal tags');
      },
      operationName: 'Reorder personal tags',
      requiresAuth: true,
    );
  }

  Future<void> moveTagToGroup(String tagId, String? groupId) async {
    await executeServiceOperation(
      () async {
        if (groupId != null) {
          final group = await _groupRepository.read(groupId);
          if (group == null) {
            throw ArgumentError(AppLocale.current.errorGroupDoesNotExist);
          }
        }

        await _tagRepository.moveToGroup(tagId, groupId);
        _invalidateTagsCache();
        AppLogger.info('Moved tag $tagId to group ${groupId ?? "ungrouped"}');
      },
      operationName: 'Move tag to group',
      requiresAuth: true,
    );
  }

  Future<List<PersonalTag>> getTagsByGroup(String? groupId) async {
    return await executeServiceOperation(
          () => _tagRepository.getByGroupId(groupId),
          operationName: 'Get tags by group',
          requiresAuth: true,
        ) ??
        [];
  }

  Stream<List<PersonalTag>> watchTagsByGroup(String? groupId) {
    return _tagRepository.watchByGroupId(groupId);
  }

  Future<List<PersonalTag>> getTagsByIds(List<String> tagIds) async {
    if (tagIds.isEmpty) return [];

    return await executeServiceOperation(
          () => _tagRepository.getByIds(tagIds),
          operationName: 'Get tags by IDs',
          requiresAuth: true,
        ) ??
        [];
  }

  // -- Group CRUD --

  Future<PersonalTagGroup?> createGroup(PersonalTagGroup group) async {
    return await executeServiceOperation(
      () async {
        final nameValidation = PersonalTagGroup.validateName(group.name);
        if (nameValidation != null) {
          throw ArgumentError(nameValidation);
        }

        if (await _groupRepository.nameExists(group.name)) {
          throw ArgumentError(
            AppLocale.current.errorGroupNameExistsWithName(group.name),
          );
        }

        await _groupRepository.create(group);
        clearCache(groupsCacheKey);
        AppLogger.info('Created personal tag group: ${group.name}');
        return group;
      },
      operationName: 'Create personal tag group',
      requiresAuth: true,
    );
  }

  Future<PersonalTagGroup?> getGroup(String groupId) async {
    return await executeServiceOperation<PersonalTagGroup?>(
      () async => await _groupRepository.read(groupId),
      operationName: 'Get personal tag group',
      requiresAuth: true,
    );
  }

  Future<List<PersonalTagGroup>> getAllGroups() async {
    return await getCachedOrExecute(
          groupsCacheKey,
          () => _groupRepository.getAllSorted(),
          cacheDuration: const Duration(minutes: 5),
        ) ??
        [];
  }

  Future<void> updateGroup(PersonalTagGroup group) async {
    await executeServiceOperation(
      () async {
        final nameValidation = PersonalTagGroup.validateName(group.name);
        if (nameValidation != null) {
          throw ArgumentError(nameValidation);
        }

        if (await _groupRepository.nameExists(
          group.name,
          excludeId: group.id,
        )) {
          throw ArgumentError(
            AppLocale.current.errorGroupNameExistsWithName(group.name),
          );
        }

        final updated = group.copyWith(updatedAt: clock.now());
        await _groupRepository.update(updated);
        clearCache(groupsCacheKey);
        AppLogger.info('Updated personal tag group: ${group.name}');
      },
      operationName: 'Update personal tag group',
      requiresAuth: true,
    );
  }

  /// Deletes a group atomically: clears groupId from tags and deletes the group
  /// in a single batch to ensure data consistency.
  Future<void> deleteGroup(String groupId) async {
    await executeServiceOperation(
      () async {
        final batch = _tagRepository.newWriteBatch();

        final clearedCount = await _tagRepository.addClearGroupToBatch(
          batch,
          groupId,
        );

        _groupRepository.addDeleteToBatch(batch, groupId);

        await batch.commit();

        if (clearedCount > 0) {
          AppLogger.info('Atomically cleared group from $clearedCount tags');
        }

        clearCache(groupsCacheKey);
        _invalidateTagsCache();
        AppLogger.info('Deleted personal tag group: $groupId');
      },
      operationName: 'Delete personal tag group',
      requiresAuth: true,
    );
  }

  Stream<List<PersonalTagGroup>> watchGroups() {
    return _groupRepository.watchAllSorted();
  }

  Future<int> getNextGroupSortOrder() async {
    return await executeServiceOperation(
          () => _groupRepository.getNextSortOrder(),
          operationName: 'Get next group sort order',
          requiresAuth: true,
        ) ??
        0;
  }

  Future<void> reorderGroups(List<String> groupIds) async {
    await executeServiceOperation(
      () async {
        await _groupRepository.reorder(groupIds);
        clearCache(groupsCacheKey);
        AppLogger.info('Reordered ${groupIds.length} personal tag groups');
      },
      operationName: 'Reorder personal tag groups',
      requiresAuth: true,
    );
  }

  // -- Rule CRUD (embedded in tags) --

  Future<void> addRuleToTag(String tagId, PersonalTagRule rule) async {
    await executeServiceOperation(
      () async {
        final validation = PersonalTagRule.validate(rule, requireTagId: false);
        if (validation != null) {
          throw ArgumentError(validation);
        }

        final tag = await _tagRepository.read(tagId);
        if (tag == null) {
          throw ArgumentError(AppLocale.current.errorTagDoesNotExist);
        }

        final updatedRules = [...tag.rules, rule];
        final updatedTag = tag.copyWith(rules: updatedRules);
        await _tagRepository.update(updatedTag);
        _invalidateTagsCache();
        AppLogger.info('Added rule "${rule.name}" to tag "${tag.name}"');
      },
      operationName: 'Add rule to tag',
      requiresAuth: true,
    );
  }

  Future<void> updateRuleInTag(String tagId, PersonalTagRule rule) async {
    await executeServiceOperation(
      () async {
        final validation = PersonalTagRule.validate(rule, requireTagId: false);
        if (validation != null) {
          throw ArgumentError(validation);
        }

        final tag = await _tagRepository.read(tagId);
        if (tag == null) {
          throw ArgumentError(AppLocale.current.errorTagDoesNotExist);
        }

        final ruleIndex = tag.rules.indexWhere((r) => r.id == rule.id);
        if (ruleIndex == -1) {
          throw ArgumentError(AppLocale.current.errorRuleDoesNotExist);
        }

        final updatedRules = [...tag.rules];
        updatedRules[ruleIndex] = rule.copyWith(updatedAt: clock.now());
        final updatedTag = tag.copyWith(rules: updatedRules);
        await _tagRepository.update(updatedTag);
        _invalidateTagsCache();
        AppLogger.info('Updated rule "${rule.name}" in tag "${tag.name}"');
      },
      operationName: 'Update rule in tag',
      requiresAuth: true,
    );
  }

  Future<void> removeRuleFromTag(String tagId, String ruleId) async {
    await executeServiceOperation(
      () async {
        final tag = await _tagRepository.read(tagId);
        if (tag == null) {
          throw ArgumentError(AppLocale.current.errorTagDoesNotExist);
        }

        final updatedRules = tag.rules.where((r) => r.id != ruleId).toList();
        final updatedTag = tag.copyWith(rules: updatedRules);
        await _tagRepository.update(updatedTag);
        _invalidateTagsCache();
        AppLogger.info('Removed rule $ruleId from tag "${tag.name}"');
      },
      operationName: 'Remove rule from tag',
      requiresAuth: true,
    );
  }

  Future<void> setRuleEnabled(
    String tagId,
    String ruleId, {
    required bool enabled,
  }) async {
    await executeServiceOperation(
      () async {
        final tag = await _tagRepository.read(tagId);
        if (tag == null) {
          throw ArgumentError(AppLocale.current.errorTagDoesNotExist);
        }

        final ruleIndex = tag.rules.indexWhere((r) => r.id == ruleId);
        if (ruleIndex == -1) {
          throw ArgumentError(AppLocale.current.errorRuleDoesNotExist);
        }

        final updatedRules = [...tag.rules];
        updatedRules[ruleIndex] = updatedRules[ruleIndex].copyWith(
          isEnabled: enabled,
          updatedAt: clock.now(),
        );
        final updatedTag = tag.copyWith(rules: updatedRules);
        await _tagRepository.update(updatedTag);
        _invalidateTagsCache();
        AppLogger.info('Set rule $ruleId enabled: $enabled');
      },
      operationName: 'Set rule enabled',
      requiresAuth: true,
    );
  }

  /// The same change on the recipes the user is invited to (BUT-2660), where
  /// their tags are on their own copy.
  Future<int> _onInvited(
    Future<int> Function(InvitedRecipeRepository copies) change,
  ) async {
    final copies = _getInvitedRecipes?.call();
    return copies == null ? 0 : change(copies);
  }

  RecipeRepository? _getRecipeRepository() {
    try {
      return _getRecipeRepositoryFn();
    } catch (e) {
      AppLogger.warning(
        'RecipeRepository unavailable for tag cascade — '
        'recipe documents may retain stale tag data until next retag. '
        'Error: $e',
      );
      return null;
    }
  }

  FirebaseRecipeRepository? _getFirebaseRecipeRepository() {
    final repo = _getRecipeRepository();
    return repo is FirebaseRecipeRepository ? repo : null;
  }
}
