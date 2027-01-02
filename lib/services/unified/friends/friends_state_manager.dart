// lib/services/unified/friends/friends_state_manager.dart

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:butlery/repositories/firebase/firebase_friends_repository.dart';
import 'package:butlery/repositories/firebase/friends/friend_category_repository.dart';
import 'package:butlery/repositories/firebase/firebase_block_repository.dart';
import 'package:butlery/models/friend_request.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/group_invitation.dart';
import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';

/// Consolidated friends state manager handling all friend-related state with real-time synchronization
///
/// BUT-471: stream lifecycle managed by [StreamManagementMixin]. Subscriptions
/// are tracked by name; reassigning the same name auto-cancels the prior
/// subscription. Disposal is delegated to [disposeStreamResources].
class FriendsStateManager extends ChangeNotifier with StreamManagementMixin {
  static const _kIncomingRequests = 'friends_incoming_requests';
  static const _kSentRequests = 'friends_sent_requests';
  static const _kGroupInvitations = 'friends_group_invitations';
  static const _kOwnedCategories = 'friends_owned_categories';
  static const _kMemberCategories = 'friends_member_categories';
  static const _kFriendsList = 'friends_friends_list';
  static const _kBlockedUsers = 'friends_blocked_users';

  static const _kAllSubscriptionNames = <String>[
    _kIncomingRequests,
    _kSentRequests,
    _kGroupInvitations,
    _kOwnedCategories,
    _kMemberCategories,
    _kFriendsList,
    _kBlockedUsers,
  ];

  final FirebaseFriendsRepository _repository;
  final FriendCategoryRepository _categoryRepository;
  final FirebaseBlockRepository _blockRepository;

  // Internal state
  List<UserProfile> _friends = [];
  bool _friendsLoadFailed = false;
  List<FriendRequest> _incomingRequests = [];
  List<FriendRequest> _outgoingRequests = [];
  List<FriendCategory> _categories = [];

  // Set by a completed read only. The live listeners do not set it: after a
  // failed read their first answer can be an empty cache.
  bool _groupsKnown = false;
  List<GroupInvitation> _sentInvitations = [];
  List<GroupInvitation> _receivedInvitations = [];
  final Set<String> _blockedUsers = <String>{};
  bool _isInitialized = false;
  bool _isLoading = false;
  String? _error;

  FriendsStateManager({
    required FirebaseFriendsRepository repository,
    required FriendCategoryRepository categoryRepository,
    required FirebaseBlockRepository blockRepository,
  }) : _repository = repository,
       _categoryRepository = categoryRepository,
       _blockRepository = blockRepository;

  List<UserProfile> get friends => List.unmodifiable(_friends);
  List<FriendRequest> get incomingRequests =>
      List.unmodifiable(_incomingRequests);
  List<FriendRequest> get outgoingRequests =>
      List.unmodifiable(_outgoingRequests);
  List<FriendCategory> get categories => List.unmodifiable(_categories);
  bool get groupsKnown => _groupsKnown;
  List<GroupInvitation> get sentInvitations =>
      List.unmodifiable(_sentInvitations);
  List<GroupInvitation> get receivedInvitations =>
      List.unmodifiable(_receivedInvitations);
  Set<String> get blockedUsers => Set.unmodifiable(_blockedUsers);
  Map<String, Set<String>> get friendCategoryRelationships =>
      <String, Set<String>>{};

  bool get isInitialized => _isInitialized;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get hasError => _error != null;

  Future<void>? _initializing;

  // Bumped by [clearAllData]. A load started under an older value belongs to
  // an account that has since signed out, so nothing it brings back is kept.
  int _generation = 0;

  /// Overlapping callers share one load rather than each repeating the reads.
  Future<void> initialize() async {
    if (_isInitialized) {
      return;
    }
    final inFlight = _initializing;
    if (inFlight != null) return inFlight;
    final load = _initializeOnce(_generation);
    _initializing = load;
    return load.whenComplete(() {
      if (identical(_initializing, load)) _initializing = null;
    });
  }

