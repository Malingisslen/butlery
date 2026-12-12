import 'package:clock/clock.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/models/friend_request.dart';
import 'package:butlery/models/user_profile.dart' as model;
import 'package:butlery/models/search/search_result.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/services/notifications/notification_translations.dart';

import 'package:butlery/services/user_service/user_service_roles.dart'
    as user_svc;
import 'package:butlery/repositories/firebase/firebase_block_repository.dart';
import 'package:butlery/repositories/firebase/friends/friend_relationship_repository.dart';
import 'package:butlery/services/notifications/notification_service.dart'
    as notif;
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/core/constants/firestore_collections.dart';

/// What a block attempt actually achieved.
///
/// Three states rather than a bool, because "the block row was written but
/// the friendship is still there" and "you are not blocked from anything"
/// are different things to tell someone who just blocked a person
/// (BUT-2022).
enum BlockOutcome {
  /// The block stands and everything it implies was cleaned up.
  blocked,

  /// The block STANDS — the person cannot reach you — but clearing the
  /// friendship or a pending request did not finish.
  blockedWithCleanupIssues,

  /// The block row was not written. The user is not protected, and nothing
  /// else was changed either: the write is attempted before any teardown.
  failed;

  /// Whether the protective write landed. The two blocked states share this;
  /// only [failed] does not. Named apart from
  /// `FriendsManagementOperations.isBlocked`, which answers about a PERSON
  /// rather than about an attempt.
  bool get blockLanded => switch (this) {
    BlockOutcome.blocked || BlockOutcome.blockedWithCleanupIssues => true,
    BlockOutcome.failed => false,
  };
}

/// Friends management operations handling request lifecycle, relationship management, user discovery, blocking, and notification integration.
class FriendsManagementOperations extends BaseService {
  @override
  String get serviceName => 'FriendsManagementOperations';

  final String? Function() _getCurrentUserId;
  final String? Function() _getCurrentUserDisplayName;
  final List<model.UserProfile> Function() _getFriends;
  final List<FriendRequest> Function() _getIncomingRequests;
  final List<FriendRequest> Function() _getOutgoingRequests;
  final Set<String> Function() _getBlockedUsers;
  final FirebaseFirestore Function() _getFirestore;
  final FriendRelationshipRepository _relationshipRepository;
  final void Function(FriendRequest) _addOutgoingRequestInternal;
  final void Function(String) _removeOutgoingRequestInternal;
  final void Function(String) _removeIncomingRequestInternal;
  final void Function(model.UserProfile) _addFriendInternal;
  final void Function(String) _removeFriendInternal;
  final Future<void> Function(FriendRequest) _syncFriendRequestToFirebase;
  final Future<void> Function(FriendRequest) _updateFriendRequestStatus;
  final Future<void> Function() _refresh;

  final user_svc.ProfileDirectory _userService;
  final FirebaseBlockRepository _blockRepository;
  final notif.NotificationService? Function() _getNotificationService;
  final AnalyticsService? Function() _getAnalyticsService;

  FriendsManagementOperations({
    required String? Function() getCurrentUserId,
    required String? Function() getCurrentUserDisplayName,
    required List<model.UserProfile> Function() getFriends,
    required List<FriendRequest> Function() getIncomingRequests,
    required List<FriendRequest> Function() getOutgoingRequests,
    required Set<String> Function() getBlockedUsers,
    required FirebaseFirestore Function() getFirestore,
    required FriendRelationshipRepository relationshipRepository,
    required void Function(FriendRequest) addOutgoingRequestInternal,
    required void Function(String) removeOutgoingRequestInternal,
    required void Function(String) removeIncomingRequestInternal,
    required void Function(model.UserProfile) addFriendInternal,
    required void Function(String) removeFriendInternal,
    required Future<void> Function(FriendRequest) syncFriendRequestToFirebase,
    required Future<void> Function(FriendRequest) updateFriendRequestStatus,
    required Future<void> Function() refresh,
    required user_svc.ProfileDirectory userService,
    required FirebaseBlockRepository blockRepository,
    notif.NotificationService? Function()? getNotificationService,
    AnalyticsService? Function()? getAnalyticsService,
  }) : _userService = userService,
       _blockRepository = blockRepository,
       _getNotificationService = getNotificationService ?? (() => null),
       _getAnalyticsService = getAnalyticsService ?? (() => null),
       _getCurrentUserId = getCurrentUserId,
       _getCurrentUserDisplayName = getCurrentUserDisplayName,
       _getFriends = getFriends,
       _getIncomingRequests = getIncomingRequests,
       _getOutgoingRequests = getOutgoingRequests,
       _getBlockedUsers = getBlockedUsers,
       _getFirestore = getFirestore,
       _relationshipRepository = relationshipRepository,
       _addOutgoingRequestInternal = addOutgoingRequestInternal,
       _removeOutgoingRequestInternal = removeOutgoingRequestInternal,
       _removeIncomingRequestInternal = removeIncomingRequestInternal,
       _addFriendInternal = addFriendInternal,
       _removeFriendInternal = removeFriendInternal,
       _syncFriendRequestToFirebase = syncFriendRequestToFirebase,
       _updateFriendRequestStatus = updateFriendRequestStatus,
       _refresh = refresh;

