/// Service orchestrating CookSnap photo uploads, CRUD, and notifications.
library;

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:image_picker/image_picker.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/repositories/interfaces/cook_snap_repository.dart';
import 'package:butlery/repositories/interfaces/friends_repository.dart';
import 'package:butlery/services/cook_snap_links.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/offline/cook_snap_queue_metadata.dart';
import 'package:butlery/services/offline/queued_change.dart';
import 'package:butlery/services/notifications/notification_types.dart';

/// What [CookSnapService.addCookSnap] did with the picked photos.
class CookSnapAddResult {
  const CookSnapAddResult.created(CookSnap this.snap) : queued = false;

  /// The photos are on the device and the snap is created when they are all up.
  const CookSnapAddResult.queued() : snap = null, queued = true;

  final CookSnap? snap;
  final bool queued;
}

class CookSnapService extends BaseService {
  final CookSnapRepository _repository;
  final FriendsRepository _friendsRepository;

  final CookSnapLinks _links;

  CookSnapService({
    required CookSnapRepository repository,
    required FriendsRepository friendsRepository,
    required CookSnapLinks links,
  }) : _repository = repository,
       _friendsRepository = friendsRepository,
       _links = links;

  @override
  String get serviceName => 'CookSnapService';

  /// Picks one or more images, uploads them, and creates a CookSnap.
  ///
  /// BUT-949: when [allowMultiple] is true and [source] is the gallery, the
  /// user may pick up to [CookSnap.maxPhotos] photos (an album); the camera
  /// path always yields a single photo. The first photo is the album cover.
  ///
  /// Offline, the photos are queued on the device instead and the snap is
  /// created once they are all up ([CookSnapAddResult.queued]).
  ///
  /// [pickedFile] is for a caller that already has the photo, so the user is
  /// not asked to pick it a second time: the picker is not opened, the snap
  /// holds that one photo, and [source] and [allowMultiple] are not read.
  ///
  /// Returns null if the user cancelled or an error occurred.
  Future<CookSnapAddResult?> addCookSnap({
    required String recipeId,
    required String recipeAuthorId,
    required String recipeName,
    required ImageSource source,
    String? caption,
    bool allowMultiple = false,
    CookSnapVisibility visibility = CookSnapVisibility.sameAsRecipe,
    File? pickedFile,
  }) async {
    return executeServiceOperation<CookSnapAddResult?>(
      () async {
        final online = _links.connectivity().isConnectedToInternet;
        // Refused before the picker opens, so photos are never picked only to
        // be lost (the web has no queue).
        final offline = _links.offline();
        if (!online && !(offline?.isQueueReady ?? false)) {
          throw Exception('Cannot upload photos while offline');
        }

        // Validate caption — at queue time too, so a refused caption never
        // waits in the queue. Gate via ContentFilterService.ensureClean to
        // share the canonical pre-publish path with recipe titles, group
        // names, and profile bios (BUT-517).
        var validCaption = caption;
        if (validCaption != null && validCaption.trim().isNotEmpty) {
          final filter = _links.contentFilter();
          final result = filter.ensureClean(
            validCaption,
            fieldName: 'cook_snap_caption',
          );
          if (!result.isClean) {
            throw Exception(
              result.reason ?? 'Caption contains inappropriate language',
            );
          }
          if (validCaption.length > CookSnap.maxCaptionLength) {
            validCaption = validCaption.substring(0, CookSnap.maxCaptionLength);
          }
        }

        // Pick image(s). BUT-949: album pick is gallery-only; the camera
        // path is inherently single-shot.
        final files = <File>[];
        if (pickedFile != null) {
          files.add(pickedFile);
        } else {
          final imagePicker = _links.imagePicker();
          if (allowMultiple && source == ImageSource.gallery) {
            files.addAll(
              await imagePicker.pickMultipleImages(
                maxImages: CookSnap.maxPhotos,
              ),
            );
          } else {
            final file = await imagePicker.pickImage(source);
            if (file != null) files.add(file);
          }
        }
        if (files.isEmpty) return null;

        final permissionService = _links.permissions();
        final userId = permissionService.currentUserId;
        if (userId == null) throw Exception('Not authenticated');

        if (!online) {
          // The author's name and picture are read when the snap is created,
          // from the profile then, not stored with the photos now.
          await _queueOffline(
            offline!,
            files: files,
            userId: userId,
            recipeId: recipeId,
            recipeAuthorId: recipeAuthorId,
            recipeName: recipeName,
            visibility: visibility,
            caption: validCaption,
          );
          return const CookSnapAddResult.queued();
        }

        // Upload each photo, preserving pick order (cover first). The first
        // photo's thumbnail is used as the album thumbnail.
        final uploadService = _links.imageUpload();
        final photoUrls = <String>[];
        String? coverThumbnailUrl;
        for (final file in files) {
          final result = await uploadService.uploadImage(
            file: file,
            userId: userId,
          );
          if (!result.success || result.url == null) {
            throw Exception(result.error ?? 'Upload failed');
          }
          photoUrls.add(result.url!);
          coverThumbnailUrl ??= result.thumbnailUrl;
        }

        // Build CookSnap
        final userService = _links.users();
        final profile = userService.currentUserProfile;

        final snap = CookSnap.create(
          recipeId: recipeId,
          userId: userId,
          userDisplayName: profile?.displayName ?? '?',
          userAvatarUrl: profile?.avatarUrl,
          photoUrls: photoUrls,
          thumbnailUrl: coverThumbnailUrl,
          caption: validCaption,
          visibility: visibility,
        );

        // Save to Firestore
        await _repository.addCookSnap(snap);

        AppLogger.success('CookSnap added for recipe $recipeId');

        announceCookSnap(
          snap,
          recipeAuthorId: recipeAuthorId,
          recipeName: recipeName,
          senderName: profile?.displayName ?? '?',
        );

        return CookSnapAddResult.created(snap);
      },
      operationName: 'addCookSnap',
    );
  }