  Future<void> _initializeOnce(int generation) async {
    bool stale() => generation != _generation;
    _isLoading = true;
    _error = null;
    notifyListeners();

    String? currentUserId;
    try {
      currentUserId = _repository.currentUserId;
      if (currentUserId == null) {
        throw Exception('User not authenticated');
      }

      await Future.wait([
        _loadFriends(currentUserId, stale),
        _loadFriendRequests(stale),
        _loadCategories(currentUserId, stale),
        _loadGroupInvitations(currentUserId, stale),
        _loadBlockedUsers(currentUserId, stale),
      ]).timeout(const Duration(seconds: 10));
      if (stale()) return;

      _setupRealtimeListeners(currentUserId);

      _isInitialized = true;
      _isLoading = false;
    } on TimeoutException {
      if (stale()) return;
      // Proceed with whatever data loaded — individual methods catch their own errors
      // The live listeners are what bring results to screens after this.
      _setupRealtimeListeners(currentUserId!);
      _isInitialized = true;
      _isLoading = false;
      AppLogger.warning(
        'FriendsStateManager init timed out, proceeding with partial data',
      );
    } catch (e, stackTrace) {
      if (stale()) return;
      _isInitialized = true;
      _isLoading = false;
      _error = AppLocale.current.friendsLoadFailed;
      AppLogger.error(
        'Failed to initialize FriendsStateManager: $e',
        stackTrace,
      );
    }

    notifyListeners();
  }

  Future<void> _loadFriends(String userId, bool Function() stale) async {
    try {
      final friendIds = await _repository.fetchFriendIds(userId);
      if (stale()) return;

      if (friendIds.isNotEmpty) {
        final filteredFriendIds = friendIds
            .where((id) => id != userId)
            .toList();

        if (filteredFriendIds.isNotEmpty) {
          final friendProfiles = await _repository.fetchFriendProfiles(
            filteredFriendIds,
          );
          if (stale()) return;
          _friends = friendProfiles;
        } else {
          _friends = [];
        }
      } else {
        _friends = [];
      }
    } catch (e) {
      AppLogger.warning('Failed to load friends: $e');
      if (stale()) return;
      // An empty list would tell the user they have no friends.
      _friendsLoadFailed = true;
      _error = AppLocale.current.friendsLoadFailed;
    }
  }

  Future<void> _loadFriendRequests(bool Function() stale) async {
    try {
      final incomingFuture = _repository.getIncomingRequests();
      final outgoingFuture = _repository.getSentRequests();

      final results = await Future.wait([incomingFuture, outgoingFuture]);
      if (stale()) return;

      _incomingRequests = results[0];
      _outgoingRequests = results[1];

      AppLogger.debug(
        'Loaded ${_incomingRequests.length} incoming requests, ${_outgoingRequests.length} outgoing requests',
      );
    } catch (e) {
      AppLogger.warning('Failed to load friend requests: $e');
      if (stale()) return;
      _incomingRequests = [];
      _outgoingRequests = [];
    }
  }

  Future<void> _loadCategories(String userId, bool Function() stale) async {
    try {
      // BUG-018 FIX: Use fetchMemberCategories to get ALL categories where user
      // is a member (across all users' collections), not just categories they own
      final categories = await _categoryRepository.fetchMemberCategories(
        userId,
      );
      if (stale()) return;
      _categories = categories;
      _groupsKnown = true;
      AppLogger.debug(
        'Loaded ${_categories.length} member categories (BUG-018 fix)',
      );
    } catch (e) {
      AppLogger.warning('Failed to load categories: $e');
      if (stale()) return;
      _categories = [];
      _groupsKnown = false;
    }
  }

  Future<void> _loadGroupInvitations(
    String userId,
    bool Function() stale,
  ) async {
    try {
      final receivedInvitations = await _repository.fetchReceivedInvitations(
        userId,
      );
      if (stale()) return;
      _receivedInvitations = receivedInvitations;

      final sentInvitations = await _repository.fetchSentInvitations(userId);
      if (stale()) return;
      _sentInvitations = sentInvitations;
    } catch (e) {
      if (stale()) return;
      _receivedInvitations = [];
      _sentInvitations = [];
    }
  }

  Future<void> _loadBlockedUsers(String userId, bool Function() stale) async {
    try {
      final blocked = await _blockRepository.getBlockedUserIds();
      if (stale()) return;
      _blockedUsers
        ..clear()
        ..addAll(blocked);
      AppLogger.debug(
        'Loaded ${_blockedUsers.length} blocked users from blocks collection',
      );
    } catch (e) {
      AppLogger.warning('Failed to load blocked users: $e');
    }
  }

  Future<void> _cancelAllRealtimeSubscriptions() async {
    for (final name in _kAllSubscriptionNames) {
      await cancelNamedSubscription(name);
    }
  }