  notif.NotificationService? get _notificationService =>
      _getNotificationService();

  /// Block/unblock analytics live here rather than on FriendsViewModel so that
  /// every caller records them — the settings screen manages its own state and
  /// calls this class directly, and [blockUsers]/[unblockUsers] never go near a
  /// ViewModel at all. Optional because a unit test may stand this class up
  /// without the analytics singleton.
  AnalyticsService? get _analyticsService => _getAnalyticsService();

  Future<bool> sendFriendRequest(String recipientId, {String? message}) async {
    // Validate input
    if (ValidationUtils.isNullOrEmpty(recipientId)) {
      return false;
    }

    final result = await executeServiceOperation(() async {
      // Check authentication
      final currentUserId = _getCurrentUserId();
      final currentUserDisplayName = _getCurrentUserDisplayName();

      if (ValidationUtils.isNullOrEmpty(currentUserId) ||
          ValidationUtils.isNullOrEmpty(currentUserDisplayName)) {
        throw Exception(AppLocale.current.errorAuthenticationPleaseLogin);
      }

      // Validate not sending to self
      if (recipientId == currentUserId) {
        throw Exception('Cannot send friend request to yourself');
      }

      // Check if already friends
      if (isFriend(recipientId)) {
        throw Exception('Already friends with this user');
      }

      // Check if request already exists
      if (hasOutgoingRequest(recipientId)) {
        throw Exception('Friend request already sent to this user');
      }

      // Check if there's an incoming request from this user
      if (hasIncomingRequest(recipientId)) {
        throw Exception('This user has already sent you a friend request');
      }

      // Block enforcement: cannot send friend request to blocked user
      if (isBlocked(recipientId)) {
        throw Exception('Cannot send friend request to a blocked user');
      }

      final request = FriendRequest.create(
        fromUserId: currentUserId!,
        toUserId: recipientId,
        message: message,
      );

      // Add to local state (optimistic update)
      _addOutgoingRequestInternal(request);

      try {
        // Send to Firebase
        await _syncFriendRequestToFirebase(request);
      } catch (e) {
        // Rollback optimistic update on Firebase write failure
        _removeOutgoingRequestInternal(request.id);
        rethrow;
      }

      // Send notification to recipient (non-critical, don't rollback on failure)
      final recipientDisplayName = 'User ${recipientId.substring(0, 6)}...';
      unawaited(
        _sendFriendRequestNotification(
          request,
          currentUserDisplayName,
          recipientDisplayName,
        ),
      );

      return true;
    }, operationName: 'Send Friend Request');
    return result == true;
  }

  Future<bool> acceptFriendRequest(String requestId) async {
    if (ValidationUtils.isNullOrEmpty(requestId)) {
      return false;
    }

    final result = await executeServiceOperation(() async {
      final request = _getIncomingRequests()
          .where((r) => r.id == requestId)
          .firstOrNull;

      if (request == null) {
        throw Exception('Friend request not found');
      }

      // Fetch real user profile for the friend request sender
      final userProfile = await _userService.getUserProfile(request.fromUserId);
      if (userProfile == null) {
        throw Exception(
          'Could not fetch user profile for friend request sender',
        );
      }

      final friend = userProfile;

      // Resolve the request document reference for atomic update
      final requestQuery = await _getFirestore()
          .collection(FirestoreCollections.socialRequests)
          .where('fromUserId', isEqualTo: request.fromUserId)
          .where('toUserId', isEqualTo: request.toUserId)
          .limit(1)
          .get();

      if (requestQuery.docs.isEmpty) {
        throw Exception('Friend request document not found in Firestore');
      }

      // Atomic: creates mutual friendship + marks request accepted in one transaction
      await _relationshipRepository.acceptFriendAtomically(
        _getCurrentUserId()!,
        request.fromUserId,
        requestDocRef: requestQuery.docs.first.reference,
      );

      // Update local state AFTER successful transaction
      _addFriendInternal(friend);
      _removeIncomingRequestInternal(requestId);

      // Send notification to the original sender (non-critical)
      unawaited(
        _sendFriendRequestAcceptedNotification(
          request,
          _getCurrentUserDisplayName(),
        ),
      );

      // Refresh state from Firebase to ensure consistency
      try {
        await _refresh();
        AppLogger.success('✅ State refreshed after friend request acceptance');
      } catch (e) {
        AppLogger.warning(
          '⚠️ State refresh failed after friend acceptance, but operation completed: $e',
        );
        // Don't fail the entire operation just because refresh failed
      }

      return true;
    }, operationName: 'Accept Friend Request');
    return result == true;
  }

