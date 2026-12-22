/// Group-scoped ping primitive.
///
/// A ping goes from one friend to another. `firestore.rules` refuses one to
/// somebody who does not have the sender as a friend, or across a block.
///
/// Rate limit: 5/hour/user, counted across every group here and in
/// `onPingCreated`, plus a 60s burst guard in Firestore rules.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/social/ping.dart';
import 'package:butlery/repositories/firebase/rate_limit_stamp.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';

class PingRateLimitedException implements Exception {
  final String message;
  PingRateLimitedException(this.message);

  @override
  String toString() => 'PingRateLimitedException: $message';
}

const int kPingMaxPerHour = 5;
const Duration kPingRateWindow = Duration(hours: 1);

class PingService extends BaseService with PermissionValidationMixin {
  final FirestoreRepository _firestoreRepository;
  final PermissionService Function() _getPermissionService;
  final FriendsReader Function() _getFriendsService;
  final NotificationService? Function() _getNotificationService;
  final String? Function() _getOwnDisplayName;

  PingService({
    required FirestoreRepository firestoreRepository,
    required PermissionService Function() getPermissionService,
    required FriendsReader Function() getFriendsService,
    required String? Function() getOwnDisplayName,
    NotificationService? Function()? getNotificationService,
  }) : _firestoreRepository = firestoreRepository,
       _getPermissionService = getPermissionService,
       _getFriendsService = getFriendsService,
       _getOwnDisplayName = getOwnDisplayName,
       _getNotificationService = getNotificationService ?? (() => null);

  @override
  String get serviceName => 'PingService';

  PermissionService get _permissionService => _getPermissionService();

  FriendsReader get _friendsService => _getFriendsService();