  void clearAllData() {
    // Fire-and-forget the cancellation futures — they're cheap and the mixin
    // handles errors internally. Synchronous return matches the original
    // signature to avoid forcing every caller to await.
    unawaited(_cancelAllRealtimeSubscriptions());

    _friends.clear();
    _incomingRequests.clear();
    _outgoingRequests.clear();
    _categories.clear();
    _sentInvitations.clear();
    _receivedInvitations.clear();
    _blockedUsers.clear();

    _friendsLoadFailed = false;
    _groupsKnown = false;
    _generation++;
    _initializing = null;
    _refreshing = null;
    _isInitialized = false;
    _isLoading = false;
    _error = null;

    notifyListeners();
  }

  void _setupRealtimeListeners(String userId) {
    try {
      listenToStream<List<FriendRequest>>(
        _repository.incomingRequestsStream(userId),
        (requests) {
          _incomingRequests = requests;
          AppLogger.debug(
            'Real-time update: ${_incomingRequests.length} incoming requests',
          );
          notifyListeners();
        },
        name: _kIncomingRequests,
        onError: (e) {
          AppLogger.warning('Incoming requests stream error: $e');
        },
      );

      listenToStream<List<FriendRequest>>(
        _repository.sentRequestsStream(userId),
        (requests) {
          _outgoingRequests = requests;
          AppLogger.debug(
            'Real-time update: ${_outgoingRequests.length} outgoing requests',
          );
          notifyListeners();
        },
        name: _kSentRequests,
        onError: (e) {
          AppLogger.warning('Sent requests stream error: $e');
        },
      );

      // BUG-017 FIX: Use helper method with retry support for Firestore assertion errors
      _setupGroupInvitationsStream(userId);

      // BUG-018 FIX: Use retry-capable method for categories stream
      _setupCategoriesStream(userId);

      // BUG-011 fix: Add real-time stream for friends list
      // This ensures User A sees User B in friends list immediately when User B accepts
      listenToStream<List<UserProfile>>(
        _repository.friendProfilesStream(userId),
        (friendProfiles) {
          _friends = friendProfiles;
          AppLogger.debug('Real-time update: ${_friends.length} friends');
          if (_friendsLoadFailed) {
            _friendsLoadFailed = false;
            _error = null;
          }
          notifyListeners();
        },
        name: _kFriendsList,
        onError: (e) {
          AppLogger.warning('Friends stream error: $e');
        },
      );

      listenToStream<Set<String>>(
        _blockRepository.watchBlockedUserIds(),
        (blockedIds) {
          _blockedUsers
            ..clear()
            ..addAll(blockedIds);
          AppLogger.debug(
            'Real-time update: ${_blockedUsers.length} blocked users',
          );
          notifyListeners();
        },
        name: _kBlockedUsers,
        onError: (e) {
          AppLogger.warning('Blocked users stream error: $e');
        },
      );
    } catch (e) {
      AppLogger.warning('Failed to setup real-time listeners: $e');
    }
  }

  /// BUG-017 FIX: Separate method for setting up invitation stream with retry support
  /// Limited to 3 retries to prevent infinite retry loops
  void _setupGroupInvitationsStream(String userId, {int retryCount = 0}) {
    const maxRetries = 3;
    listenToStream<List<GroupInvitation>>(
      _repository.receivedInvitationsStream(userId),
      (invitations) {
        _receivedInvitations = invitations;
        AppLogger.debug(
          'Real-time update: ${invitations.length} received invitations',
        );
        notifyListeners();
      },
      name: _kGroupInvitations,
      onError: (e) {
        final errorString = e.toString();
        // BUG-017 FIX: Handle Firestore SDK assertion errors with limited retries
        if (errorString.contains('INTERNAL ASSERTION') ||
            errorString.contains('Unexpected state')) {
          if (retryCount < maxRetries) {
            AppLogger.warning(
              '⚠️ Firestore assertion in invitations stream, retry ${retryCount + 1}/$maxRetries...',
            );
            final generation = _generation;
            Future.delayed(const Duration(milliseconds: 500), () {
              if (generation == _generation &&
                  _isInitialized &&
                  !isStreamDisposed) {
                _setupGroupInvitationsStream(
                  userId,
                  retryCount: retryCount + 1,
                );
              }
            });
          } else {
            AppLogger.error(
              '❌ Max retries exceeded for invitations stream after $maxRetries attempts',
            );
          }
        } else {
          AppLogger.warning('Group invitations stream error: $e');
        }
      },
    );
  }