  Future<bool> rejectFriendRequest(String requestId) async {
    if (ValidationUtils.isNullOrEmpty(requestId)) {
      return false;
    }

    final result = await executeServiceOperation(() async {
      final request = _getIncomingRequests()
          .where((r) => r.id == requestId)
          .firstOrNull;

      if (request == null) {
        throw Exception('Friend request not found');
      }

      // Update request status
      final rejectedRequest = request.copyWith(
        status: FriendRequestStatus.rejected,
        respondedAt: clock.now(),
      );

      // Firebase first — local list.remove can't throw
      await _updateFriendRequestStatus(rejectedRequest);
      _removeIncomingRequestInternal(requestId);

      AppLogger.success(
        'Friend request rejected from ${request.fromUserId.maskedUserId}',
      );
      return true;
    }, operationName: 'Reject Friend Request');
    return result == true;
  }

  Future<bool> cancelFriendRequest(String requestId) async {
    if (ValidationUtils.isNullOrEmpty(requestId)) {
      return false;
    }

    final result = await executeServiceOperation(() async {
      final request = _getOutgoingRequests()
          .where((r) => r.id == requestId)
          .firstOrNull;

      if (request == null) {
        throw Exception('Friend request not found');
      }

      // Update request status
      final cancelledRequest = request.copyWith(
        status: FriendRequestStatus.cancelled,
        respondedAt: clock.now(),
      );

      await _updateFriendRequestStatus(cancelledRequest);
      _removeOutgoingRequestInternal(requestId);

      AppLogger.success(
        'Friend request cancelled to ${request.toUserId.maskedUserId}',
      );
      return true;
    }, operationName: 'Cancel Friend Request');
    return result == true;
  }

  Future<bool> removeFriend(String friendId) async {
    if (ValidationUtils.isNullOrEmpty(friendId)) {
      return false;
    }

    final result = await executeServiceOperation(() async {
      final friend = _getFriends().where((f) => f.uid == friendId).firstOrNull;

      if (friend == null) {
        throw Exception('Friend not found');
      }

      await _relationshipRepository.removeMutualFriends(
        _getCurrentUserId()!,
        friendId,
      );
      _removeFriendInternal(friendId);

      AppLogger.success('Removed friend: ${friend.displayName.maskedName}');
      return true;
    }, operationName: 'Remove Friend');
    return result == true;
  }

