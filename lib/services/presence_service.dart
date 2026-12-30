import 'package:clock/clock.dart';
import 'dart:async';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/firebase/modules/typing_module.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart'
    as auth_repo;
import 'package:cloud_firestore/cloud_firestore.dart';

enum PresenceStatus { online, offline, away }

/// A chat participant and the time they last typed in each conversation.
class UserPresence {
  final String userId;
  final PresenceStatus status;
  final DateTime lastSeen;
  final Map<String, DateTime> typingIn;

  const UserPresence({
    required this.userId,
    required this.status,
    required this.lastSeen,
    this.typingIn = const {},
  });

  factory UserPresence.fromFirestore(Map<String, dynamic> data, String userId) {
    return UserPresence(
      userId: userId,
      status: _parseStatus(data['status'] as String?),
      lastSeen: (data['lastSeen'] as Timestamp?)?.toDate() ?? clock.now(),
      typingIn: _parseTypingMap(data['typingIn'] as Map<String, dynamic>?),
    );
  }

  static PresenceStatus _parseStatus(String? status) {
    switch (status) {
      case 'online':
        return PresenceStatus.online;
      case 'away':
        return PresenceStatus.away;
      default:
        return PresenceStatus.offline;
    }
  }

  static Map<String, DateTime> _parseTypingMap(Map<String, dynamic>? data) {
    if (data == null) return {};
    return data.map((k, v) {
      if (v is Timestamp) return MapEntry(k, v.toDate());
      return MapEntry(k, clock.now());
    });
  }

  bool isTypingIn(String conversationId) {
    final typingTime = typingIn[conversationId];
    if (typingTime == null) return false;
    return clock.now().difference(typingTime).inSeconds < 5;
  }
}

class PresenceService extends BaseService {
  @override
  String get serviceName => 'PresenceService';

  final TypingModule _typing;
  final auth_repo.AuthRepository _authRepository;
  final Map<String, Timer> _typingDebounceTimers = {};
  static const _typingDebounce = Duration(milliseconds: 500);
  int _generation = 0;

  PresenceService({
    required FirestoreRepository firestoreRepository,
    required auth_repo.AuthRepository authRepository,
  }) : _typing = TypingModule(firestoreRepository),
       _authRepository = authRepository;

  @override
  Future<void> dispose() async {
    await resetForLogout();
    await super.dispose();
  }

  Future<void> resetForLogout() async {
    _generation++;
    for (final timer in _typingDebounceTimers.values) {
      timer.cancel();
    }
    _typingDebounceTimers.clear();
  }

  /// There is no source of online state. Never infer it from typing activity.
  Stream<Map<String, UserPresence>> getMultiplePresenceStream(
    List<String> userIds,
  ) => Stream.value(const {});

  Future<void> startTyping(String conversationId) async {
    try {
      final currentUser = _authRepository.currentUser;
      if (currentUser == null) return;

      _typingDebounceTimers[conversationId]?.cancel();
      final generation = _generation;
      final uid = currentUser.uid;
      await _typing.setTyping(uid, conversationId, true);
      if (generation != _generation ||
          _authRepository.currentUser?.uid != uid) {
        return;
      }
      _typingDebounceTimers[conversationId]?.cancel();
      _typingDebounceTimers[conversationId] = Timer(_typingDebounce, () {
        _typingDebounceTimers.remove(conversationId);
        if (generation == _generation &&
            _authRepository.currentUser?.uid == uid) {
          unawaited(stopTyping(conversationId));
        }
      });
    } catch (e) {
      AppLogger.error('Failed to set typing status', e);
    }
  }

  Future<void> stopTyping(String conversationId) async {
    try {
      final currentUser = _authRepository.currentUser;
      if (currentUser == null) return;

      _typingDebounceTimers[conversationId]?.cancel();
      _typingDebounceTimers.remove(conversationId);

      await _typing.setTyping(currentUser.uid, conversationId, false);
    } catch (e) {
      AppLogger.error('Failed to clear typing status', e);
    }
  }

  /// Typing users derived from Firestore presence docs (typingIn field).
  Stream<List<String>> getTypingUsersStream(
    String conversationId,
    List<String> participantIds,
  ) {
    return _typing
        .watchParticipants(participantIds)
        .map(
          (documents) => [
            for (final entry in documents.entries)
              if (UserPresence.fromFirestore(
                entry.value,
                entry.key,
              ).isTypingIn(conversationId))
                entry.key,
          ],
        );
  }

  /// Delete the user's `presence/{uid}` document. Called from the
  /// account-deletion path (BUT-498 / GDPR Art. 17). Swallows and logs
  /// errors so a transient failure here doesn't abort the wider deletion
  /// pipeline — the deletion-service caller records the per-step outcome.
  Future<bool> deleteUserPresence(String userId) async {
    try {
      await _typing.delete(userId);
      return true;
    } catch (e) {
      AppLogger.error(
        'Failed to delete presence for ${userId.maskedUserId}',
        e,
      );
      return false;
    }
  }
}