  /// BUG-018 FIX: Separate method for setting up categories stream with retry support
  /// Limited to 3 retries to prevent infinite retry loops
  ///
  /// Uses TWO streams and merges results:
  /// 1. categoriesStream(userId) - categories the user OWNS
  /// 2. memberCategoriesStream(userId) - categories where user is a MEMBER (not owner)
  void _setupCategoriesStream(String userId, {int retryCount = 0}) {
    const maxRetries = 3;

    // BUG-018 FIX: Pre-populate from existing _categories to avoid race condition
    // When refresh() calls _loadCategories first, the streams may fire with stale
    // data before both have updated. Pre-populating ensures we don't lose data
    // when only one stream fires initially after a refresh.
    List<FriendCategory> ownedCategories = _categories
        .where((cat) => cat.ownerId == userId)
        .toList();
    List<FriendCategory> memberCategories = _categories
        .where((cat) => cat.ownerId != userId)
        .toList();

    void mergeAndNotify() {
      // Combine both lists, avoiding duplicates by ID
      final allCategories = <String, FriendCategory>{};
      for (final cat in ownedCategories) {
        allCategories[cat.id] = cat;
      }
      for (final cat in memberCategories) {
        allCategories[cat.id] = cat;
      }
      _categories = allCategories.values.toList();
      AppLogger.debug(
        'Real-time update: ${_categories.length} categories (${ownedCategories.length} owned + ${memberCategories.length} member, BUG-018 fix)',
      );
      notifyListeners();
    }

    // Stream 1: Categories user OWNS
    listenToStream<List<FriendCategory>>(
      _categoryRepository.categoriesStream(userId),
      (categories) {
        ownedCategories = categories;
        mergeAndNotify();
      },
      name: _kOwnedCategories,
      onError: (e) {
        final errorString = e.toString();
        if (errorString.contains('INTERNAL ASSERTION') ||
            errorString.contains('Unexpected state')) {
          if (retryCount < maxRetries) {
            AppLogger.warning(
              '⚠️ Firestore assertion in owned categories stream, retry ${retryCount + 1}/$maxRetries...',
            );
            final generation = _generation;
            Future.delayed(const Duration(milliseconds: 500), () {
              if (generation == _generation &&
                  _isInitialized &&
                  !isStreamDisposed) {
                _setupCategoriesStream(userId, retryCount: retryCount + 1);
              }
            });
          } else {
            AppLogger.error(
              '❌ Max retries exceeded for owned categories stream after $maxRetries attempts',
            );
          }
        } else {
          AppLogger.warning('Owned categories stream error: $e');
        }
      },
    );

    // Stream 2: Categories where user is a MEMBER (not owner) - BUG-018 FIX
    listenToStream<List<FriendCategory>>(
      _categoryRepository.memberCategoriesStream(userId),
      (categories) {
        memberCategories = categories;
        mergeAndNotify();
      },
      name: _kMemberCategories,
      onError: (e) {
        AppLogger.warning('Member categories stream error: $e');
      },
    );
  }

  void clearError() {
    if (_error != null) {
      _error = null;
      notifyListeners();
    }
  }

  Future<void>? _refreshing;

  Future<void> refresh() async {
    if (!_isInitialized) {
      await initialize();
      return;
    }

    final inFlight = _refreshing;
    if (inFlight != null) return inFlight;

    final load = _refreshOnce();
    _refreshing = load;
    return load.whenComplete(() {
      if (identical(_refreshing, load)) _refreshing = null;
    });
  }

  Future<void> _refreshOnce() async {
    final currentUserId = _repository.currentUserId;
    if (currentUserId == null) {
      _error = AppLocale.current.authRequiredError;
      notifyListeners();
      return;
    }

    final generation = _generation;
    bool stale() => generation != _generation;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await Future.wait([
        _loadFriends(currentUserId, stale),
        _loadFriendRequests(stale),
        _loadCategories(currentUserId, stale),
        _loadGroupInvitations(currentUserId, stale),
      ]);
      if (stale()) return;

      _isLoading = false;
    } catch (e) {
      if (stale()) return;
      _error = AppLocale.current.friendsRefreshFailed;
      _isLoading = false;
      AppLogger.error('❌ Failed to refresh friends data: $e');
    }