  /// Blocks [userId]: writes the block row FIRST, then clears the friendship
  /// and both directions of pending requests.
  ///
  /// The order is the whole fix (BUT-2022, Malin's call 2026-09-05). Before
  /// it, a failure in the block write left the friendship and the requests
  /// already destroyed while the user was told "kunde inte blockera" — the
  /// app denying that anything happened at the moment the irreversible part
  /// had. Written this way round, the step that cannot be undone is the one
  /// that succeeds, and a failure in the cleanup leaves a block that IS in
  /// force.
  ///
  /// The returned outcome distinguishes the three cases, because they are
  /// three different things to tell someone who just blocked a person:
  /// protected, protected-but-something-is-left-over, and not protected.
  Future<BlockOutcome> blockUser(String userId) async {
    final blockRepo = _blockRepository;
    try {
      await blockRepo.blockUser(userId);
    } catch (e) {
      // Nothing has been torn down yet, so this is the one clean failure:
      // the user is not protected and nothing else changed.
      AppLogger.error('Failed to block user', e);
      return BlockOutcome.failed;
    }

    AppLogger.success('User blocked');
    var cleanupComplete = true;

    // From here the block STANDS. Every step below is cleanup, and a failure
    // in it must never be reported as a failure to block.
    try {
      if (isFriend(userId) && !await removeFriend(userId)) {
        // `removeFriend` swallows its own error and answers false; ignoring
        // that answer is how a block could stand with the friendship intact
        // and nobody the wiser.
        cleanupComplete = false;
        AppLogger.warning('Block stands, but the friendship was not removed');
      }

      final incomingFromBlocked = _getIncomingRequests()
          .where((r) => r.fromUserId == userId)
          .toList();
      final outgoingToBlocked = _getOutgoingRequests()
          .where((r) => r.toUserId == userId)
          .toList();

      for (final request in incomingFromBlocked) {
        _removeIncomingRequestInternal(request.id);
        // Delete from Firebase (cancelled requests use delete per C2 fix)
        await _updateFriendRequestStatus(
          request.copyWith(
            status: FriendRequestStatus.cancelled,
            respondedAt: clock.now(),
          ),
        );
      }
      for (final request in outgoingToBlocked) {
        _removeOutgoingRequestInternal(request.id);
        await _updateFriendRequestStatus(
          request.copyWith(
            status: FriendRequestStatus.cancelled,
            respondedAt: clock.now(),
          ),
        );
      }
    } catch (e) {
      cleanupComplete = false;
      AppLogger.error('Block stands, but cleanup after it failed', e);
    }

    // Not awaited into the return path: this method now promises an outcome,
    // and a telemetry throw would escape it — no caller catches, so the
    // profile surface would show nothing and the chat surface would report a
    // failed block that is standing.
    unawaited(
      Future<void>.sync(
        () async =>
            _analyticsService?.social.logUserBlocked(blockedUserId: userId),
      ).catchError((Object e) {
        AppLogger.warning('Block analytics failed: $e');
      }),
    );
    return cleanupComplete
        ? BlockOutcome.blocked
        : BlockOutcome.blockedWithCleanupIssues;
  }

  /// Removes the blocks row, then reports whether that row is gone.
  ///
  /// The return value answers ONE question — does the block still stand — and
  /// the analytics call sits outside the path that decides it, the same way
  /// [blockUser] does. Before BUT-2069 the call was awaited inside the `try`,
  /// so a throwing `logUserUnblocked` turned a landed unblock into `false`:
  /// the app denying something that had already happened, which is the shape
  /// BUT-2022 removed from [blockUser] and left standing here.
  ///
  /// Telemetry failures are logged and nothing else. `AppLogger.warning` writes
  /// to the dev console only — it reaches neither Crashlytics nor any analytics
  /// aggregate — so a run of failed unblock events would undercount silently.
  /// That is the accepted price of not letting telemetry decide what the user
  /// is told, and it is the same trade [blockUser] already makes.
  Future<bool> unblockUser(String userId) async {
    final blockRepo = _blockRepository;
    try {
      // Delete from blocks collection (real-time stream updates in-memory cache)
      await blockRepo.unblockUser(userId);
    } catch (e) {
      AppLogger.error('Failed to unblock user', e);
      return false;
    }

    AppLogger.success('User unblocked');
    unawaited(
      Future<void>.sync(
        () async =>
            _analyticsService?.social.logUserUnblocked(unblockedUserId: userId),
      ).catchError((Object e) {
        AppLogger.warning('Unblock analytics failed: $e');
      }),
    );
    return true;
  }

  /// BUT-993: bulk block. Loops [blockUser] per id. A batched Firestore write isn't a clean optimisation here
  /// because each block also triggers removeFriend + cancel-pending-requests
  /// side-effects per user, which can't be coalesced into a single write op.
  ///
  /// Returns the count of blocks that landed.
  Future<int> blockUsers(List<String> userIds) async {
    if (userIds.isEmpty) return 0;
    var succeeded = 0;
    for (final userId in userIds) {
      // Counts blocks that LANDED. A leftover friendship still means that
      // person is blocked, and reporting it as a failure would undercount
      // protections that are in force.
      if ((await blockUser(userId)).blockLanded) succeeded++;
    }
    AppLogger.info('Bulk-block: $succeeded of ${userIds.length} succeeded');
    return succeeded;
  }

