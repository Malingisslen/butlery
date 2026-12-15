import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/messaging_service.dart';

/// Sends the serialized poll built by `PollCreationDialog` as a poll message.
/// A failure names what failed and offers Försök igen, which sends the same
/// poll again. Both entry points (the chat's poll button and the group week
/// view) send through here so the message and the failure read the same.
Future<void> sendPollToConversation(
  BuildContext context, {
  required MessagingService messagingService,
  required String conversationId,
  required Map<String, dynamic> pollData,
  VoidCallback? onSent,
}) async {
  try {
    await messagingService.sendPollMessage(
      conversationId: conversationId,
      pollData: pollData,
    );
    onSent?.call();
  } catch (e) {
    AppLogger.error('Failed to create poll', e);
    if (!context.mounted) return;
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.chatPollCouldNotBeCreated,
      action: FailureAction.retry(
        () => sendPollToConversation(
          context,
          messagingService: messagingService,
          conversationId: conversationId,
          pollData: pollData,
          onSent: onSent,
        ),
      ),
    );
  }
}