    notifyListeners();
  }

  Map<String, Set<String>> get relationshipsInternal => <String, Set<String>>{};
  FriendCategory? getCategoryById(String categoryId) {
    return _categories.where((c) => c.id == categoryId).firstOrNull;
  }

  void addFriend(UserProfile friend) {
    if (!_friends.any((f) => f.uid == friend.uid)) {
      _friends.add(friend);
      AppLogger.debug(
        'Added friend to state: ${friend.displayName} (${friend.uid.maskedUserId})',
      );
      notifyListeners();
    }
  }

  void removeFriend(String friendId) {
    final initialLength = _friends.length;
    _friends.removeWhere((f) => f.uid == friendId);
    if (_friends.length < initialLength) {
      AppLogger.debug('Removed friend from state: ${friendId.maskedUserId}');
      notifyListeners();
    }
  }

  void addIncomingRequest(FriendRequest request) {
    if (!_incomingRequests.any((r) => r.id == request.id)) {
      _incomingRequests.add(request);
      AppLogger.debug('Added incoming request to state: ${request.id}');
      notifyListeners();
    }
  }

  void removeIncomingRequest(String requestId) {
    final initialLength = _incomingRequests.length;
    _incomingRequests.removeWhere((r) => r.id == requestId);
    if (_incomingRequests.length < initialLength) {
      AppLogger.debug('Removed incoming request from state: $requestId');
      notifyListeners();
    }
  }

  void addOutgoingRequest(FriendRequest request) {
    if (!_outgoingRequests.any((r) => r.id == request.id)) {
      _outgoingRequests.add(request);
      AppLogger.debug('Added outgoing request to state: ${request.id}');
      notifyListeners();
    }
  }

  void removeOutgoingRequest(String requestId) {
    final initialLength = _outgoingRequests.length;
    _outgoingRequests.removeWhere((r) => r.id == requestId);
    if (_outgoingRequests.length < initialLength) {
      AppLogger.debug('Removed outgoing request from state: $requestId');
      notifyListeners();
    }
  }

  void addBlockedUser(String userId) {
    if (_blockedUsers.add(userId)) {
      AppLogger.debug('Added blocked user to state: ${userId.maskedUserId}');
      notifyListeners();
    }
  }

  void removeBlockedUser(String userId) {
    if (_blockedUsers.remove(userId)) {
      AppLogger.debug(
        'Removed blocked user from state: ${userId.maskedUserId}',
      );
      notifyListeners();
    }
  }

  void addCategory(FriendCategory category) {
    if (!_categories.any((c) => c.id == category.id)) {
      _categories.add(category);
      AppLogger.debug('Added category to state: ${category.name}');
      notifyListeners();
    }
  }

  void updateCategory(String categoryId, FriendCategory category) {
    final index = _categories.indexWhere((c) => c.id == categoryId);
    if (index != -1) {
      _categories[index] = category;
      AppLogger.debug('Updated category in state: ${category.name}');
      notifyListeners();
    }
  }

  void removeCategory(String categoryId) {
    final initialLength = _categories.length;
    _categories.removeWhere((c) => c.id == categoryId);
    if (_categories.length < initialLength) {
      AppLogger.debug('Removed category from state: $categoryId');
      notifyListeners();
    }
  }

  void addSentInvitation(GroupInvitation invitation) {
    if (!_sentInvitations.any((i) => i.id == invitation.id)) {
      _sentInvitations.add(invitation);
      AppLogger.debug('Added sent invitation to state: ${invitation.id}');
      notifyListeners();
    }
  }

  void updateSentInvitation(String invitationId, GroupInvitation invitation) {
    final index = _sentInvitations.indexWhere((i) => i.id == invitationId);
    if (index != -1) {
      _sentInvitations[index] = invitation;
      AppLogger.debug('Updated sent invitation in state: $invitationId');
      notifyListeners();
    }
  }

  void removeSentInvitation(String invitationId) {
    final initialLength = _sentInvitations.length;
    _sentInvitations.removeWhere((i) => i.id == invitationId);
    if (_sentInvitations.length < initialLength) {
      AppLogger.debug('Removed sent invitation from state: $invitationId');
      notifyListeners();
    }
  }

  void addReceivedInvitation(GroupInvitation invitation) {
    if (!_receivedInvitations.any((i) => i.id == invitation.id)) {
      _receivedInvitations.add(invitation);
      AppLogger.debug('Added received invitation to state: ${invitation.id}');
      notifyListeners();
    }
  }

  void updateReceivedInvitation(
    String invitationId,
    GroupInvitation invitation,
  ) {
    final index = _receivedInvitations.indexWhere((i) => i.id == invitationId);
    if (index != -1) {
      _receivedInvitations[index] = invitation;
      AppLogger.debug('Updated received invitation in state: $invitationId');
      notifyListeners();
    }
  }

  @override
  void dispose() {
    // BUT-471: stream lifecycle owned by StreamManagementMixin.
    // Fire-and-forget the disposal future — `dispose()` itself is sync per
    // ChangeNotifier contract, and the mixin's internal cancellation
    // catches errors per-resource.
    unawaited(disposeStreamResources());

    AppLogger.debug(
      'FriendsStateManager disposed - cleaned up ${_friends.length} friends data',
    );
    super.dispose();
  }
}