  /// BUT-993: bulk unblock. Loops [unblockUser] per id. Unlike [blockUsers],
  /// the underlying op is a single blocks-collection delete — a future
  /// optimisation could batch all deletes into one Firestore `WriteBatch`.
  /// Loop kept for symmetry with [blockUsers] until a real perf signal forces
  /// the batch path.
  ///
  /// Returns the count of unblocks that landed.
  Future<int> unblockUsers(List<String> userIds) async {
    if (userIds.isEmpty) return 0;
    var succeeded = 0;
    for (final userId in userIds) {
      if (await unblockUser(userId)) succeeded++;
    }
    AppLogger.info('Bulk-unblock: $succeeded of ${userIds.length} succeeded');
    return succeeded;
  }

  List<model.UserProfile> getAllFriends() {
    return List.unmodifiable(_getFriends());
  }

  model.UserProfile? getFriendById(String friendId) {
    return _getFriends().where((f) => f.uid == friendId).firstOrNull;
  }

  bool isFriend(String userId) {
    return _getFriends().any((f) => f.uid == userId);
  }

  List<model.UserProfile> getOnlineFriends() {
    // model.UserProfile doesn't have isOnline property, so return all friends for now
    return _getFriends().toList();
  }

  List<model.UserProfile> getFriendsByCategory(String category) {
    // This would need to be implemented with category relationships
    return _getFriends().toList();
  }

  List<model.UserProfile> searchFriends(String query) {
    final searchTerm = query.toLowerCase();
    return _getFriends()
        .where((f) => f.displayName.toLowerCase().contains(searchTerm))
        .toList();
  }

  Future<List<model.UserProfile>> searchUsers(String query) async =>
      (await searchUsersResult(query)).hits;

  /// Like [searchUsers] but carries a `failed` flag (BUT-1442): true when the
  /// user-search backend errored (an outage) rather than legitimately matching
  /// nobody, so the friend-search UI can show a degraded notice instead of a
  /// neutral "no users found" state. Locally-matched current friends are still
  /// returned even on a backend failure.
  Future<SearchResult<model.UserProfile>> searchUsersResult(
    String query,
  ) async {
    try {
      AppLogger.info('Searching users with query: $query');

      // Search current friends first (local, never fails)
      final currentFriends = searchFriends(query);

      // Search for new users from UserService (carries the failure flag)
      final usersResult = await _userService.searchUsersResult(query);

      // Combine results, prioritizing current friends
      final combinedResults = <model.UserProfile>[];

      // Add current friends first
      combinedResults.addAll(currentFriends);

      // Add new users that aren't already friends
      final currentFriendIds = currentFriends.map((f) => f.uid).toSet();
      final newUsers = usersResult.hits
          .where((user) => !currentFriendIds.contains(user.uid))
          .toList();
      combinedResults.addAll(newUsers);

      // Defense-in-depth: filter out current user even though the repository
      // layer should already exclude them from search results.
      final currentUserId = _getCurrentUserId();
      if (currentUserId != null) {
        combinedResults.removeWhere((user) => user.uid == currentUserId);
      }

      AppLogger.info(
        'Search returned ${currentFriends.length} current friends and '
        '${newUsers.length} new users (backend failed: ${usersResult.failed})',
      );
      return SearchResult(
        hits: combinedResults,
        totalHits: combinedResults.length,
        page: 0,
        totalPages: 1,
        processingTimeMs: 0,
        failed: usersResult.failed,
      );
    } catch (e) {
      AppLogger.error('Failed to search users', e);
      return const SearchResult.failure();
    }
  }

  List<FriendRequest> getIncomingRequests() {
    return List.unmodifiable(_getIncomingRequests());
  }

  List<FriendRequest> getOutgoingRequests() {
    return List.unmodifiable(_getOutgoingRequests());
  }

  bool hasOutgoingRequest(String userId) {
    return _getOutgoingRequests().any(
      (r) => r.toUserId == userId && r.status == FriendRequestStatus.pending,
    );
  }

  bool hasIncomingRequest(String userId) {
    return _getIncomingRequests().any(
      (r) => r.fromUserId == userId && r.status == FriendRequestStatus.pending,
    );
  }

  int getIncomingRequestCount() {
    return _getIncomingRequests().length;
  }

  bool isBlocked(String userId) {
    return _getBlockedUsers().contains(userId);
  }

  List<String> getBlockedUsers() {
    return List.unmodifiable(_getBlockedUsers());
  }

  Future<Map<String, DateTime>> getBlockedAtByUserId() {
    return _blockRepository.getBlockedAtByUserId();
  }

