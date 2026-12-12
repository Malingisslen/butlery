import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/messaging/poll.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/messaging/poll_creation_dialog.dart';

/// Starts a dish poll in the group's chat from the group week view, with the
/// same dialog and message the chat's own poll button uses. The poll carries
/// no day or meal: the winner lands in the plan where closing a poll puts it, so
/// the view cannot promise a place by starting it from one.
Future<void> startGroupMenuPoll(
  BuildContext context, {
  required String conversationId,
  required String creatorId,
}) async {
  final poll = await showButleryDialog<Poll>(
    context: context,
    builder: (_) => PollCreationDialog(creatorId: creatorId),
  );
  if (poll == null || !context.mounted) return;
  await _send(context, conversationId, poll.toMap());
}

Future<void> _send(
  BuildContext context,
  String conversationId,
  Map<String, dynamic> pollData,
) async {
  try {
    await ServiceLocator.get<MessagingService>().sendPollMessage(
      conversationId: conversationId,
      pollData: pollData,
    );
    if (context.mounted) {
      SnackBarUtils.showSuccess(context, context.l10n.groupMenuPollSent);
    }
  } catch (e) {
    AppLogger.error('Failed to create poll from the group menu', e);
    if (!context.mounted) return;
    SnackBarUtils.showErrorWithRetry(
      context,
      context.l10n.chatPollCouldNotBeCreated,
      onRetry: () => unawaited(_send(context, conversationId, pollData)),
    );
  }
}
