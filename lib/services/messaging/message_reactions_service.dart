// lib/services/messaging/message_reactions_service.dart

import 'package:butlery/repositories/firebase/modules/message_reactions_module.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';

import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart'
    as auth_repo;

/// Service for toggling emoji reactions on messages using atomic Firestore operations.
class MessageReactionsService extends BaseService {
  final MessageReactionsModule _messages;
  final auth_repo.AuthRepository _authRepository;

  MessageReactionsService({
    required FirestoreRepository firestoreRepository,
    required auth_repo.AuthRepository authRepository,
  }) : _messages = MessageReactionsModule(firestoreRepository),
       _authRepository = authRepository;

  @override
  String get serviceName => 'MessageReactionsService';

  /// Toggle a reaction on a message. If the user already reacted with
  /// this emoji, removes it; otherwise adds it.
  Future<void> toggleReaction({
    required String messageId,
    required String conversationId,
    required String userId,
    required String emoji,
  }) async {
    // Auth validation
    final currentUserId = _authRepository.currentUserId;
    if (currentUserId == null || currentUserId != userId) {
      AppLogger.warning(
        'Unauthorized reaction attempt: ${userId.maskedUserId} != ${currentUserId.maskedUserId}',
      );
      throw StateError('Cannot toggle reaction for another user');
    }

    try {
      await _messages.toggle(messageId, userId, emoji);
    } catch (e) {
      AppLogger.error('Failed to toggle reaction on message $messageId', e);
      rethrow;
    }
  }
}