  // Optional: tests and offline-first flows can skip the FCM leg entirely by
  // not providing a NotificationService.
  NotificationService? get _notificationService {
    try {
      return _getNotificationService();
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>> _pingsCollection(String groupId) {
    return _firestoreRepository
        .collection(FirestoreCollections.pings)
        .doc(groupId)
        .collection(FirestoreCollections.pings);
  }

  /// Send a ping to [toUserId] within [groupId].
  ///
  /// Throws:
  ///   - [PermissionDeniedException] if the sender is not a member of the
  ///     group or is unauthenticated.
  ///   - [PingRateLimitedException] if the sender is at the hourly cap.
  Future<Ping> sendPing({
    required String groupId,
    required String toUserId,
    required PingType type,
    String? message,
  }) async {
    final userId = _permissionService.currentUserId;
    if (userId == null) {
      throw PermissionDeniedException(
        'Must be authenticated to send pings',
        resource: 'pings',
        operation: 'create',
      );
    }

    // Group membership is the gating check — a user must be in the
    // FriendCategory to ping its members.
    await _assertGroupMember(userId: userId, groupId: groupId);
    await _assertUnderRateLimit(userId);

    final ping = Ping.create(
      groupId: groupId,
      fromUserId: userId,
      toUserId: toUserId,
      type: type,
      message: message,
    );

    final firestore = _firestoreRepository.firestore;
    final batch = firestore.batch();
    batch.set(_pingsCollection(groupId).doc(ping.id), {
      ...ping.toMap(),
      // The rules require the server's time: both hourly counts read it, so a
      // backdated ping would not count.
      'createdAt': FieldValue.serverTimestamp(),
    });
    stampRateLimit(
      batch,
      firestore,
      userId: userId,
      type: 'pings',
      guardedDocId: '$groupId/${ping.id}',
    );
    await batch.commit();

    // Fire-and-forget — push failures must not block the write; the in-app
    // stream still delivers.
    unawaited(_sendPush(ping, toUserId));

    AppLogger.info(
      'Ping sent: group=$groupId type=${type.name} '
      'from=${userId.maskedUserId} to=${toUserId.maskedUserId}',
    );
    return ping;
  }

  /// The unexpired pings sent to the signed-in user in [groupId].
  ///
  /// The query has to name the reader: rules refuse a list query that could
  /// return somebody else's ping. Expiry is filtered here rather than in the
  /// query, which would need a composite index; `pingSweeperTask` keeps the
  /// expired rows few.
  Stream<List<Ping>> watchGroup(String groupId) {
    final userId = _permissionService.currentUserId;
    if (userId == null) return Stream.value(const []);
    return _pingsCollection(groupId)
        .where('toUserId', isEqualTo: userId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => Ping.fromMap(d.id, d.data()))
              .where((p) => !p.isExpired)
              .toList(growable: false),
        );
  }

  Future<void> acknowledge({
    required String groupId,
    required String pingId,
  }) async {
    final userId = _permissionService.currentUserId;
    if (userId == null) {
      throw PermissionDeniedException(
        'Must be authenticated to acknowledge pings',
        resource: 'pings',
        operation: 'update',
      );
    }

    try {
      await _pingsCollection(groupId).doc(pingId).update({
        'acknowledged': true,
      });
    } on FirebaseException catch (e) {
      if (e.code == 'not-found') {
        AppLogger.debug('Ping $pingId already gone — ack is a no-op');
        return;
      }
      rethrow;
    }
  }

  Future<void> _assertGroupMember({
    required String userId,
    required String groupId,
  }) async {
    final isMember = _friendsService.categoriesList.any(
      (c) =>
          c.id == groupId &&
          (c.ownerId == userId || c.friendUserIds.contains(userId)),
    );
    if (!isMember) {
      AppLogger.warning(
        'Ping rejected: user ${userId.maskedUserId} not a member of group $groupId',
      );
      throw PermissionDeniedException(
        'User is not a member of this group',
        resource: 'pings/$groupId',
        operation: 'create',
        userId: userId,
      );
    }
  }

  Future<void> _assertUnderRateLimit(String userId) async {
    final cutoff = clock.now().subtract(kPingRateWindow);
    final snap = await _firestoreRepository.firestore
        .collectionGroup(FirestoreCollections.pings)
        .where('fromUserId', isEqualTo: userId)
        .where('createdAt', isGreaterThan: Timestamp.fromDate(cutoff))
        // The index is descending; without a sort Firestore asks for an
        // ascending one.
        .orderBy('createdAt', descending: true)
        .count()
        .get();
    final count = snap.count ?? 0;

    if (count >= kPingMaxPerHour) {
      AppLogger.warning(
        'Ping rate-limit hit: user=${userId.maskedUserId} count=$count',
      );
      throw PingRateLimitedException(
        'Too many pings in the last hour (limit: $kPingMaxPerHour)',
      );
    }
  }

  // The sender's name comes from their own profile: a friends list never
  // holds its owner.
  Future<void> _sendPush(Ping ping, String toUserId) async {
    final svc = _notificationService;
    if (svc == null) return;

    final senderName = storedNameOr(
      _getOwnDisplayName(),
      AppLocale.current.displayUnknownUser,
    );
    final strategy = _strategyFor(ping.type);

    try {
      await svc.sendImmediateNotification(
        targetUserIds: [toUserId],
        strategy: strategy,
        variables: {
          'senderName': senderName,
          'pingType': ping.type.name,
          'message': ping.message.orEmpty(),
        },
        additionalData: {
          'type': NotificationPayloadType.ping,
          'pingId': ping.id,
          'groupId': ping.groupId,
          'pingType': ping.type.name,
        },
      );
    } catch (e) {
      AppLogger.warning('Ping FCM push failed (non-blocking): $e');
    }
  }

  NotificationStrategy _strategyFor(PingType type) {
    return switch (type) {
      PingType.nudge => NotificationStrategy.pingNudge,
      PingType.timerAlert => NotificationStrategy.pingTimerAlert,
      PingType.helpMe => NotificationStrategy.pingHelpMe,
      // Newer client wrote a type we don't understand — render the
      // generic nudge copy rather than silently misattributing semantics.
      PingType.unknown => NotificationStrategy.pingNudge,
    };
  }
}