  Map<String, dynamic> getFriendStats() {
    final totalFriends = _getFriends().length;
    const onlineFriends = 0; // model.UserProfile doesn't have isOnline property
    final categoryCounts = <String, int>{};

    return {
      'totalFriends': totalFriends,
      'onlineFriends': onlineFriends,
      'offlineFriends': totalFriends - onlineFriends,
      'incomingRequests': _getIncomingRequests().length,
      'outgoingRequests': _getOutgoingRequests().length,
      'blockedUsers': _getBlockedUsers().length,
      'categoryCounts': categoryCounts,
    };
  }

  Future<List<model.UserProfile>> getMutualFriends(String userId) async {
    try {
      if (_getCurrentUserId() == null) {
        AppLogger.error('Cannot get mutual friends: User not authenticated');
        return [];
      }

      if (userId == _getCurrentUserId()) {
        AppLogger.error('Cannot get mutual friends with yourself');
        return [];
      }

      // Get current user's friends
      final currentUserFriends = _getFriends().map((f) => f.uid).toSet();

      if (currentUserFriends.isEmpty) {
        AppLogger.debug('No friends to compare for mutual friends');
        return [];
      }

      // Query Firebase for the target user's friends
      final firestore = _getFirestore();
      final targetUserFriendsQuery = await firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userFriends)
          .get();

      // Get target user's friend IDs
      final targetUserFriendIds = targetUserFriendsQuery.docs
          .map((doc) => doc.id)
          .toSet();

      // Find intersection (mutual friends)
      final mutualFriendIds = currentUserFriends
          .intersection(targetUserFriendIds)
          .toList();

      if (mutualFriendIds.isEmpty) {
        AppLogger.debug(
          'No mutual friends found with user ${userId.maskedUserId}',
        );
        return [];
      }

      // Get model.UserProfile objects for mutual friends
      final mutualFriends = <model.UserProfile>[];
      for (final friendId in mutualFriendIds) {
        final friend = _getFriends()
            .where((f) => f.uid == friendId)
            .firstOrNull;
        if (friend != null) {
          mutualFriends.add(friend);
        }
      }

      AppLogger.success(
        'Found ${mutualFriends.length} mutual friends with user ${userId.maskedUserId}',
      );
      return mutualFriends;
    } catch (e) {
      AppLogger.error('Failed to get mutual friends', e);
      return [];
    }
  }

  Future<void> _sendFriendRequestNotification(
    FriendRequest request,
    String? senderDisplayName,
    String recipientDisplayName,
  ) async {
    if (_notificationService == null) {
      AppLogger.debug(
        'Notification service not available - skipping friend request notification',
      );
      return;
    }

    try {
      await _notificationService!.sendImmediateNotification(
        targetUserIds: [request.toUserId],
        strategy: NotificationStrategy.friendRequest,
        variables: {'senderName': knownStoredName(senderDisplayName).orEmpty()},
        // The recipient's language is unknown here, so each slot names the
        // unknown sender in its own language (BUT-2351).
        variablesByLocale: localizedVariables(
          (l) => {
            'senderName': storedNameOr(senderDisplayName, l.displayUnknownUser),
          },
        ),
        additionalData: {
          'senderUserId': request.fromUserId,
          'requestId': request.id,
          'message': request.message.orEmpty(),
        },
      );

      AppLogger.success(
        'Friend request notification sent to $recipientDisplayName',
      );
    } catch (e) {
      AppLogger.warning('Failed to send friend request notification: $e');
    }
  }

  Future<void> _sendFriendRequestAcceptedNotification(
    FriendRequest request,
    String? acceptorDisplayName,
  ) async {
    if (_notificationService == null) {
      AppLogger.debug(
        'Notification service not available - skipping friend request accepted notification',
      );
      return;
    }

    try {
      await _notificationService!.sendImmediateNotification(
        targetUserIds: [request.fromUserId],
        strategy: NotificationStrategy.friendRequestAccepted,
        variables: {
          'acceptorName': knownStoredName(acceptorDisplayName).orEmpty(),
        },
        variablesByLocale: localizedVariables(
          (l) => {
            'acceptorName': storedNameOr(
              acceptorDisplayName,
              l.displayUnknownUser,
            ),
          },
        ),
        additionalData: {
          'acceptorUserId': request.toUserId,
          'requestId': request.id,
        },
      );

      AppLogger.success(
        'Friend request accepted notification sent to ${request.fromUserId.maskedUserId}',
      );
    } catch (e) {
      AppLogger.warning(
        'Failed to send friend request accepted notification: $e',
      );
    }
  }
}