  Future<void> _queueOffline(
    OfflineService offline, {
    required List<File> files,
    required String userId,
    required String recipeId,
    required String recipeAuthorId,
    required String recipeName,
    required CookSnapVisibility visibility,
    required String? caption,
  }) async {
    // List order is pick order; the cover is the first photo.
    await offline.userStorage.queueImageGroupForUser(
      imagePaths: [for (final file in files) file.path],
      entityType: cookSnapEntityType,
      entityId: const Uuid().v4(),
      userId: userId,
      targetPath: 'users/$userId/recipes',
      metadata: cookSnapQueueMetadata(
        recipeId: recipeId,
        recipeAuthorId: recipeAuthorId,
        recipeName: recipeName,
        visibility: visibility,
        caption: caption,
      ),
    );
    await offline.refreshSyncState();
    AppLogger.info('CookSnap for recipe $recipeId queued offline');
  }

  /// What follows a snap that has reached the server: the feed event and the
  /// note to the recipe's author. Shared with the offline queue, which sends
  /// the snap later.
  void announceCookSnap(
    CookSnap snap, {
    required String recipeAuthorId,
    required String recipeName,
    required String senderName,
  }) {
    // The feed reaches every friend, so a photo only its author may see is
    // never put there. The cook's own row, if it has one, stays without it.
    if (snap.visibility != CookSnapVisibility.onlyMe) {
      try {
        _links.activityFeed().emitCookedPhotos(
          recipeId: snap.recipeId,
          recipeTitle: recipeName,
          cookedAt: snap.createdAt,
          photoUrls: snap.photoUrls,
          caption: snap.caption,
        );
      } catch (_) {}
    }

    if (recipeAuthorId != snap.userId) {
      _notifyRecipeAuthor(
        recipeAuthorId: recipeAuthorId,
        recipeId: snap.recipeId,
        senderName: senderName,
        recipeName: recipeName,
      );
    }
  }

  /// Deletes a cook snap and its storage files.
  Future<void> deleteCookSnap(String snapId) async {
    return executeServiceOperation(
      () async {
        await _repository.deleteCookSnap(snapId);
        AppLogger.info('CookSnap $snapId deleted');
      },
      operationName: 'deleteCookSnap',
    );
  }

  /// Gets cook snaps for a recipe, friends-gated. Fetches the caller's
  /// friend ids and passes [self + friend ids] as the allow-list. Returns
  /// an empty list when not authenticated.
  Future<List<CookSnap>> getCookSnapsForRecipe(
    String recipeId, {
    int limit = 20,
  }) async {
    final userId = _currentUserId();
    if (userId == null) return const [];
    final friendIds = await _resolveFriendIds(userId);
    return _repository.getCookSnapsForRecipe(
      recipeId,
      viewerId: userId,
      friendIds: friendIds.toSet(),
      limit: limit,
    );
  }

  /// Watches cook snaps for a recipe in real-time. Re-queries when the
  /// caller's friend list changes (debounced via `distinct`); identical
  /// friend-set emissions don't trigger a resubscribe.
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) {
    final userId = _currentUserId();
    if (userId == null) return Stream<List<CookSnap>>.value(const []);

    return _friendsRepository
        .friendIdsStream(userId)
        .map((ids) => ids.toSet())
        .distinct(const SetEquality<String>().equals)
        .switchMap(
          (friendIds) => _repository.watchCookSnaps(
            recipeId,
            viewerId: userId,
            friendIds: friendIds,
            limit: limit,
          ),
        );
  }

  String? _currentUserId() => _links.permissions().currentUserId;

  /// Friend ids — read from the in-memory `UnifiedFriendsService` cache
  /// when available (saves a Firestore round-trip on the recipe-detail
  /// hot path) and fall back to a fresh repo fetch on cold start.
  Future<Iterable<String>> _resolveFriendIds(String userId) async {
    final unified = _links.friends();
    if (unified != null && unified.isInitialized) {
      return unified.friends.map((u) => u.uid);
    }
    return _friendsRepository.fetchFriendIds(userId);
  }

  /// Gets all cook snaps by a user (for GDPR export).
  Future<List<CookSnap>> getCookSnapsByUser(String userId) async {
    return await _repository.getCookSnapsByUser(userId);
  }

  /// Deletes all cook snaps by a user (for account deletion).
  Future<int> deleteAllByUser(String userId) async {
    return await _repository.deleteAllByUser(userId);
  }

  void _notifyRecipeAuthor({
    required String recipeAuthorId,
    required String recipeId,
    required String senderName,
    required String recipeName,
  }) {
    try {
      final notificationService = _links.notifications();
      notificationService.sendImmediateNotification(
        targetUserIds: [recipeAuthorId],
        strategy: NotificationStrategy.cookSnapAdded,
        variables: {
          'senderName': senderName,
          'recipeName': recipeName,
        },
        additionalData: {'recipeId': recipeId},
      );
    } catch (e) {
      // Non-critical — don't fail the snap creation if notification fails
      AppLogger.warning('Failed to send cook snap notification: $e');
    }
  }
}
